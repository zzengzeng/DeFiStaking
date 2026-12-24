// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {BaseTest} from "./BaseTest.sol";
import {Pool, PoolInfo} from "../src/StakeTypes.sol";
import {DualPoolRewardEngine} from "../src/core/DualPoolRewardEngine.sol";
import {DualPoolStaking} from "../src/core/DualPoolStaking.sol";
import {EngineHarness} from "./EngineHarness.sol";

contract AuditRegressionTest is BaseTest {
    // PoC #1 (module state var overwrote Core `_owner`) fixed via DualPoolBase; regression in ModuleStorage.t.sol.

    function _stakeA(address u, uint256 amt) internal {
        deal(address(tokenA), u, amt);
        vm.startPrank(u);
        tokenA.approve(address(core), amt);
        core.stakeA(amt);
        vm.stopPrank();
    }

    function _stakeB(address u, uint256 amt) internal {
        deal(address(tokenB), u, amt);
        vm.startPrank(u);
        tokenB.approve(address(core), amt);
        core.stakeB(amt);
        vm.stopPrank();
    }

    /// #2) Pause no longer freezes principal indefinitely.
    ///     - Before 72h: withdraw reverts.
    ///     - At 72h: withdraw succeeds.
    ///     - After unpause, repause is blocked for REPAUSE_COOLDOWN (48h).
    function testRegress_PauseTimeoutAndRepauseCooldown() public {
        _stakeA(bob, 100e18);
        _stakeB(bob, 100e18);

        vm.prank(ops);
        core.pause();

        // 72h - 1 sec: still blocked
        vm.warp(block.timestamp + 72 hours - 1);
        vm.startPrank(bob);
        vm.expectRevert(DualPoolRewardEngine.PausedStatus.selector);
        core.withdrawA(1e18);
        vm.expectRevert(DualPoolRewardEngine.PausedStatus.selector);
        core.withdrawB(1e18);
        vm.stopPrank();

        // Exactly 72h: allowed
        vm.warp(block.timestamp + 1);
        vm.prank(bob);
        core.withdrawA(1e18);
        vm.prank(bob);
        core.withdrawB(1e18);
        assertEq(tokenA.balanceOf(bob), 1e18);
        assertEq(tokenB.balanceOf(bob), 1e18);

        // Unpause and check repause cooldown
        vm.warp(block.timestamp + 1 days); // ensure unpause cooldown passed
        vm.prank(alice);
        core.unpause();
        assertFalse(core.paused());

        // Immediate repause blocked by REPAUSE_COOLDOWN (48h)
        vm.prank(ops);
        vm.expectRevert(
            abi.encodeWithSelector(DualPoolStaking.RepauseCooldownActive.selector, block.timestamp + 48 hours)
        );
        core.pause();

        // After 48h, repause allowed
        vm.warp(block.timestamp + 48 hours);
        vm.prank(ops);
        core.pause();
        assertTrue(core.paused());
    }

    function testRegress_EmergencyAllowedDuringRepauseCooldown() public {
        _stakeB(bob, 100e18);

        vm.prank(ops);
        core.pause();
        vm.warp(block.timestamp + 24 hours);
        vm.prank(alice);
        core.unpause();

        vm.prank(ops);
        vm.expectRevert(
            abi.encodeWithSelector(DualPoolStaking.RepauseCooldownActive.selector, block.timestamp + 48 hours)
        );
        core.pause();

        vm.prank(ops);
        core.enableEmergencyMode();
        assertTrue(core.emergencyMode(), "emergency enabled during repause cooldown");
        assertTrue(core.paused(), "emergency implies paused");
        assertEq(core.emergencyAt(), block.timestamp, "emergencyAt recorded");
        assertEq(core.terminalRewardTime(), block.timestamp, "reward clock frozen now");

        vm.prank(bob);
        core.emergencyWithdrawB();
        assertEq(tokenB.balanceOf(bob), 100e18, "principal returned");
    }

    function testRegress_PauseExpiredWithdrawThenUnpauseWithActiveRewards() public {
        address carol = makeAddr("carol");
        _stakeB(bob, 100e18);
        _stakeB(carol, 100e18);
        _fundAndSchedule(Pool.B, 1000e18, 10 days);
        uint256 rate = core.getPool(Pool.B).rewardRate;

        vm.warp(vm.getBlockTimestamp() + 2 days);
        vm.prank(ops);
        core.pause();
        uint256 frozenAt = core.pausedAt();
        uint256 finishBefore = core.getPool(Pool.B).periodFinish;

        vm.warp(vm.getBlockTimestamp() + 72 hours);
        vm.prank(bob);
        core.withdrawB(100e18);
        assertEq(tokenB.balanceOf(bob), 100e18);
        (, uint256 bobRewards,) = core.userInfoB(bob);
        assertApproxEqAbs(bobRewards, rate * 1 days, 1e9);
        assertEq(core.getPool(Pool.B).lastUpdateTime, frozenAt);

        vm.warp(vm.getBlockTimestamp() + 1 hours);
        vm.prank(alice);
        core.unpause();
        uint256 delta = vm.getBlockTimestamp() - frozenAt;
        PoolInfo memory p = core.getPool(Pool.B);
        assertEq(p.periodFinish, finishBefore + delta);
        assertEq(p.lastUpdateTime, vm.getBlockTimestamp());

        vm.warp(vm.getBlockTimestamp() + 1 days);
        vm.prank(carol);
        core.withdrawB(1e18);
        (, uint256 carolRewards,) = core.userInfoB(carol);
        assertApproxEqAbs(carolRewards, rate * 1 days + rate * 1 days, 1e9);
    }

    /// #3) Emergency mode no longer forfeits rewards.
    ///     - emergencyWithdraw preserves rewards (user can claim after timeoutShutdown → shutdown).
    ///     - timeoutShutdown lets anyone push to shutdown after 7 days.
    ///     - After shutdown, user can claim rewards.
    function testRegress_EmergencyPreservesRewards() public {
        _stakeA(bob, 100e18);
        _fundAndSchedule(Pool.A, 1000e18, 10 days);
        vm.warp(block.timestamp + 5 days);

        vm.prank(ops);
        core.enableEmergencyMode();

        // Claim still blocked during emergency
        vm.startPrank(bob);
        vm.expectRevert(DualPoolRewardEngine.EmergencyStatus.selector);
        core.claimA();
        vm.stopPrank();

        // Emergency withdraw now preserves rewards
        vm.prank(bob);
        core.emergencyWithdrawA();

        (, uint256 rewardsAfter,) = core.userInfoA(bob);
        assertApproxEqAbs(rewardsAfter, 500e18, 1e6, "bob rewards preserved, not forfeited");

        // timeoutShutdown after 7 days
        vm.warp(block.timestamp + 7 days);
        core.timeoutShutdown();
        assertTrue(core.shutdownMode());

        // Now bob can claim rewards in shutdown
        vm.prank(bob);
        core.claimA();
        assertApproxEqAbs(tokenB.balanceOf(bob), 500e18, 1e6, "bob claimed rewards after shutdown");

        // Treasury only gets unspent budget (remaining ~500)
        vm.startPrank(alice);
        core.setFeeRecipient(treasury);
        vm.warp(block.timestamp + 365 days);
        core.forceShutdownFinalize();
        vm.stopPrank();

        assertApproxEqAbs(tokenB.balanceOf(treasury), 500e18, 1e6, "treasury only gets unspent budget");
    }

    function testRegress_FinalizeKeepsBookedRewardsAfterAllEmergencyExit() public {
        address carol = makeAddr("carol");
        _stakeA(bob, 100e18);
        _stakeB(carol, 100e18);
        _fundAndSchedule(Pool.A, 1000e18, 10 days);
        _fundAndSchedule(Pool.B, 1000e18, 10 days);

        vm.warp(block.timestamp + 4 days);
        vm.prank(ops);
        core.enableEmergencyMode();

        vm.prank(bob);
        core.emergencyWithdrawA();
        vm.prank(carol);
        core.emergencyWithdrawB();
        assertEq(core.getPool(Pool.A).totalStaked, 0);
        assertEq(core.getPool(Pool.B).totalStaked, 0);

        (, uint256 bobRewards,) = core.userInfoA(bob);
        (, uint256 carolRewards,) = core.userInfoB(carol);
        assertApproxEqAbs(bobRewards, 400e18, 1e9, "bob booked ~400");
        assertApproxEqAbs(carolRewards, 400e18, 1e9, "carol booked ~400");

        vm.warp(block.timestamp + 7 days);
        core.timeoutShutdown();
        vm.prank(alice);
        core.setFeeRecipient(treasury);
        vm.warp(block.timestamp + 365 days);
        vm.prank(alice);
        core.forceShutdownFinalize();

        PoolInfo memory pA = core.getPool(Pool.A);
        PoolInfo memory pB = core.getPool(Pool.B);
        assertEq(pA.bookedUserRewards, bobRewards, "A booked kept");
        assertEq(pA.totalPending, bobRewards, "A pending trimmed only to booked");
        assertEq(pB.bookedUserRewards, carolRewards, "B booked kept");
        assertEq(pB.totalPending, carolRewards, "B pending trimmed only to booked");

        assertApproxEqAbs(tokenB.balanceOf(treasury), 1200e18, 1e9, "treasury got unspent budgets only");

        vm.prank(bob);
        core.claimA();
        vm.prank(carol);
        core.claimB();
        assertEq(tokenB.balanceOf(bob), bobRewards, "bob claimed full A rewards");
        assertEq(tokenB.balanceOf(carol), 100e18 + carolRewards, "carol: principal + full B rewards");

        assertEq(core.getPool(Pool.A).bookedUserRewards, 0);
        assertEq(core.getPool(Pool.B).bookedUserRewards, 0);
    }

    /// #3) timeoutShutdown edge cases
    function testRegress_TimeoutShutdownEdgeCases() public {
        // Not in emergency: revert
        vm.expectRevert(DualPoolRewardEngine.WrongState.selector);
        core.timeoutShutdown();

        // Enable emergency
        vm.prank(ops);
        core.enableEmergencyMode();

        // Before 7 days: revert
        vm.warp(block.timestamp + 6 days);
        vm.expectRevert(
            abi.encodeWithSelector(DualPoolRewardEngine.EmergencyTimeoutNotReached.selector, block.timestamp + 1 days)
        );
        core.timeoutShutdown();
        assertFalse(core.shutdownMode());

        // Exactly 7 days: success
        vm.warp(block.timestamp + 1 days);
        core.timeoutShutdown();
        assertTrue(core.shutdownMode());
        assertEq(core.shutdownAt(), block.timestamp);

        // Already shutdown: revert
        vm.expectRevert(DualPoolRewardEngine.AlreadyShutDown.selector);
        core.timeoutShutdown();
    }

    /// #2) Pause-expired withdraw should be fee-exempt (like shutdown)
    function testRegress_PauseExpiredFeeExempt() public {
        _stakeB(bob, 100e18);
        // Bob is still in lock period
        assertLt(block.timestamp, core.unlockTimeB(bob));

        vm.prank(ops);
        core.pause();

        // After 72h pause timeout, withdraw during lock period should be fee-free
        vm.warp(block.timestamp + 72 hours);
        vm.prank(bob);
        core.withdrawB(100e18);

        // Full principal returned (no penalty despite being in lock period)
        assertEq(tokenB.balanceOf(bob), 100e18, "pause-expired early exit is fee-exempt");
        assertEq(core.unclaimedFeesB(), 0, "no fees charged");
    }

    /// #2) Pause-expired claims are open and exempt minClaimAmount.
    ///     Before 72h: PausedStatus. At 72h: claim succeeds even though rewards < minClaimAmount.
    function testRegress_PauseExpiredClaimExemptsMinClaim() public {
        _stakeA(bob, 100e18);
        _fundAndSchedule(Pool.A, 1_000e6, 10 days); // tiny budget so rewards < minClaim

        vm.warp(block.timestamp + 1 days);
        vm.prank(alice);
        core.setMinClaimAmount(1e17); // MAX_MIN_CLAIM_AMOUNT

        vm.prank(ops);
        core.pause();

        // Before timeout: paused blocks claim
        vm.prank(bob);
        vm.expectRevert(DualPoolRewardEngine.PausedStatus.selector);
        core.claimA();

        // After 72h: claim succeeds despite rewards < minClaimAmount
        vm.warp(block.timestamp + 72 hours);
        PoolInfo memory p = core.getPool(Pool.A);
        assertGt(p.rewardRate, 0);
        assertLt(p.rewardRate * 1 days, core.minClaimAmount(), "reward is below minClaim");

        vm.prank(bob);
        core.claimA();

        (, uint256 rewardsAfter,) = core.userInfoA(bob);
        assertEq(rewardsAfter, 0, "claim paid out after pause timeout");
        assertGt(tokenB.balanceOf(bob), 0, "rewards received");
    }

    /// #2) forceClaimAll 在暂停 72h 边界：72h-1 秒拒绝，恰好 72h 放行并豁免 minClaim；
    ///     冷却是独立条件，超时后仍生效。
    function testRegress_PauseExpiredForceClaimAllBoundaryAndCooldown() public {
        _stakeA(bob, 100e18);
        _fundAndSchedule(Pool.A, 1_000e6, 10 days); // 小预算，奖励低于 minClaim

        vm.warp(block.timestamp + 1 days);
        vm.prank(alice);
        core.setMinClaimAmount(1e17);

        vm.prank(ops);
        core.pause();
        uint256 t = core.pausedAt() + core.MAX_PAUSE_DURATION();

        // 72h - 1 秒：仍被暂停拦住
        vm.warp(t - 1);
        vm.prank(bob);
        vm.expectRevert(DualPoolRewardEngine.PausedStatus.selector);
        core.forceClaimAll();

        // 恰好 72h：放行，且奖励低于 minClaim 也能领
        vm.warp(t);
        PoolInfo memory p = core.getPool(Pool.A);
        assertLt(p.rewardRate * 1 days, core.minClaimAmount(), "reward is below minClaim");
        vm.prank(bob);
        core.forceClaimAll();
        (, uint256 rewardsAfter,) = core.userInfoA(bob);
        assertEq(rewardsAfter, 0, "paid at exactly 72h");

        // 冷却独立于暂停计时：超时后第二次领取仍被冷却拦住
        vm.warp(t + 1);
        vm.prank(bob);
        vm.expectPartialRevert(DualPoolRewardEngine.ClaimCooldownActive.selector);
        core.forceClaimAll();
    }

    /// #4) Shutdown exempts early-exit penalty (monotonicity principle per §7.4).
    ///     Emergency exempts penalty, so Shutdown must not be stricter.
    function testRegress_ShutdownExemptsEarlyPenalty() public {
        _stakeB(bob, 100e18);
        _forceShutdown();

        vm.startPrank(bob);
        vm.expectRevert(DualPoolRewardEngine.WrongState.selector);
        core.emergencyWithdrawB();
        core.withdrawB(100e18);
        vm.stopPrank();

        // Shutdown 下提前退出不收罚金（单调性原则）
        assertEq(tokenB.balanceOf(bob), 100e18, "no penalty during shutdown");
    }

    /// #5) Early partial withdraw preserves accrued rewards (design change v1.1.18).
    ///     Users can claimB first then withdrawB to avoid forfeiture, so mandatory forfeiture was removed.
    function testRegress_PartialEarlyExitPreservesRewards() public {
        _stakeB(bob, 100e18);
        _fundAndSchedule(Pool.B, 700e18, 7 days);
        vm.warp(block.timestamp + 6 days); // still inside 7-day rolling lock

        PoolInfo memory p = core.getPool(Pool.B);
        uint256 expectedRewards = p.rewardRate * 6 days; // ≈ 600e18

        vm.prank(bob);
        core.withdrawB(1e18);

        (uint256 staked, uint256 rewards,) = core.userInfoB(bob);
        assertEq(staked, 99e18);
        assertApproxEqAbs(rewards, expectedRewards, 1e6, "exact rewards preserved after early partial exit");
    }

    /// #6) Normal-exit fee rounds UP to 1 wei when withdrawing in small chunks (Ceil fix v1.1.18).
    function testRegress_WithdrawFeeRoundsUpToNonZero() public {
        _stakeB(bob, 1e18);
        vm.warp(block.timestamp + 8 days); // unlocked, holding < 90d => withdrawFeeBP (100bp)
        vm.prank(bob);
        core.withdrawB(99);
        // 99 wei * 100bp / 10000 = 0.99 wei → Ceil → 1 wei
        assertEq(core.unclaimedFeesB(), 1, "fee rounds up to 1 wei");
    }

    /// #7) WADP caps seniority at FEE_TIER_2 (180 days) per §4.4 v1.1.18.
    ///     A 400-day-old position adding 100 TKB gets at most 180 days of seniority transferred.
    ///     Result: new stakeTimestamp ≈ now - 90 days → holding ~98 days → midTermFeeBP applies.
    function testRegress_WadpCapsSeniorityAtFeeTier2() public {
        _stakeB(bob, 100e18);
        vm.warp(block.timestamp + 400 days);
        _stakeB(bob, 100e18);
        vm.warp(block.timestamp + 8 days);
        vm.prank(bob);
        core.withdrawB(200e18);
        // 98 days holding → midTermFeeBP (50bp) → fee = 200e18 * 50/10000 = 1e18
        assertEq(core.unclaimedFeesB(), 1e18, "fee charged after seniority cap");
    }

    /// #8) compoundB respects Pool B maxTVLCap (fixed v1.1.18).
    ///     Compounding now checks `totalStakedB + rA + rB <= cap`, reverts with CapExceeded if exceeded.
    function testRegress_CompoundRespectsTVLCap() public {
        EngineHarness harness = new EngineHarness(address(tokenA), address(tokenB), CAP, 24 hours);
        harness.setAdminModule(address(adminModule));
        harness.setUserModule(address(userModule));
        harness.setAdmin(alice, true);

        harness.seedUserRewards(Pool.A, bob, 50e18);
        harness.seedPending(Pool.A, 50e18);

        vm.prank(alice);
        harness.setMaxTVLCap(Pool.B, 1);

        vm.prank(bob);
        vm.expectRevert(DualPoolRewardEngine.CapExceeded.selector);
        harness.compoundB();

        // 奖励未受影响
        (, uint256 rewardsAfter,) = harness.userInfoA(bob);
        assertEq(rewardsAfter, 50e18, "rewards untouched after revert");
    }
}
