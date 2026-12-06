// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;
import {BaseTest} from "./BaseTest.sol";
import {DualPoolStakingAdmin} from "../src/governance/DualPoolStakingAdmin.sol";
import {IDualPoolStakingAdmin} from "../src/interfaces/IDualPoolStakingAdmin.sol";
import {Pool, PoolInfo} from "../src/StakeTypes.sol";
import {DualPoolStaking} from "../src/core/DualPoolStaking.sol";
import {EngineHarness} from "./EngineHarness.sol";
import {DualPoolUserModule} from "../src/core/DualPoolUserModule.sol";
import {DualPoolAdminModule} from "../src/core/DualPoolAdminModule.sol";

contract DualPoolStakingAdminTest is BaseTest {
    function testConstructorSetsImmutables() public {
        DualPoolStakingAdmin facade =
            new DualPoolStakingAdmin(address(core), address(timelockGov), address(timelockSuper));

        assertEq(facade.core(), address(core));
        assertEq(facade.timelockGovernance(), address(timelockGov));
        assertEq(facade.timelockSuper(), address(timelockSuper));
    }

    function testConstructorEmitsFacadeDeployed() public {
        vm.expectEmit(true, true, true, false);
        emit IDualPoolStakingAdmin.FacadeDeployed(address(core), address(timelockGov), address(timelockSuper));
        new DualPoolStakingAdmin(address(core), address(timelockGov), address(timelockSuper));
    }

    function testConstructorRevertsOnZeroCore() public {
        vm.expectRevert(DualPoolStakingAdmin.ZeroAddress.selector);
        new DualPoolStakingAdmin(address(0), address(timelockGov), address(timelockSuper));
    }

    function testConstructorRevertsOnZeroGovernanceTimelock() public {
        vm.expectRevert(DualPoolStakingAdmin.ZeroAddress.selector);
        new DualPoolStakingAdmin(address(core), address(0), address(timelockSuper));
    }

    function testConstructorRevertsOnZeroSuperTimelock() public {
        vm.expectRevert(DualPoolStakingAdmin.ZeroAddress.selector);
        new DualPoolStakingAdmin(address(core), address(timelockGov), address(0));
    }

    function testConstructorRevertsOnSameTimelocks() public {
        vm.expectRevert(DualPoolStakingAdmin.SameAddress.selector);
        new DualPoolStakingAdmin(address(core), address(timelockGov), address(timelockGov));
    }

    function testConstructorRevertsOnNonContractCore() public {
        address nonContract = makeAddr("nonContract");
        vm.expectRevert(DualPoolStakingAdmin.NotAContract.selector);
        new DualPoolStakingAdmin(address(nonContract), address(timelockGov), address(timelockSuper));
    }

    function testConstructorRevertsOnNonContractGovernance() public {
        address nonContract = makeAddr("nonContract");
        vm.expectRevert(DualPoolStakingAdmin.NotAContract.selector);
        new DualPoolStakingAdmin(address(core), address(nonContract), address(timelockSuper));
    }

    function testConstructorRevertsOnNonContractSuper() public {
        address nonContract = makeAddr("nonContract");
        vm.expectRevert(DualPoolStakingAdmin.NotAContract.selector);
        new DualPoolStakingAdmin(address(core), address(timelockGov), address(nonContract));
    }

    function testScheduleRewards_RevertsForNonGov() public {
        DualPoolStakingAdmin facade =
            new DualPoolStakingAdmin(address(core), address(timelockGov), address(timelockSuper));

        address account = makeAddr("account");

        vm.prank(account);
        vm.expectRevert(DualPoolStakingAdmin.NotGovernanceTimelock.selector);
        facade.scheduleRewards(Pool.A, 10 days);
    }

    function testScheduleRewards_RevertsForSuperTimelock() public {
        DualPoolStakingAdmin facade =
            new DualPoolStakingAdmin(address(core), address(timelockGov), address(timelockSuper));

        vm.prank(address(timelockSuper));
        vm.expectRevert(DualPoolStakingAdmin.NotGovernanceTimelock.selector);
        facade.scheduleRewards(Pool.A, 10 days);
    }

    function testScheduleRewards_ForwardsAndEmitsFacadeExecuted() public {
        (DualPoolStaking newCore, DualPoolStakingAdmin facade) = _deployWithFacade();

        deal(address(tokenB), ops, 100e18);
        vm.startPrank(ops);
        tokenB.approve(address(newCore), 100e18);
        newCore.fundRewards(Pool.A, 100e18);
        vm.stopPrank();

        vm.startPrank(address(timelockGov));
        vm.expectEmit(true, true, false, true, address(facade));
        emit IDualPoolStakingAdmin.FacadeExecuted(
            IDualPoolStakingAdmin.scheduleRewards.selector, address(timelockGov), block.timestamp
        );
        facade.scheduleRewards(Pool.A, 100 days);

        assertGt(newCore.getPool(Pool.A).rewardRate, 0);
        assertEq(newCore.getPool(Pool.A).periodFinish, block.timestamp + 100 days);
    }

    function testCancelRewardSchedule_RevertsForNonGov() public {
        (DualPoolStaking newCore, DualPoolStakingAdmin facade) = _deployWithFacade();

        deal(address(tokenB), ops, 100e18);
        vm.startPrank(ops);
        tokenB.approve(address(newCore), 100e18);
        newCore.fundRewards(Pool.A, 100e18);
        vm.stopPrank();

        vm.prank(address(timelockGov));
        facade.scheduleRewards(Pool.A, 100 days);

        vm.warp(block.timestamp + 10 days);

        address account = makeAddr("account");

        vm.prank(account);
        vm.expectRevert(DualPoolStakingAdmin.NotGovernanceTimelock.selector);
        facade.cancelRewardSchedule(Pool.A);
    }

    function testCancelRewardSchedule_RevertsForSuperTimelock() public {
        (DualPoolStaking newCore, DualPoolStakingAdmin facade) = _deployWithFacade();

        deal(address(tokenB), ops, 100e18);
        vm.startPrank(ops);
        tokenB.approve(address(newCore), 100e18);
        newCore.fundRewards(Pool.A, 100e18);
        vm.stopPrank();

        vm.prank(address(timelockGov));
        facade.scheduleRewards(Pool.A, 100 days);

        vm.warp(block.timestamp + 10 days);

        vm.prank(address(timelockSuper));
        vm.expectRevert(DualPoolStakingAdmin.NotGovernanceTimelock.selector);
        facade.cancelRewardSchedule(Pool.A);
    }

    function testCancelRewardSchedule_ForwardsAndEmitsFacadeExecuted() public {
        (DualPoolStaking newCore, DualPoolStakingAdmin facade) = _deployWithFacade();

        deal(address(tokenB), ops, 100e18);
        vm.startPrank(ops);
        tokenB.approve(address(newCore), 100e18);
        newCore.fundRewards(Pool.A, 100e18);
        vm.stopPrank();

        vm.startPrank(address(timelockGov));
        facade.scheduleRewards(Pool.A, 100 days);

        vm.warp(block.timestamp + 10 days);

        vm.expectEmit(true, true, false, true, address(facade));
        emit IDualPoolStakingAdmin.FacadeExecuted(
            IDualPoolStakingAdmin.cancelRewardSchedule.selector, address(timelockGov), block.timestamp
        );
        facade.cancelRewardSchedule(Pool.A);
        PoolInfo memory poolInfoA = newCore.getPool(Pool.A);
        assertEq(poolInfoA.rewardRate, 0);
        vm.stopPrank();
    }

    function testRecoverToken_RevertsForNonGov() public {
        DualPoolStakingAdmin facade =
            new DualPoolStakingAdmin(address(core), address(timelockGov), address(timelockSuper));

        address account = makeAddr("account");

        vm.prank(account);
        vm.expectRevert(DualPoolStakingAdmin.NotGovernanceTimelock.selector);
        facade.recoverToken(tokenA, address(treasury), 10e18);
    }

    function testRecoverToken_RevertsForSuperTimelock() public {
        DualPoolStakingAdmin facade =
            new DualPoolStakingAdmin(address(core), address(timelockGov), address(timelockSuper));

        vm.prank(address(timelockSuper));
        vm.expectRevert(DualPoolStakingAdmin.NotGovernanceTimelock.selector);
        facade.recoverToken(tokenA, address(treasury), 10e18);
    }

    function testRecoverToken_ForwardsAndEmitsFacadeExecuted() public {
        (DualPoolStaking newCore, DualPoolStakingAdmin facade) = _deployWithFacade();

        deal(address(tokenA), address(newCore), 20e18);
        uint256 treasuryBefore = tokenA.balanceOf(treasury);

        vm.prank(address(timelockGov));
        vm.expectEmit(true, true, false, true, address(facade));
        emit IDualPoolStakingAdmin.FacadeExecuted(
            IDualPoolStakingAdmin.recoverToken.selector, address(timelockGov), block.timestamp
        );
        facade.recoverToken(tokenA, address(treasury), treasuryBefore + 10e18);
        assertEq(tokenA.balanceOf(treasury), 10e18);
        assertEq(tokenA.balanceOf(address(newCore)), 10e18);
    }

    function testRebalanceBudgets_RevertsForNonGov() public {
        DualPoolStakingAdmin facade =
            new DualPoolStakingAdmin(address(core), address(timelockGov), address(timelockSuper));

        address account = makeAddr("account");

        vm.prank(address(account));
        vm.expectRevert(DualPoolStakingAdmin.NotGovernanceTimelock.selector);
        facade.rebalanceBudgets(Pool.A, Pool.B, 10e18);
    }

    function testRebalanceBudgets_RevertsForSuperTimelock() public {
        DualPoolStakingAdmin facade =
            new DualPoolStakingAdmin(address(core), address(timelockGov), address(timelockSuper));

        vm.prank(address(timelockSuper));
        vm.expectRevert(DualPoolStakingAdmin.NotGovernanceTimelock.selector);
        facade.rebalanceBudgets(Pool.A, Pool.B, 10e18);
    }

    function testRebalanceBudgets_ForwardsAndEmitsFacadeExecuted() public {
        (EngineHarness harness, DualPoolStakingAdmin facade) = _newHarness();

        harness.seedPool(Pool.A, 0, 0, 0, 0, 200e18);
        harness.seedPool(Pool.B, 0, 0, 0, 0, 100e18);

        deal(address(tokenB), address(harness), 300e18);

        PoolInfo memory beforePoolInfoA = harness.getPool(Pool.A);
        PoolInfo memory beforePoolInfoB = harness.getPool(Pool.B);

        vm.prank(address(timelockGov));
        vm.expectEmit(true, true, false, true, address(facade));
        emit IDualPoolStakingAdmin.FacadeExecuted(
            IDualPoolStakingAdmin.rebalanceBudgets.selector, address(timelockGov), block.timestamp
        );
        facade.rebalanceBudgets(Pool.A, Pool.B, 100e18);

        PoolInfo memory afterPoolInfoA = harness.getPool(Pool.A);
        PoolInfo memory afterPoolInfoB = harness.getPool(Pool.B);

        assertEq(afterPoolInfoA.availableRewards, beforePoolInfoA.availableRewards - 100e18);
        assertEq(afterPoolInfoB.availableRewards, beforePoolInfoB.availableRewards + 100e18);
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

    function testClaimFees_RevertsForNonGov() public {
        DualPoolStakingAdmin facade =
            new DualPoolStakingAdmin(address(core), address(timelockGov), address(timelockSuper));

        address account = makeAddr("account");
        vm.prank(account);
        vm.expectRevert(DualPoolStakingAdmin.NotGovernanceTimelock.selector);
        facade.claimFees();
    }

    function testClaimFees_RevertsForSuperTimelock() public {
        DualPoolStakingAdmin facade =
            new DualPoolStakingAdmin(address(core), address(timelockGov), address(timelockSuper));

        vm.prank(address(timelockSuper));
        vm.expectRevert(DualPoolStakingAdmin.NotGovernanceTimelock.selector);
        facade.claimFees();
    }

    function testClaimFees_ForwardsAndEmitsFacadeExecuted() public {
        (EngineHarness harness, DualPoolStakingAdmin facade) = _newHarness();

        deal(address(tokenB), bob, 100e18);
        vm.startPrank(bob);
        tokenB.approve(address(harness), 100e18);
        harness.stakeB(100e18);
        vm.stopPrank();

        vm.warp(block.timestamp + 7 days + 1);
        vm.prank(bob);
        harness.withdrawB(100e18);

        uint256 expectedFee = 100e18 * 100 / 10_000;
        assertEq(harness.unclaimedFeesB(), expectedFee);

        vm.prank(address(timelockGov));
        facade.setFeeRecipient(treasury);

        uint256 treasuryBefore = tokenB.balanceOf(treasury);

        vm.prank(address(timelockGov));
        vm.expectEmit(true, true, false, true, address(facade));
        emit IDualPoolStakingAdmin.FacadeExecuted(
            IDualPoolStakingAdmin.claimFees.selector, address(timelockGov), block.timestamp
        );
        facade.claimFees();

        assertEq(harness.unclaimedFeesB(), 0);
        assertEq(tokenB.balanceOf(treasury), treasuryBefore + expectedFee);
    }

    function testUnpause_RevertsForNonGov() public {
        DualPoolStakingAdmin facade =
            new DualPoolStakingAdmin(address(core), address(timelockGov), address(timelockSuper));

        address account = makeAddr("account");
        vm.prank(account);
        vm.expectRevert(DualPoolStakingAdmin.NotGovernanceTimelock.selector);
        facade.unpause();
    }

    function testUnpause_RevertsForSuperTimelock() public {
        DualPoolStakingAdmin facade =
            new DualPoolStakingAdmin(address(core), address(timelockGov), address(timelockSuper));

        vm.prank(address(timelockSuper));
        vm.expectRevert(DualPoolStakingAdmin.NotGovernanceTimelock.selector);
        facade.unpause();
    }

    function testUnpause_ForwardsAndEmitsFacadeExecuted() public {
        (DualPoolStaking newCore, DualPoolStakingAdmin facade) = _deployWithFacade();

        vm.prank(ops);
        newCore.pause();
        assertTrue(newCore.paused());

        vm.warp(block.timestamp + newCore.UNPAUSE_COOLDOWN());

        vm.prank(address(timelockGov));
        vm.expectEmit(true, true, false, true, address(facade));
        emit IDualPoolStakingAdmin.FacadeExecuted(
            IDualPoolStakingAdmin.unpause.selector, address(timelockGov), block.timestamp
        );
        facade.unpause();

        assertFalse(newCore.paused());
    }

    function testActivateShutdown_RevertsForNonGov() public {
        DualPoolStakingAdmin facade =
            new DualPoolStakingAdmin(address(core), address(timelockGov), address(timelockSuper));

        address account = makeAddr("account");
        vm.prank(account);
        vm.expectRevert(DualPoolStakingAdmin.NotGovernanceTimelock.selector);
        facade.activateShutdown();
    }

    function testActivateShutdown_RevertsForSuperTimelock() public {
        DualPoolStakingAdmin facade =
            new DualPoolStakingAdmin(address(core), address(timelockGov), address(timelockSuper));

        vm.prank(address(timelockSuper));
        vm.expectRevert(DualPoolStakingAdmin.NotGovernanceTimelock.selector);
        facade.activateShutdown();
    }

    function testActivateShutdown_ForwardsAndEmitsFacadeExecuted() public {
        (DualPoolStaking newCore, DualPoolStakingAdmin facade) = _deployWithFacade();

        vm.prank(ops);
        newCore.enableEmergencyMode();

        vm.prank(address(timelockGov));
        vm.expectEmit(true, true, false, true, address(facade));
        emit IDualPoolStakingAdmin.FacadeExecuted(
            IDualPoolStakingAdmin.activateShutdown.selector, address(timelockGov), block.timestamp
        );
        facade.activateShutdown();
    }

    function testResolveBadDebt_RevertsForNonGov() public {
        DualPoolStakingAdmin facade =
            new DualPoolStakingAdmin(address(core), address(timelockGov), address(timelockSuper));

        address account = makeAddr("account");
        vm.prank(account);
        vm.expectRevert(DualPoolStakingAdmin.NotGovernanceTimelock.selector);
        facade.resolveBadDebt(100e18);
    }

    function testResolveBadDebt_RevertsForSuperTimelock() public {
        DualPoolStakingAdmin facade =
            new DualPoolStakingAdmin(address(core), address(timelockGov), address(timelockSuper));

        vm.prank(address(timelockSuper));
        vm.expectRevert(DualPoolStakingAdmin.NotGovernanceTimelock.selector);
        facade.resolveBadDebt(100e18);
    }

    function testResolveBadDebt_ForwardsAndEmitsFacadeExecuted() public {
        (EngineHarness harness, DualPoolStakingAdmin facade) = _newHarness();
        harness.seedDebt(Pool.A, 10e18);
        harness.seedPending(Pool.A, 10e18);

        deal(address(tokenB), address(timelockGov), 100e18);
        vm.prank(address(timelockGov));
        tokenB.approve(address(harness), 100e18);

        vm.prank(address(timelockGov));
        vm.expectEmit(true, true, false, true, address(facade));
        emit IDualPoolStakingAdmin.FacadeExecuted(
            IDualPoolStakingAdmin.resolveBadDebt.selector, address(timelockGov), block.timestamp
        );
        facade.resolveBadDebt(100e18);

        assertEq(harness.getPool(Pool.A).badDebt, 0);
        assertEq(harness.getPool(Pool.B).availableRewards, 90e18);
    }

    function testReanchorRewards_RevertsForNonGov() public {
        DualPoolStakingAdmin facade =
            new DualPoolStakingAdmin(address(core), address(timelockGov), address(timelockSuper));

        address account = makeAddr("account");
        vm.prank(account);
        vm.expectRevert(DualPoolStakingAdmin.NotGovernanceTimelock.selector);
        facade.reanchorRewards(Pool.A);
    }

    function testReanchorRewards_RevertsForSuperTimelock() public {
        DualPoolStakingAdmin facade =
            new DualPoolStakingAdmin(address(core), address(timelockGov), address(timelockSuper));

        vm.prank(address(timelockSuper));
        vm.expectRevert(DualPoolStakingAdmin.NotGovernanceTimelock.selector);
        facade.reanchorRewards(Pool.A);
    }

    function testReanchorRewards_ForwardsAndEmitsFacadeExecuted() public {
        (DualPoolStaking newCore, DualPoolStakingAdmin facade) = _deployWithFacade();

        deal(address(tokenB), ops, 100e18);
        vm.startPrank(ops);
        tokenB.approve(address(newCore), 100e18);
        newCore.fundRewards(Pool.A, 100e18);
        vm.stopPrank();

        vm.startPrank(address(timelockGov));
        tokenB.approve(address(timelockGov), 100e18);

        facade.scheduleRewards(Pool.A, 10 days);

        uint256 rateBefore = newCore.getPool(Pool.A).rewardRate;
        uint256 finishBefore = newCore.getPool(Pool.A).periodFinish;

        vm.expectEmit(true, true, false, true, address(facade));
        emit IDualPoolStakingAdmin.FacadeExecuted(
            IDualPoolStakingAdmin.reanchorRewards.selector, address(timelockGov), block.timestamp
        );
        facade.reanchorRewards(Pool.A);
        vm.stopPrank();

        assertEq(newCore.getPool(Pool.A).rewardRate, rateBefore);
        assertEq(newCore.getPool(Pool.A).periodFinish, finishBefore);
    }

    function testForceShutdownFinalize_RevertsForNonGov() public {
        DualPoolStakingAdmin facade =
            new DualPoolStakingAdmin(address(core), address(timelockGov), address(timelockSuper));

        address account = makeAddr("account");
        vm.prank(account);
        vm.expectRevert(DualPoolStakingAdmin.NotGovernanceTimelock.selector);
        facade.forceShutdownFinalize();
    }

    function testForceShutdownFinalize_RevertsForSuperTimelock() public {
        DualPoolStakingAdmin facade =
            new DualPoolStakingAdmin(address(core), address(timelockGov), address(timelockSuper));

        vm.prank(address(timelockSuper));
        vm.expectRevert(DualPoolStakingAdmin.NotGovernanceTimelock.selector);
        facade.forceShutdownFinalize();
    }

    function testForceShutdownFinalize_ForwardsAndEmitsFacadeExecuted() public {
        (DualPoolStaking newCore, DualPoolStakingAdmin facade) = _deployWithFacade();

        vm.prank(ops);
        newCore.enableEmergencyMode();

        vm.startPrank(address(timelockGov));

        facade.activateShutdown();

        vm.warp(block.timestamp + 1095 days);

        vm.expectEmit(true, true, false, true, address(facade));
        emit IDualPoolStakingAdmin.FacadeExecuted(
            IDualPoolStakingAdmin.forceShutdownFinalize.selector, address(timelockGov), block.timestamp
        );
        facade.forceShutdownFinalize();
        vm.stopPrank();

        PoolInfo memory poolInfoA = newCore.getPool(Pool.A);
        PoolInfo memory poolInfoB = newCore.getPool(Pool.B);
        assertEq(poolInfoA.availableRewards, 0);
        assertEq(poolInfoB.availableRewards, 0);
    }

    function testSetFeeRecipient_RevertsForNonGov() public {
        DualPoolStakingAdmin facade =
            new DualPoolStakingAdmin(address(core), address(timelockGov), address(timelockSuper));

        address account = makeAddr("account");
        vm.prank(account);
        vm.expectRevert(DualPoolStakingAdmin.NotGovernanceTimelock.selector);
        facade.setFeeRecipient(treasury);
    }

    function testSetFeeRecipient_RevertsForSuperTimelock() public {
        DualPoolStakingAdmin facade =
            new DualPoolStakingAdmin(address(core), address(timelockGov), address(timelockSuper));

        vm.prank(address(timelockSuper));
        vm.expectRevert(DualPoolStakingAdmin.NotGovernanceTimelock.selector);
        facade.setFeeRecipient(treasury);
    }

    function testSetFeeRecipient_ForwardsAndEmitsFacadeExecuted() public {
        (DualPoolStaking newCore, DualPoolStakingAdmin facade) = _deployWithFacade();

        vm.prank(address(timelockGov));
        vm.expectEmit(true, true, false, true, address(facade));
        emit IDualPoolStakingAdmin.FacadeExecuted(
            IDualPoolStakingAdmin.setFeeRecipient.selector, address(timelockGov), block.timestamp
        );
        facade.setFeeRecipient(treasury);
        assertEq(newCore.feeRecipient(), treasury);
    }

    function testSetFees_RevertsForNonGov() public {
        DualPoolStakingAdmin facade =
            new DualPoolStakingAdmin(address(core), address(timelockGov), address(timelockSuper));
        address account = makeAddr("account");
        vm.prank(account);
        vm.expectRevert(DualPoolStakingAdmin.NotGovernanceTimelock.selector);
        facade.setFees(1000, 100, 50);
    }

    function testSetFees_RevertsForSuperTimelock() public {
        DualPoolStakingAdmin facade =
            new DualPoolStakingAdmin(address(core), address(timelockGov), address(timelockSuper));

        vm.prank(address(timelockSuper));
        vm.expectRevert(DualPoolStakingAdmin.NotGovernanceTimelock.selector);
        facade.setFees(1000, 100, 50);
    }

    function testSetFees_ForwardsAndEmitsFacadeExecuted() public {
        (DualPoolStaking newCore , DualPoolStakingAdmin facade) = _deployWithFacade();

        vm.prank(address(timelockGov));
        vm.expectEmit(true, true, false, true, address(facade));
        emit IDualPoolStakingAdmin.FacadeExecuted(
            IDualPoolStakingAdmin.setFees.selector, address(timelockGov), block.timestamp
        );
        facade.setFees(1000, 100, 50);
        assertEq(newCore.penaltyFeeBP(), 1000);
        assertEq(newCore.withdrawFeeBP(), 100);
        assertEq(newCore.midTermFeeBP(), 50);
    }

    function testSetLockDuration_RevertsForNonGov() public {
        DualPoolStakingAdmin facade =
            new DualPoolStakingAdmin(address(core), address(timelockGov), address(timelockSuper));

        address account = makeAddr("account");
        vm.prank(account);
        vm.expectRevert(DualPoolStakingAdmin.NotGovernanceTimelock.selector);
        facade.setLockDuration(10 days);
    }

    function testSetLockDuration_RevertsForSuperTimelock() public {
        DualPoolStakingAdmin facade =
            new DualPoolStakingAdmin(address(core), address(timelockGov), address(timelockSuper));

        vm.prank(address(timelockSuper));
        vm.expectRevert(DualPoolStakingAdmin.NotGovernanceTimelock.selector);
        facade.setLockDuration(10 days);
    }

    function testSetLockDuration_ForwardsAndEmitsFacadeExecuted() public {
        (DualPoolStaking newCore, DualPoolStakingAdmin facade) = _deployWithFacade();

        vm.prank(address(timelockGov));
        vm.expectEmit(true, true, false, true, address(facade));
        emit IDualPoolStakingAdmin.FacadeExecuted(
            IDualPoolStakingAdmin.setLockDuration.selector, address(timelockGov), block.timestamp
        );
        facade.setLockDuration(10 days);

        assertEq(newCore.lockDuration(), 10 days);
    }

    function testSetMaxTransferFeeBP_RevertsForNonGov() public {
        DualPoolStakingAdmin facade =
            new DualPoolStakingAdmin(address(core), address(timelockGov), address(timelockSuper));

        address account = makeAddr("account");
        vm.prank(account);
        vm.expectRevert(DualPoolStakingAdmin.NotGovernanceTimelock.selector);
        facade.setMaxTransferFeeBP(1500);
    }

    function testSetMaxTransferFeeBP_RevertsForSuperTimelock() public {
        DualPoolStakingAdmin facade =
            new DualPoolStakingAdmin(address(core), address(timelockGov), address(timelockSuper));

        vm.prank(address(timelockSuper));
        vm.expectRevert(DualPoolStakingAdmin.NotGovernanceTimelock.selector);
        facade.setMaxTransferFeeBP(1500);
    }

    function testSetMaxTransferFeeBP_ForwardsAndEmitsFacadeExecuted() public {
        (DualPoolStaking newCore, DualPoolStakingAdmin facade) = _deployWithFacade();

        vm.prank(address(timelockGov));
        vm.expectEmit(true, true, false, true, address(facade));
        emit IDualPoolStakingAdmin.FacadeExecuted(
            IDualPoolStakingAdmin.setMaxTransferFeeBP.selector, address(timelockGov), block.timestamp
        );
        facade.setMaxTransferFeeBP(1500);

        assertEq(newCore.maxTransferFeeBP(), 1500);
    }

    function testSetMinClaimAmount_RevertsForNonGov() public {
        DualPoolStakingAdmin facade =
            new DualPoolStakingAdmin(address(core), address(timelockGov), address(timelockSuper));

        address account = makeAddr("account");
        vm.prank(account);
        vm.expectRevert(DualPoolStakingAdmin.NotGovernanceTimelock.selector);
        facade.setMinClaimAmount(1e16);
    }

    function testSetMinClaimAmount_RevertsForSuperTimelock() public {
        DualPoolStakingAdmin facade =
            new DualPoolStakingAdmin(address(core), address(timelockGov), address(timelockSuper));

        vm.prank(address(timelockSuper));
        vm.expectRevert(DualPoolStakingAdmin.NotGovernanceTimelock.selector);
        facade.setMinClaimAmount(1e16);
    }

    function testSetMinClaimAmount_ForwardsAndEmitsFacadeExecuted() public {
        (DualPoolStaking newCore, DualPoolStakingAdmin facade) = _deployWithFacade();

        vm.prank(address(timelockGov));
        vm.expectEmit(true, true, false, true, address(facade));
        emit IDualPoolStakingAdmin.FacadeExecuted(
            IDualPoolStakingAdmin.setMinClaimAmount.selector, address(timelockGov), block.timestamp
        );
        facade.setMinClaimAmount(1e16);

        assertEq(newCore.minClaimAmount(), 1e16);
    }

    function testSetMaxTVLCap_RevertsForNonGov() public {
        DualPoolStakingAdmin facade =
            new DualPoolStakingAdmin(address(core), address(timelockGov), address(timelockSuper));

        address account = makeAddr("account");
        vm.prank(account);
        vm.expectRevert(DualPoolStakingAdmin.NotGovernanceTimelock.selector);
        facade.setMaxTVLCap(Pool.A, 1e44);
    }

    function testSetMaxTVLCap_RevertsForSuperTimelock() public {
        DualPoolStakingAdmin facade =
            new DualPoolStakingAdmin(address(core), address(timelockGov), address(timelockSuper));

        vm.prank(address(timelockSuper));
        vm.expectRevert(DualPoolStakingAdmin.NotGovernanceTimelock.selector);
        facade.setMaxTVLCap(Pool.A, 1e44);
    }

    function testSetMaxTVLCap_ForwardsAndEmitsFacadeExecuted() public {
        (DualPoolStaking newCore, DualPoolStakingAdmin facade) = _deployWithFacade();

        vm.prank(address(timelockGov));
        vm.expectEmit(true, true, false, true, address(facade));
        emit IDualPoolStakingAdmin.FacadeExecuted(
            IDualPoolStakingAdmin.setMaxTVLCap.selector, address(timelockGov), block.timestamp
        );
        facade.setMaxTVLCap(Pool.A, 1e44);

        PoolInfo memory poolInfo = newCore.getPool(Pool.A);

        assertEq(poolInfo.maxTVLCap, 1e44);
    }

    function testSetMinEarlyExitAmountB_RevertsForNonGov() public {
        DualPoolStakingAdmin facade =
            new DualPoolStakingAdmin(address(core), address(timelockGov), address(timelockSuper));

        address account = makeAddr("account");
        vm.prank(account);
        vm.expectRevert(DualPoolStakingAdmin.NotGovernanceTimelock.selector);
        facade.setMinEarlyExitAmountB(1e14);
    }

    function testSetMinEarlyExitAmountB_RevertsForSuperTimelock() public {
        DualPoolStakingAdmin facade =
            new DualPoolStakingAdmin(address(core), address(timelockGov), address(timelockSuper));

        vm.prank(address(timelockSuper));
        vm.expectRevert(DualPoolStakingAdmin.NotGovernanceTimelock.selector);
        facade.setMinEarlyExitAmountB(1e14);
    }

    function testSetMinEarlyExitAmountB_ForwardsAndEmitsFacadeExecuted() public {
        (DualPoolStaking newCore, DualPoolStakingAdmin facade) = _deployWithFacade();

        vm.prank(address(timelockGov));
        vm.expectEmit(true, true, false, true, address(facade));
        emit IDualPoolStakingAdmin.FacadeExecuted(
            IDualPoolStakingAdmin.setMinEarlyExitAmountB.selector, address(timelockGov), block.timestamp
        );
        facade.setMinEarlyExitAmountB(1e14);

        assertEq(newCore.minEarlyExitAmountB(), 1e14);
    }

    function testSetRewardDuration_RevertsForNonGov() public {
        DualPoolStakingAdmin facade =
            new DualPoolStakingAdmin(address(core), address(timelockGov), address(timelockSuper));

        address account = makeAddr("account");
        vm.prank(account);
        vm.expectRevert(DualPoolStakingAdmin.NotGovernanceTimelock.selector);
        facade.setRewardDuration(Pool.A, 100 days);
    }

    function testSetRewardDuration_RevertsForSuperTimelock() public {
        DualPoolStakingAdmin facade =
            new DualPoolStakingAdmin(address(core), address(timelockGov), address(timelockSuper));

        vm.prank(address(timelockSuper));
        vm.expectRevert(DualPoolStakingAdmin.NotGovernanceTimelock.selector);
        facade.setRewardDuration(Pool.A, 100 days);
    }

    function testSetRewardDuration_ForwardsAndEmitsFacadeExecuted() public {
        (DualPoolStaking newCore, DualPoolStakingAdmin facade) = _deployWithFacade();

        vm.startPrank(address(timelockGov));
        vm.expectEmit(true, true, false, true, address(facade));
        emit IDualPoolStakingAdmin.FacadeExecuted(
            IDualPoolStakingAdmin.setRewardDuration.selector, address(timelockGov), block.timestamp
        );
        facade.setRewardDuration(Pool.A, 100 days);
        vm.stopPrank();

        PoolInfo memory poolInfoA = newCore.getPool(Pool.A);

        assertEq(poolInfoA.rewardDuration, 100 days);
    }

    function testSetMinStakeAmount_RevertsForNonGov() public {
        DualPoolStakingAdmin facade =
            new DualPoolStakingAdmin(address(core), address(timelockGov), address(timelockSuper));

        address account = makeAddr("account");
        vm.prank(account);
        vm.expectRevert(DualPoolStakingAdmin.NotGovernanceTimelock.selector);
        facade.setMinStakeAmount(Pool.A, 1e13);
    }

    function testSetMinStakeAmount_RevertsForSuperTimelock() public {
        DualPoolStakingAdmin facade =
            new DualPoolStakingAdmin(address(core), address(timelockGov), address(timelockSuper));

        vm.prank(address(timelockSuper));
        vm.expectRevert(DualPoolStakingAdmin.NotGovernanceTimelock.selector);
        facade.setMinStakeAmount(Pool.A, 1e13);
    }

    function testSetMinStakeAmount_ForwardsAndEmitsFacadeExecuted() public {
        (DualPoolStaking newCore, DualPoolStakingAdmin facade) = _deployWithFacade();

        vm.startPrank(address(timelockGov));
        vm.expectEmit(true, true, false, true, address(facade));
        emit IDualPoolStakingAdmin.FacadeExecuted(
            IDualPoolStakingAdmin.setMinStakeAmount.selector, address(timelockGov), block.timestamp
        );
        facade.setMinStakeAmount(Pool.A, 1e13);
        vm.stopPrank();

        PoolInfo memory poolInfoA = newCore.getPool(Pool.A);

        assertEq(poolInfoA.minStakeAmount, 1e13);
    }

    function testSetUserModule_RevertsForNonSuper() public {
        DualPoolStakingAdmin facade =
            new DualPoolStakingAdmin(address(core), address(timelockGov), address(timelockSuper));
        DualPoolUserModule userModuleAddr = new DualPoolUserModule();
        address account = makeAddr("account");
        vm.prank(account);
        vm.expectRevert(DualPoolStakingAdmin.NotSuperTimelock.selector);
        facade.setUserModule(address(userModuleAddr));
    }

    function testSetUserModule_RevertsForGovTimelock() public {
        DualPoolStakingAdmin facade =
            new DualPoolStakingAdmin(address(core), address(timelockGov), address(timelockSuper));
        DualPoolUserModule userModuleAddr = new DualPoolUserModule();
        vm.prank(address(timelockGov));
        vm.expectRevert(DualPoolStakingAdmin.NotSuperTimelock.selector);
        facade.setUserModule(address(userModuleAddr));
    }

    function testSetUserModule_ForwardsAndEmitsFacadeExecuted() public {
        (DualPoolStaking newCore, DualPoolStakingAdmin facade) = _deployWithFacade();

        vm.startPrank(address(timelockSuper));
        vm.expectEmit(true, true, false, true, address(facade));
        emit IDualPoolStakingAdmin.FacadeExecuted(
            IDualPoolStakingAdmin.setUserModule.selector, address(timelockSuper), block.timestamp
        );
        DualPoolUserModule userModuleAddr = new DualPoolUserModule();
        facade.setUserModule(address(userModuleAddr));
        vm.stopPrank();

        assertEq(newCore.userModule(), address(userModuleAddr));
    }

    function testSetAdminModule_RevertsForNonSuper() public {
        DualPoolStakingAdmin facade =
            new DualPoolStakingAdmin(address(core), address(timelockGov), address(timelockSuper));
        DualPoolAdminModule adminModuleAddr = new DualPoolAdminModule();
        address account = makeAddr("account");
        vm.prank(account);
        vm.expectRevert(DualPoolStakingAdmin.NotSuperTimelock.selector);
        facade.setUserModule(address(adminModuleAddr));
    }

    function testSetAdminModule_RevertsForGovTimelock() public {
        DualPoolStakingAdmin facade =
            new DualPoolStakingAdmin(address(core), address(timelockGov), address(timelockSuper));
        DualPoolAdminModule adminModuleAddr = new DualPoolAdminModule();
        vm.prank(address(timelockGov));
        vm.expectRevert(DualPoolStakingAdmin.NotSuperTimelock.selector);
        facade.setUserModule(address(adminModuleAddr));
    }

    function testSetAdminModule_ForwardsAndEmitsFacadeExecuted() public {
        (DualPoolStaking newCore, DualPoolStakingAdmin facade) = _deployWithFacade();

        vm.startPrank(address(timelockSuper));
        vm.expectEmit(true, true, false, true, address(facade));
        emit IDualPoolStakingAdmin.FacadeExecuted(
            IDualPoolStakingAdmin.setAdminModule.selector, address(timelockSuper), block.timestamp
        );
        DualPoolAdminModule adminModuleAddr = new DualPoolAdminModule();
        facade.setAdminModule(address(adminModuleAddr));
        vm.stopPrank();

        assertEq(newCore.adminModule(), address(adminModuleAddr));
    }

    function testSetAdmin_RevertsForNonSuper() public {
        DualPoolStakingAdmin facade =
            new DualPoolStakingAdmin(address(core), address(timelockGov), address(timelockSuper));
        address account = makeAddr("account");
        
        vm.prank(account);
        vm.expectRevert(DualPoolStakingAdmin.NotSuperTimelock.selector);
        facade.setAdmin(bob,true);
    }

    function testSetAdmin_RevertsForGovTimelock() public {
        DualPoolStakingAdmin facade =
            new DualPoolStakingAdmin(address(core), address(timelockGov), address(timelockSuper));
        vm.prank(address(timelockGov));
        vm.expectRevert(DualPoolStakingAdmin.NotSuperTimelock.selector);
        facade.setAdmin(bob,true);
    }

    function testSetAdmin_ForwardsAndEmitsFacadeExecuted() public {
        (DualPoolStaking newCore, DualPoolStakingAdmin facade) = _deployWithFacade();

        vm.startPrank(address(timelockSuper));
        vm.expectEmit(true, true, false, true, address(facade));
        emit IDualPoolStakingAdmin.FacadeExecuted(
            IDualPoolStakingAdmin.setAdmin.selector, address(timelockSuper), block.timestamp
        );
        facade.setAdmin(bob,true);
        vm.stopPrank();

        assertTrue(newCore.hasRole(ADMIN_ROLE, bob));
    }

    function testSetOperator_RevertsForNonSuper() public {
        DualPoolStakingAdmin facade =
            new DualPoolStakingAdmin(address(core), address(timelockGov), address(timelockSuper));
        address account = makeAddr("account");
        
        vm.prank(account);
        vm.expectRevert(DualPoolStakingAdmin.NotSuperTimelock.selector);
        facade.setOperator(bob,true);
    }

    function testSetOperator_RevertsForGovTimelock() public {
        DualPoolStakingAdmin facade =
            new DualPoolStakingAdmin(address(core), address(timelockGov), address(timelockSuper));
        vm.prank(address(timelockGov));
        vm.expectRevert(DualPoolStakingAdmin.NotSuperTimelock.selector);
        facade.setOperator(bob,true);
    }

    function testSetOperator_ForwardsAndEmitsFacadeExecuted() public {
        (DualPoolStaking newCore, DualPoolStakingAdmin facade) = _deployWithFacade();

        vm.startPrank(address(timelockSuper));
        vm.expectEmit(true, true, false, true, address(facade));
        emit IDualPoolStakingAdmin.FacadeExecuted(
            IDualPoolStakingAdmin.setOperator.selector, address(timelockSuper), block.timestamp
        );
        facade.setOperator(bob,true);
        vm.stopPrank();

        assertTrue(newCore.hasRole(OPERATOR_ROLE, bob));
    }

    function testTransferSuperAdmin_RevertsForNonSuper() public {
        DualPoolStakingAdmin facade =
            new DualPoolStakingAdmin(address(core), address(timelockGov), address(timelockSuper));
        address account = makeAddr("account");
        
        vm.prank(account);
        vm.expectRevert(DualPoolStakingAdmin.NotSuperTimelock.selector);
        facade.transferSuperAdmin(bob);
    }

    function testTransferSuperAdmin_RevertsForGovTimelock() public {
        DualPoolStakingAdmin facade =
            new DualPoolStakingAdmin(address(core), address(timelockGov), address(timelockSuper));
        vm.prank(address(timelockGov));
        vm.expectRevert(DualPoolStakingAdmin.NotSuperTimelock.selector);
        facade.transferSuperAdmin(bob);
    }

    function testTransferSuperAdmin_ForwardsAndEmitsFacadeExecuted() public {
        (DualPoolStaking newCore, DualPoolStakingAdmin facade) = _deployWithFacade();

        bytes32 defaultAdminRole = newCore.DEFAULT_ADMIN_ROLE();

        vm.startPrank(address(timelockSuper));
        vm.expectEmit(true, true, false, true, address(facade));
        emit IDualPoolStakingAdmin.FacadeExecuted(
            IDualPoolStakingAdmin.transferSuperAdmin.selector, address(timelockSuper), block.timestamp
        );
        facade.transferSuperAdmin(bob);
        vm.stopPrank();

        assertTrue(newCore.hasRole(defaultAdminRole, bob));
        assertFalse(newCore.hasRole(defaultAdminRole, address(facade)));
        assertEq(newCore.owner(), bob);
    }

    function testResolveBadDebt_PaysFromGovernanceTimelock() public {
        (EngineHarness harness, DualPoolStakingAdmin facade) = _newHarness();
        harness.seedDebt(Pool.A, 10e18);
        harness.seedPending(Pool.A, 10e18);

        deal(address(tokenB), address(timelockGov), 10e18);
        vm.startPrank(address(timelockGov));
        tokenB.approve(address(harness), 10e18);
        facade.resolveBadDebt(10e18);

        PoolInfo memory poolInfoA = harness.getPool(Pool.A);
        assertEq(poolInfoA.badDebt, 0);
        vm.stopPrank();
    }

    function testResolveBadDebt_RevertsWhenGovernanceLacksFunds() public {
        (EngineHarness harness, DualPoolStakingAdmin facade) = _newHarness();
        harness.seedDebt(Pool.A, 10e18);
        harness.seedPending(Pool.A, 10e18);

        deal(address(tokenB), address(timelockGov), 10e18);
        vm.startPrank(address(timelockGov));
        vm.expectRevert();
        facade.resolveBadDebt(10e18);
        vm.stopPrank();
    }
}
