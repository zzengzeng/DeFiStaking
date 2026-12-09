// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {BaseTest} from "./BaseTest.sol";
import {Pool, PoolInfo} from "../src/StakeTypes.sol";
import {DualPoolRewardEngine} from "../src/core/DualPoolRewardEngine.sol";

/// @notice Audit PoCs (temporary, not part of the suite). Each test PASSES when the reported issue is reproducible.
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

    /// 1) Operator (0h hot key) pause blocks every principal exit; no emergency path while merely paused.
    function testPoC_PauseFreezesAllPrincipalExits() public {
        _stakeA(bob, 100e18);
        _stakeB(bob, 100e18);

        vm.prank(ops);
        core.pause();

        vm.warp(block.timestamp + 72 hours); // longer than super-timelock delay

        vm.startPrank(bob);
        vm.expectRevert(DualPoolRewardEngine.PausedStatus.selector);
        core.withdrawA(1e18);
        vm.expectRevert(DualPoolRewardEngine.PausedStatus.selector);
        core.withdrawB(1e18);
        vm.expectRevert(DualPoolRewardEngine.WrongState.selector);
        core.emergencyWithdrawA();
        vm.expectRevert(DualPoolRewardEngine.WrongState.selector);
        core.emergencyWithdrawB();
        vm.stopPrank();

        // After admin unpauses, operator can immediately re-pause (no limit / cooldown on pause).
        vm.prank(alice);
        core.unpause();
        vm.prank(ops);
        core.pause();
        assertTrue(core.paused());
    }

    /// 2) Operator alone enables emergency: rewards cannot be claimed; the only exit forfeits them,
    ///    and forfeited rewards later get swept to feeRecipient at finalize.
    function testPoC_EmergencyForfeitsRewardsToTreasury() public {
        _stakeA(bob, 100e18);
        _fundAndSchedule(Pool.A, 1000e18, 10 days);
        vm.warp(block.timestamp + 5 days);

        vm.prank(ops);
        core.enableEmergencyMode();

        vm.startPrank(bob);
        vm.expectRevert(DualPoolRewardEngine.EmergencyStatus.selector);
        core.claimA();
        vm.expectRevert(DualPoolRewardEngine.EmergencyStatus.selector);
        core.forceClaimAll();
        core.emergencyWithdrawA();
        vm.stopPrank();

        (, uint256 rewards,) = core.userInfoA(bob);
        assertEq(rewards, 0, "bob rewards forfeited");
        uint256 forfeitedToB = core.getPool(Pool.B).availableRewards;
        assertApproxEqAbs(forfeitedToB, 500e18, 1e6, "~500 TKB forfeited into Pool B budget");

        vm.startPrank(alice);
        core.setFeeRecipient(treasury);
        core.activateShutdown();
        vm.stopPrank();
        vm.warp(block.timestamp + 365 days);
        vm.prank(alice);
        core.forceShutdownFinalize();

        // treasury receives bob's forfeited rewards + the unspent half of the budget
        assertApproxEqAbs(tokenB.balanceOf(treasury), 1000e18, 1e6, "treasury swept everything");
        assertEq(tokenB.balanceOf(bob), 0, "bob got no rewards");
    }

    /// 3) Shutdown exempts early-exit penalty (monotonicity principle per §7.4).
    ///    Emergency exempts penalty, so Shutdown must not be stricter.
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

    /// 5) Early partial withdraw preserves accrued rewards (design change v1.1.17).
    ///    Users can claimB first then withdrawB to avoid forfeiture, so mandatory forfeiture was removed.
    function testPoC_PartialEarlyExitPreservesRewards() public {
        _stakeB(bob, 100e18);
        _fundAndSchedule(Pool.B, 700e18, 7 days);
        vm.warp(block.timestamp + 6 days); // still inside 7-day rolling lock

        vm.prank(bob);
        core.withdrawB(1e18);

        (uint256 staked, uint256 rewards,) = core.userInfoB(bob);
        assertEq(staked, 99e18);
        assertGt(rewards, 0, "rewards preserved after early partial exit");
    }

    /// 6) Normal-exit fee rounds down to zero when withdrawing in small chunks.
    function testPoC_WithdrawFeeRoundsToZero() public {
        _stakeB(bob, 1e18);
        vm.warp(block.timestamp + 8 days); // unlocked, holding < 90d => withdrawFeeBP (100bp)
        vm.prank(bob);
        core.withdrawB(99);
        assertEq(core.unclaimedFeesB(), 0, "no fee charged");
    }

    /// 8) WADP caps seniority at FEE_TIER_2 (180 days) per §4.4 v1.1.17.
    ///    A 400-day-old position adding 100 TKB gets at most 180 days of seniority transferred.
    ///    Result: new stakeTimestamp ≈ now - 90 days → holding ~98 days → midTermFeeBP applies.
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

    /// 4) compoundB bypasses Pool B maxTVLCap.
    function testPoC_CompoundBypassesTVLCap() public {
        _stakeB(bob, 100e18);
        _fundAndSchedule(Pool.B, 1000e18, 10 days);
        vm.prank(alice);
        core.setMaxTVLCap(Pool.B, 100e18);
        vm.warp(block.timestamp + 5 days);

        vm.prank(bob);
        core.compoundB();
        assertGt(core.getPool(Pool.B).totalStaked, 100e18, "totalStaked exceeds cap");
    }
}
