// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {BaseTest} from "./BaseTest.sol";
import {Pool, PoolInfo} from "../src/StakeTypes.sol";
import {DualPoolRewardEngine} from "../src/core/DualPoolRewardEngine.sol";

/// @dev A plausible "v2" user module that adds one state variable after the shared layout.
contract UserModuleV2WithNewVar is DualPoolRewardEngine {
    address public lastStaker; // lands in slot 51 offset 1 == core `_owner`

    function stakeA(uint256) external {
        lastStaker = msg.sender;
    }
}

/// @notice Audit PoCs (temporary, not part of the suite). Each test PASSES when the reported issue is reproducible.
contract AuditPoCTest is BaseTest {
    /// 7) Adding one state var to a module overwrites the core's Ownable `_owner` through delegatecall.
    function testPoC_ModuleNewVarOverwritesCoreOwner() public {
        UserModuleV2WithNewVar v2 = new UserModuleV2WithNewVar();
        vm.prank(deployer);
        core.setUserModule(address(v2));
        assertEq(core.owner(), deployer);

        vm.prank(bob);
        core.stakeA(1);
        assertEq(core.owner(), bob, "random user became owner of core");
    }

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

    /// 3) After shutdown, emergencyWithdraw is disabled and withdrawB still charges the early-exit penalty
    ///    (and forfeits rewards) while the user's rolling lock is active.
    function testPoC_ShutdownStillChargesEarlyPenalty() public {
        _stakeB(bob, 100e18);
        _forceShutdown();

        vm.startPrank(bob);
        vm.expectRevert(DualPoolRewardEngine.WrongState.selector);
        core.emergencyWithdrawB();
        core.withdrawB(100e18);
        vm.stopPrank();

        assertEq(tokenB.balanceOf(bob), 90e18, "10% penalty charged during shutdown");
    }

    /// 5) A tiny early partial withdraw (1 token of 100) forfeits ALL accrued Pool B rewards of the whole position.
    function testPoC_PartialEarlyExitForfeitsAllRewards() public {
        _stakeB(bob, 100e18);
        _fundAndSchedule(Pool.B, 700e18, 7 days);
        vm.warp(block.timestamp + 6 days); // still inside 7-day rolling lock

        vm.prank(bob);
        core.withdrawB(1e18);

        (uint256 staked, uint256 rewards,) = core.userInfoB(bob);
        assertEq(staked, 99e18);
        assertEq(rewards, 0, "~600 TKB rewards wiped by a 1-token early exit");
    }

    /// 6) Normal-exit fee rounds down to zero when withdrawing in small chunks.
    function testPoC_WithdrawFeeRoundsToZero() public {
        _stakeB(bob, 1e18);
        vm.warp(block.timestamp + 8 days); // unlocked, holding < 90d => withdrawFeeBP (100bp)
        vm.prank(bob);
        core.withdrawB(99);
        assertEq(core.unclaimedFeesB(), 0, "no fee charged");
    }

    /// 8) WADP lets an aged position shelter fresh capital from the holding-period fee:
    ///    100 TKB aged 400d + 100 TKB fresh -> WADP age 200d -> exit after 8 days pays 0 fee on all 200.
    function testPoC_WadpAgedPositionSheltersFreshCapital() public {
        _stakeB(bob, 100e18);
        vm.warp(block.timestamp + 400 days);
        _stakeB(bob, 100e18);
        vm.warp(block.timestamp + 8 days);
        vm.prank(bob);
        core.withdrawB(200e18);
        assertEq(core.unclaimedFeesB(), 0, "fresh 100 TKB held 8 days paid no fee");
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
