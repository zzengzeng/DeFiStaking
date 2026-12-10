// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {BaseTest} from "./BaseTest.sol";
import {Pool, PoolInfo} from "../src/StakeTypes.sol";
import {DualPoolRewardEngine} from "../src/core/DualPoolRewardEngine.sol";
import {DualPoolStaking} from "../src/core/DualPoolStaking.sol";
import {EngineHarness} from "./EngineHarness.sol";

/// @notice 混合测试文件：部分为回归测试（通过=已修复），部分为未修复 PoC（通过=问题仍存在）。
/// @dev 已修复：#2 暂停超时退出、#3 Emergency 不没收奖励、#4 Shutdown 免罚金、#5 Early Exit 奖励保留、
///           #6 手续费向上取整、#7 WADP 资历封顶、#8 Compound 尊重 TVL cap。
/// @dev 待全部修复后，本文件可删除，测试移至正式测试文件。
contract AuditPoCTest is BaseTest {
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

    /// #4) Shutdown exempts early-exit penalty (monotonicity principle per §7.4).
    ///     Emergency exempts penalty, so Shutdown must not be stricter.
    function testPoC_ShutdownExemptsEarlyPenalty() public {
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
    function testPoC_PartialEarlyExitPreservesRewards() public {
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
    function testPoC_WithdrawFeeRoundsUpToNonZero() public {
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
    function testPoC_WadpCapsSeniorityAtFeeTier2() public {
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
    function testPoC_CompoundRespectsTVLCap() public {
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
