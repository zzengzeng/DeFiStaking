// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";

import {Pool, PoolInfo, UserInfo} from "../src/StakeTypes.sol";
import {DualPoolStaking} from "../src/core/DualPoolStaking.sol";
import {BaseTest} from "./BaseTest.sol";
import {EngineHarness} from "./EngineHarness.sol";
import {DualPoolStakingAdmin} from "../src/governance/DualPoolStakingAdmin.sol";
import {DualPoolRewardEngine} from "../src/core/DualPoolRewardEngine.sol";
import {DualPoolStorageLayout} from "../src/core/DualPoolStorageLayout.sol";
import {Vm} from "forge-std/Vm.sol";

contract ForceShutdownFinalizeTest is BaseTest {
    function testFinalizeRevertsWhenNotShutdown() public {
        (DualPoolStaking newCore, DualPoolStakingAdmin facade) = _deployWithFacade();

        vm.prank(ops);
        newCore.enableEmergencyMode();

        vm.prank(address(facade));
        vm.expectRevert(DualPoolRewardEngine.NotShutdown.selector);
        newCore.forceShutdownFinalize();
    }

    function testFinalizeRevertsBeforeGracePeriod() public {
        (DualPoolStaking newCore, DualPoolStakingAdmin facade) = _deployWithFacade();

        vm.prank(ops);
        newCore.enableEmergencyMode();

        vm.startPrank(address(facade));
        newCore.activateShutdown();

        vm.warp(block.timestamp + 364 days);

        vm.expectRevert(DualPoolRewardEngine.GracePeriodNotMet.selector);
        newCore.forceShutdownFinalize();
        vm.stopPrank();
    }

    function testFinalizeRevertsWithStakeBeforeBypass() public {
        (DualPoolStaking newCore, DualPoolStakingAdmin facade) = _deployWithFacade();

        deal(address(tokenA), bob, 10e18);
        vm.startPrank(bob);
        tokenA.approve(address(newCore), 10e18);
        newCore.stakeA(10e18);
        vm.stopPrank();

        vm.prank(ops);
        newCore.enableEmergencyMode();

        vm.startPrank(address(facade));
        newCore.activateShutdown();

        vm.warp(block.timestamp + 400 days);

        vm.expectRevert(DualPoolRewardEngine.StillStaked.selector);
        newCore.forceShutdownFinalize();
        vm.stopPrank();
    }

    function testFinalizeWorksWithNoStakeAfterGrace() public {
        (DualPoolStaking newCore, DualPoolStakingAdmin facade) = _deployWithFacade();

        vm.prank(ops);
        newCore.enableEmergencyMode();

        vm.startPrank(address(facade));
        newCore.activateShutdown();

        vm.warp(block.timestamp + 366 days);

        PoolInfo memory poolInfoA = newCore.getPool(Pool.A);
        PoolInfo memory poolInfoB = newCore.getPool(Pool.B);

        uint256 pendingABefore = poolInfoA.totalPending;
        uint256 pendingBBefore = poolInfoB.totalPending;

        uint256 keptA = poolInfoA.totalStaked != 0 ? pendingABefore : poolInfoA.bookedUserRewards;
        uint256 keptB = poolInfoB.totalStaked != 0 ? pendingBBefore : poolInfoB.bookedUserRewards;
        uint256 trimmedA = pendingABefore - keptA;
        uint256 trimmedB = pendingBBefore - keptB;

        uint256 protectedB = poolInfoB.totalStaked + keptA + keptB;
        uint256 bookResidual =
            poolInfoA.availableRewards + poolInfoB.availableRewards + newCore.unclaimedFeesB() + trimmedA + trimmedB;

        uint256 balanceB = newCore.rewardTokenB().balanceOf(address(this));
        uint256 sweep = Math.min(bookResidual, balanceB - protectedB);
        newCore.forceShutdownFinalize();
        assertEq(sweep, bookResidual);
        vm.stopPrank();
    }

    function testFinalizeWorksWithStakeAfterBypass() public {
        (DualPoolStaking newCore, DualPoolStakingAdmin facade) = _deployWithFacade();

        deal(address(tokenA), bob, 10e18);
        vm.startPrank(bob);
        tokenA.approve(address(newCore), 10e18);
        newCore.stakeA(10e18);
        vm.stopPrank();

        vm.prank(ops);
        newCore.enableEmergencyMode();

        vm.startPrank(address(facade));
        newCore.activateShutdown();

        vm.warp(block.timestamp + 1096 days);

        PoolInfo memory poolInfoA = newCore.getPool(Pool.A);
        PoolInfo memory poolInfoB = newCore.getPool(Pool.B);

        uint256 pendingABefore = poolInfoA.totalPending;
        uint256 pendingBBefore = poolInfoB.totalPending;

        uint256 keptA = poolInfoA.totalStaked != 0 ? pendingABefore : poolInfoA.bookedUserRewards;
        uint256 keptB = poolInfoB.totalStaked != 0 ? pendingBBefore : poolInfoB.bookedUserRewards;

        newCore.forceShutdownFinalize();
        assertEq(poolInfoA.totalPending, keptA);
        assertEq(poolInfoB.totalPending, keptB);
        vm.stopPrank();
    }

    function _newHarness() internal returns (EngineHarness harness, DualPoolStakingAdmin facade) {
        harness = new EngineHarness(address(tokenA), address(tokenB), CAP, 24 hours);
        facade = new DualPoolStakingAdmin(address(harness), address(timelockGov), address(timelockSuper));
        harness.setUserModule(address(userModule));
        harness.setAdminModule(address(adminModule));
        harness.setAdmin(address(facade), true);
        harness.setOperator(ops, true);
        harness.transferSuperAdmin(address(facade));
    }

    function _countProtocolShutdownComplete(Vm.Log[] memory logs) internal pure returns (uint256 count) {
        bytes32 topic = keccak256("ProtocolShutdownComplete(uint256)");
        for (uint256 i = 0; i < logs.length; ++i) {
            if (logs[i].topics[0] == topic) ++count;
        }
    }

    function _seedDebt(EngineHarness harness, Pool pool, uint256 amount) internal {
        harness.seedDebt(pool, amount);
        harness.seedPending(pool, amount);

        PoolInfo memory p = harness.getPool(pool);
        assertEq(p.badDebt, amount);
        assertEq(p.totalPending, amount);
    }

    function testFinalizeRevertsWhenBadDebt() public {
        (EngineHarness harness, DualPoolStakingAdmin facade) = _newHarness();
        _seedDebt(harness, Pool.A, 1);

        vm.prank(ops);
        harness.enableEmergencyMode();

        vm.startPrank(address(facade));
        harness.activateShutdown();

        vm.warp(block.timestamp + 366 days);

        vm.expectRevert(DualPoolRewardEngine.BadDebtExists.selector);
        harness.forceShutdownFinalize();
        vm.stopPrank();
    }

    function testFinalizeRevertsWhenTokenAPrincipalDeficit() public {
        (EngineHarness harness, DualPoolStakingAdmin facade) = _newHarness();

        harness.seedPool(Pool.A, 0, 0, 10 days, 20e18, 100e18);

        deal(address(tokenA), bob, 10e18);

        vm.prank(ops);
        harness.enableEmergencyMode();

        vm.startPrank(address(facade));
        harness.activateShutdown();

        vm.warp(block.timestamp + 1096 days);

        vm.expectRevert(DualPoolRewardEngine.PrincipalADeficit.selector);
        harness.forceShutdownFinalize();
        vm.stopPrank();
    }

    function testFinalizeRevertsWhenUserLiabilitiesUnfunded() public {
        (EngineHarness harness, DualPoolStakingAdmin facade) = _newHarness();

        harness.seedPending(Pool.A, 10e18);
        harness.seedPending(Pool.B, 10e18);
        harness.seedPool(Pool.B, 0, 0, 10 days, 10e18, 200e18);

        deal(address(tokenB), bob, 10e18);

        vm.prank(ops);
        harness.enableEmergencyMode();

        vm.startPrank(address(facade));
        harness.activateShutdown();

        vm.warp(block.timestamp + 1096 days);

        vm.expectRevert(DualPoolRewardEngine.UserLiabilitiesUnfunded.selector);
        harness.forceShutdownFinalize();
        vm.stopPrank();
    }

    function testFinalizeSweepLimitedByBalance() public {
        (EngineHarness harness, DualPoolStakingAdmin facade) = _newHarness();

        harness.seedPending(Pool.A, 10e18);
        harness.seedPending(Pool.B, 10e18);
        harness.seedPool(Pool.A, 0, 0, 10 days, 10e18, 100e18);
        harness.seedPool(Pool.B, 0, 0, 10 days, 10e18, 200e18);

        deal(address(tokenA), address(harness), 10e18);
        deal(address(tokenB), address(harness), 50e18);

        vm.prank(ops);
        harness.enableEmergencyMode();

        vm.startPrank(address(facade));
        harness.setFeeRecipient(treasury);
        harness.activateShutdown();

        vm.warp(block.timestamp + 1096 days);

        PoolInfo memory poolInfoA = harness.getPool(Pool.A);
        PoolInfo memory poolInfoB = harness.getPool(Pool.B);

        uint256 pendingABefore = poolInfoA.totalPending;
        uint256 pendingBBefore = poolInfoB.totalPending;

        uint256 keptA = poolInfoA.totalStaked != 0 ? pendingABefore : poolInfoA.bookedUserRewards;
        uint256 keptB = poolInfoB.totalStaked != 0 ? pendingBBefore : poolInfoB.bookedUserRewards;
        uint256 trimmedA = pendingABefore - keptA;
        uint256 trimmedB = pendingBBefore - keptB;

        uint256 protectedB = poolInfoB.totalStaked + keptA + keptB;
        uint256 bookResidual =
            poolInfoA.availableRewards + poolInfoB.availableRewards + harness.unclaimedFeesB() + trimmedA + trimmedB;

        uint256 balanceB = harness.rewardTokenB().balanceOf(address(harness));
        uint256 sweep = Math.min(bookResidual, balanceB - protectedB);
        uint256 writtenDown = bookResidual - sweep;

        harness.forceShutdownFinalize();
        vm.stopPrank();

        assertEq(sweep, 20e18);
        assertEq(writtenDown, 280e18);

        assertEq(harness.writtenOffB(), writtenDown);
        assertEq(tokenB.balanceOf(treasury), sweep);
        assertEq(tokenB.balanceOf(address(harness)), protectedB);
    }

    function testFinalizeRevertsWhenFeeRecipientZeroWithSweep() public {
        (EngineHarness harness, DualPoolStakingAdmin facade) = _newHarness();

        harness.seedPending(Pool.A, 10e18);
        harness.seedPending(Pool.B, 10e18);
        harness.seedPool(Pool.A, 0, 0, 10 days, 10e18, 100e18);
        harness.seedPool(Pool.B, 0, 0, 10 days, 10e18, 200e18);

        deal(address(tokenA), address(harness), 10e18);
        deal(address(tokenB), address(harness), 50e18);

        vm.prank(ops);
        harness.enableEmergencyMode();

        vm.startPrank(address(facade));
        harness.activateShutdown();

        vm.warp(block.timestamp + 1096 days);

        vm.expectRevert(DualPoolStorageLayout.InvalidFeeRecipient.selector);
        harness.forceShutdownFinalize();
        vm.stopPrank();
    }

    function testFinalizeIsIdempotent() public {
        (EngineHarness harness, DualPoolStakingAdmin facade) = _newHarness();

        harness.seedPending(Pool.A, 10e18);
        harness.seedPending(Pool.B, 10e18);
        harness.seedPool(Pool.A, 0, 0, 10 days, 10e18, 100e18);
        harness.seedPool(Pool.B, 0, 0, 10 days, 10e18, 200e18);

        deal(address(tokenA), address(harness), 10e18);
        deal(address(tokenB), address(harness), 50e18);

        vm.prank(ops);
        harness.enableEmergencyMode();

        vm.startPrank(address(facade));
        harness.setFeeRecipient(treasury);
        harness.activateShutdown();
        vm.warp(block.timestamp + 1096 days);

        harness.forceShutdownFinalize();

        assertFalse(harness.shutdownFinalized());
        assertEq(harness.writtenOffB(), 280e18);
        assertEq(tokenB.balanceOf(treasury), 20e18);
        assertEq(tokenB.balanceOf(address(harness)), 30e18);

        harness.forceShutdownFinalize();

        assertFalse(harness.shutdownFinalized());

        PoolInfo memory afterA = harness.getPool(Pool.A);
        PoolInfo memory afterB = harness.getPool(Pool.B);
        assertEq(afterA.totalPending, 10e18);
        assertEq(afterB.totalPending, 10e18);
        assertEq(afterA.availableRewards, 0);
        assertEq(afterB.availableRewards, 0);
        assertEq(afterA.rewardRate, 0);
        assertEq(afterB.rewardRate, 0);

        assertEq(harness.unclaimedFeesB(), 0);
        assertEq(harness.writtenOffB(), 280e18);
        assertEq(tokenB.balanceOf(treasury), 20e18);
        assertEq(tokenB.balanceOf(address(harness)), 30e18);

        vm.stopPrank();
    }

    function testFinalizeEmitsProtocolShutdownCompleteOnce() public {
        (EngineHarness harness, DualPoolStakingAdmin facade) = _newHarness();

        harness.seedPending(Pool.A, 10e18);
        harness.seedPending(Pool.B, 10e18);
        harness.seedPool(Pool.A, 0, 0, 10 days, 10e18, 100e18);
        harness.seedPool(Pool.B, 0, 0, 10 days, 10e18, 200e18);

        deal(address(tokenA), address(harness), 10e18);
        deal(address(tokenB), address(harness), 50e18);

        vm.prank(ops);
        harness.enableEmergencyMode();

        vm.startPrank(address(facade));
        harness.setFeeRecipient(treasury);
        harness.activateShutdown();
        vm.warp(block.timestamp + 1096 days);

        vm.recordLogs();
        harness.forceShutdownFinalize();
        Vm.Log[] memory logs1 = vm.getRecordedLogs();

        assertEq(_countProtocolShutdownComplete(logs1), 0);
        assertFalse(harness.shutdownFinalized());

        harness.seedPool(Pool.A, 0, 0, 0, 0, 0);
        harness.seedPool(Pool.B, 0, 0, 0, 0, 0);

        vm.recordLogs();
        harness.forceShutdownFinalize();
        Vm.Log[] memory logs2 = vm.getRecordedLogs();

        assertEq(_countProtocolShutdownComplete(logs2), 1);
        assertTrue(harness.shutdownFinalized());

        vm.stopPrank();
    }

    function testFinalizeKeepsUsersAbleToWithdrawAndClaim() public {
        (DualPoolStaking newCore, DualPoolStakingAdmin facade) = _deployWithFacade();

        deal(address(tokenB), ops, 1000e18);
        vm.startPrank(ops);
        tokenB.approve(address(newCore), 1000e18);
        newCore.fundRewards(Pool.B, 1000e18);
        vm.stopPrank();

        vm.prank(address(facade));
        newCore.scheduleRewards(Pool.B, 100 days);

        deal(address(tokenB), alice, 10e18);
        vm.startPrank(alice);
        tokenB.approve(address(newCore), 10e18);
        newCore.stakeB(10e18);
        vm.stopPrank();

        vm.warp(block.timestamp + 10 days);

        vm.prank(ops);
        newCore.enableEmergencyMode();
        vm.prank(address(facade));
        newCore.setFeeRecipient(treasury);
        vm.prank(address(facade));
        newCore.activateShutdown();

        vm.warp(block.timestamp + 1096 days);

        vm.prank(address(facade));
        newCore.forceShutdownFinalize();

        uint256 pendingAfter = newCore.getPool(Pool.B).totalPending;
        assertGt(pendingAfter, 0);

        assertEq(newCore.getPool(Pool.B).totalStaked, 10e18);
        assertEq(newCore.getPool(Pool.B).totalPending, pendingAfter);
        assertEq(newCore.getPool(Pool.B).availableRewards, 0);
        assertEq(newCore.getPool(Pool.B).rewardRate, 0);
        assertFalse(newCore.shutdownFinalized());

        uint256 balBeforeClaim = tokenB.balanceOf(alice);
        vm.prank(alice);
        newCore.claimB();
        uint256 claimed = tokenB.balanceOf(alice) - balBeforeClaim;
        assertGt(claimed, 0);
        assertEq(newCore.getPool(Pool.B).totalPending, pendingAfter - claimed);

        uint256 balBeforeWithdraw = tokenB.balanceOf(alice);
        vm.prank(alice);
        newCore.withdrawB(10e18);
        assertEq(tokenB.balanceOf(alice) - balBeforeWithdraw, 10e18);

        assertEq(newCore.getPool(Pool.B).totalStaked, 0);
    }

    function testFinalizeRevertsWhenNotAdmin() public {
        (DualPoolStaking newCore, DualPoolStakingAdmin facade) = _deployWithFacade();

        vm.prank(ops);
        newCore.enableEmergencyMode();

        vm.prank(address(facade));
        newCore.activateShutdown();

        vm.warp(block.timestamp + 366 days);

        vm.prank(bob);
        vm.expectRevert();
        newCore.forceShutdownFinalize();
    }

    function testFinalizeLeavesTokenASurplus() public {
        (EngineHarness harness, DualPoolStakingAdmin facade) = _newHarness();

        harness.seedPool(Pool.A, 0, 0, 10 days, 10e18, 0);
        deal(address(tokenA), address(harness), 15e18);

        vm.prank(ops);
        harness.enableEmergencyMode();

        vm.startPrank(address(facade));
        harness.activateShutdown();
        vm.warp(block.timestamp + 1096 days);

        uint256 balanceABefore = tokenA.balanceOf(address(harness));
        assertEq(balanceABefore, 15e18);
        assertEq(harness.getPool(Pool.A).totalStaked, 10e18);

        harness.forceShutdownFinalize();

        assertEq(tokenA.balanceOf(address(harness)), balanceABefore);
        assertEq(harness.getPool(Pool.A).totalStaked, 10e18);

        assertEq(tokenA.balanceOf(address(harness)) - harness.getPool(Pool.A).totalStaked, 5e18);

        vm.stopPrank();
    }

    function testFinalizeRequiresCrankWhenCatchUpIncomplete() public {
        (EngineHarness harness, DualPoolStakingAdmin facade) = _newHarness();

        harness.seedPool(Pool.A, 0, 0, 2000 days, 10e18, 0);
        deal(address(tokenA), address(harness), 10e18);

        uint256 t0 = block.timestamp;

        vm.warp(t0 + 1501 days);
        vm.prank(ops);
        harness.enableEmergencyMode();

        vm.startPrank(address(facade));
        harness.activateShutdown();

        vm.warp(block.timestamp + 1096 days);

        vm.expectRevert(DualPoolRewardEngine.CatchUpIncomplete.selector);
        harness.forceShutdownFinalize();
        assertEq(harness.getPool(Pool.A).lastUpdateTime, 0);

        harness.crankCatchUpPool(Pool.A);
        assertEq(harness.getPool(Pool.A).lastUpdateTime, 1500 days);

        harness.forceShutdownFinalize();
        assertEq(harness.getPool(Pool.A).lastUpdateTime, harness.terminalRewardTime());

        vm.stopPrank();
    }

    function testFinalizeRevertsWhenAlreadyFinalized() public {
        (DualPoolStaking newCore, DualPoolStakingAdmin facade) = _deployWithFacade();

        vm.prank(ops);
        newCore.enableEmergencyMode();

        vm.prank(address(facade));
        newCore.activateShutdown();

        vm.warp(block.timestamp + 366 days);

        vm.prank(address(facade));
        newCore.forceShutdownFinalize();
        assertTrue(newCore.shutdownFinalized());

        vm.prank(address(facade));
        vm.expectRevert(DualPoolRewardEngine.AlreadyFinalized.selector);
        newCore.forceShutdownFinalize();
    }

    function testFinalizeTrimsOrphanPending() public {
        (EngineHarness harness, DualPoolStakingAdmin facade) = _newHarness();

        harness.seedPool(Pool.A, 0, 0, 10 days, 0, 0);
        harness.seedPending(Pool.A, 10e18);
        deal(address(tokenB), address(harness), 10e18);

        vm.prank(ops);
        harness.enableEmergencyMode();

        vm.startPrank(address(facade));
        harness.setFeeRecipient(treasury);
        harness.activateShutdown();
        vm.warp(block.timestamp + 366 days);

        uint256 nowTs = block.timestamp;

        vm.expectEmit(true, false, false, true, address(harness));
        emit DualPoolRewardEngine.OrphanTrimmed(Pool.A, 10e18, 0, 10e18, nowTs);

        harness.forceShutdownFinalize();
        vm.stopPrank();

        assertEq(harness.getPool(Pool.A).totalPending, 0);
        assertEq(tokenB.balanceOf(treasury), 10e18);
        assertEq(tokenB.balanceOf(address(harness)), 0);
        assertTrue(harness.shutdownFinalized());
    }

    function testFinalizeEmitsResidualWrittenDown() public {
        (EngineHarness harness, DualPoolStakingAdmin facade) = _newHarness();

        harness.seedPool(Pool.A, 0, 0, 10 days, 0, 0);
        harness.seedPending(Pool.A, 10e18);
        deal(address(tokenB), address(harness), 4e18);

        vm.prank(ops);
        harness.enableEmergencyMode();

        vm.startPrank(address(facade));
        harness.setFeeRecipient(treasury);
        harness.activateShutdown();
        vm.warp(block.timestamp + 366 days);

        uint256 nowTs = block.timestamp;
        uint256 expectedWrittenDown = 6e18;

        vm.expectEmit(address(harness));
        emit DualPoolRewardEngine.ResidualWrittenDown(expectedWrittenDown, expectedWrittenDown, nowTs);

        harness.forceShutdownFinalize();
        vm.stopPrank();

        assertEq(harness.writtenOffB(), expectedWrittenDown);
        assertEq(tokenB.balanceOf(treasury), 4e18);
        assertEq(tokenB.balanceOf(address(harness)), 0);
        assertTrue(harness.shutdownFinalized());
    }

    function testFinalizeTrimsOnlyPoolWithoutStake() public {
        (EngineHarness harness, DualPoolStakingAdmin facade) = _newHarness();
        harness.seedPool(Pool.A, 0, 0, 10 days, 10e18, 0);
        harness.seedPool(Pool.B, 0, 0, 10 days, 0, 0);
        harness.seedPending(Pool.A, 20e18);
        harness.seedPending(Pool.B, 20e18);

        deal(address(tokenA), address(harness), 10e18);
        deal(address(tokenB), address(harness), 40e18);

        vm.prank(ops);
        harness.enableEmergencyMode();

        vm.startPrank(address(facade));
        harness.setFeeRecipient(treasury);
        harness.activateShutdown();
        vm.warp(block.timestamp + 1096 days);

        uint256 nowTs = block.timestamp;

        vm.expectEmit(address(harness));
        emit DualPoolRewardEngine.OrphanTrimmed(Pool.B, 20e18, 0, 20e18, nowTs);

        harness.forceShutdownFinalize();
        vm.stopPrank();

        assertEq(harness.getPool(Pool.A).totalPending, 20e18);
        assertEq(harness.getPool(Pool.B).totalPending, 0);

        assertFalse(harness.shutdownFinalized());

        assertEq(tokenB.balanceOf(treasury), 20e18);
    }
}
