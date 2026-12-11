// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {BaseTest} from "./BaseTest.sol";
import {Pool, PoolInfo} from "../src/StakeTypes.sol";
import {IAccessControl} from "@openzeppelin/contracts/access/IAccessControl.sol";
import {DualPoolRewardEngine} from "../src/core/DualPoolRewardEngine.sol";
import {DualPoolStaking} from "../src/core/DualPoolStaking.sol";
import {DualPoolStakingAdmin} from "../src/governance/DualPoolStakingAdmin.sol";
import {EngineHarness} from "./EngineHarness.sol";
import {DualPoolAdminModule} from "../src/core/DualPoolAdminModule.sol";

contract ReanchorRewardsTest is BaseTest {
    function testReanchorRewardsRevertsWhenNotAdmin() public {
        bytes memory err =
            abi.encodeWithSelector(IAccessControl.AccessControlUnauthorizedAccount.selector, bob, ADMIN_ROLE);
        vm.prank(bob);
        vm.expectRevert(err);
        core.reanchorRewards(Pool.A);
    }

    function testReanchorRewardsRevertsInEmergency() public {
        (DualPoolStaking newCore, DualPoolStakingAdmin facade) = _deployWithFacade();

        vm.prank(ops);
        newCore.enableEmergencyMode();

        vm.prank(address(facade));
        vm.expectRevert(DualPoolRewardEngine.WrongState.selector);
        newCore.reanchorRewards(Pool.A);
    }

    function testReanchorRewardsRevertsInShutdown() public {
        (DualPoolStaking newCore, DualPoolStakingAdmin facade) = _deployWithFacade();

        vm.prank(ops);
        newCore.enableEmergencyMode();

        vm.prank(address(facade));
        newCore.activateShutdown();

        vm.prank(address(facade));
        vm.expectRevert(DualPoolRewardEngine.WrongState.selector);
        newCore.reanchorRewards(Pool.A);
    }

    function testReanchorRewardsWorksWhenPaused() public {
        (DualPoolStaking newCore, DualPoolStakingAdmin facade) = _deployWithFacade();

        deal(address(tokenB), ops, 10000e18);

        vm.prank(ops);
        tokenB.approve(address(newCore), 10000e18);

        vm.prank(ops);
        newCore.fundRewards(Pool.A, 10000e18);

        vm.prank(address(facade));
        newCore.scheduleRewards(Pool.A, 864000);

        vm.prank(ops);
        newCore.pause();

        vm.warp(block.timestamp + 1000);

        vm.prank(address(facade));
        newCore.reanchorRewards(Pool.A);

        PoolInfo memory poolInfo = newCore.getPool(Pool.A);
        assertEq(poolInfo.lastUpdateTime, newCore.pausedAt());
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

    function _seedDebt(EngineHarness harness, Pool pool, uint256 amount) internal {
        harness.seedDebt(pool, amount);
        harness.seedPending(pool, amount);

        PoolInfo memory p = harness.getPool(pool);
        assertEq(p.badDebt, amount);
        assertEq(p.totalPending, amount);
    }

    function testReanchorRewardsRevertsWhenBadDebtA() public {
        (EngineHarness harness, DualPoolStakingAdmin facade) = _newHarness();

        _seedDebt(harness, Pool.A, 1);

        vm.prank(address(facade));
        vm.expectRevert(DualPoolRewardEngine.BadDebtExists.selector);
        harness.reanchorRewards(Pool.A);
    }

    function testReanchorRewardsRevertsWhenBadDebtB() public {
        (EngineHarness harness, DualPoolStakingAdmin facade) = _newHarness();

        _seedDebt(harness, Pool.B, 1);

        vm.prank(address(facade));
        vm.expectRevert(DualPoolRewardEngine.BadDebtExists.selector);
        harness.reanchorRewards(Pool.B);
    }

    function testReanchorRewardsRevertsWhenCatchUpIncomplete() public {
        (EngineHarness harness, DualPoolStakingAdmin facade) = _newHarness();

        harness.seedPool(Pool.A, 1e18, 0, 2000 days, 1e21, 864e22);

        vm.warp(block.timestamp + 2000 days);

        vm.prank(address(facade));
        vm.expectRevert(DualPoolRewardEngine.CatchUpIncomplete.selector);
        harness.reanchorRewards(Pool.A);
    }

    function testReanchorRewardsRevertsWhenNoBudget() public {
        (DualPoolStaking newCore, DualPoolStakingAdmin facade) = _deployWithFacade();

        vm.prank(address(facade));
        vm.expectRevert(DualPoolRewardEngine.NoRewardBudget.selector);
        newCore.reanchorRewards(Pool.A);
    }

    function testReanchorRewardsActiveWindowRecomputesRate() public {
        (DualPoolStaking newCore, DualPoolStakingAdmin facade) = _deployWithFacade();

        deal(address(tokenB), ops, 864e18);
        vm.startPrank(ops);
        tokenB.approve(address(newCore), 864e18);
        newCore.fundRewards(Pool.A, 864e18);
        vm.stopPrank();

        vm.prank(address(facade));
        newCore.scheduleRewards(Pool.A, 100 days);

        vm.warp(block.timestamp + 10 days);

        PoolInfo memory beforePoolInfo = newCore.getPool(Pool.A);

        vm.prank(address(facade));
        newCore.reanchorRewards(Pool.A);

        PoolInfo memory afterPoolInfo = newCore.getPool(Pool.A);

        assertEq(beforePoolInfo.periodFinish, afterPoolInfo.periodFinish);
        assertEq(beforePoolInfo.lastUpdateTime, afterPoolInfo.lastUpdateTime - 10 days);
        assertEq(beforePoolInfo.availableRewards, afterPoolInfo.availableRewards);
    }

    function testReanchorRewardsActiveWindowClampsToMaxRate() public {
        (DualPoolStaking newCore, DualPoolStakingAdmin facade) = _deployWithFacade();
        uint256 maxRate = newCore.maxRewardRateA();
        uint256 amount = maxRate * 10 days;
        deal(address(tokenB), ops, amount);
        vm.startPrank(ops);
        tokenB.approve(address(newCore), amount);
        newCore.fundRewards(Pool.A, amount);
        vm.stopPrank();

        vm.prank(address(facade));
        newCore.scheduleRewards(Pool.A, 10 days);

        vm.warp(block.timestamp + 5 days);

        vm.prank(address(facade));
        newCore.reanchorRewards(Pool.A);

        PoolInfo memory afterPoolInfo = newCore.getPool(Pool.A);
        assertEq(afterPoolInfo.rewardRate, maxRate);
    }

    function testReanchorRewardsActiveWindowMicroEmission() public {
        (EngineHarness harness, DualPoolStakingAdmin facade) = _newHarness();

        uint256 tinyBudget = 100;

        deal(address(tokenB), ops, tinyBudget);
        vm.startPrank(ops);
        tokenB.approve(address(harness), tinyBudget);
        harness.fundRewards(Pool.A, tinyBudget);
        vm.stopPrank();

        harness.seedPool(Pool.A, 1, 0, 10 days, 0, tinyBudget);

        vm.warp(block.timestamp + 9 days);

        vm.prank(address(facade));
        harness.reanchorRewards(Pool.A);

        PoolInfo memory afterPoolInfo = harness.getPool(Pool.A);
        assertEq(afterPoolInfo.rewardRate, 1);
    }

    function testReanchorRewardsExpiredWindowSchedulesNewWindow() public {
        (DualPoolStaking newCore, DualPoolStakingAdmin facade) = _deployWithFacade();
        deal(address(tokenB), ops, 864e18);
        vm.startPrank(ops);
        tokenB.approve(address(newCore), 864e18);
        newCore.fundRewards(Pool.A, 864e18);
        vm.stopPrank();

        vm.prank(address(facade));
        newCore.scheduleRewards(Pool.A, 10 days);

        vm.warp(block.timestamp + 15 days);

        vm.prank(address(facade));
        newCore.reanchorRewards(Pool.A);

        PoolInfo memory afterPoolInfo = newCore.getPool(Pool.A);
        assertEq(afterPoolInfo.lastUpdateTime, block.timestamp);
    }

    function testReanchorRewardsExpiredWindowMicroEmission() public {
        (EngineHarness harness, DualPoolStakingAdmin facade) = _newHarness();
        deal(address(tokenB), ops, 100);
        vm.startPrank(ops);
        tokenB.approve(address(harness), 100);
        harness.fundRewards(Pool.A, 100);
        vm.stopPrank();

        harness.seedPool(Pool.A, 0, 0, 10 days, 0, 100);

        vm.warp(block.timestamp + 10 days + 5 hours);

        vm.prank(address(facade));
        harness.reanchorRewards(Pool.A);

        PoolInfo memory afterPoolInfo = harness.getPool(Pool.A);
        assertEq(afterPoolInfo.lastUpdateTime, block.timestamp);
        assertEq(afterPoolInfo.rewardRate, 1);
    }

    function testReanchorRewardsExpiredWindowBoundaryAtMinDuration() public {
        (DualPoolStaking newCore, DualPoolStakingAdmin facade) = _deployWithFacade();
        deal(address(tokenB), ops, 1e18);
        vm.startPrank(ops);
        tokenB.approve(address(newCore), 1e18);
        newCore.fundRewards(Pool.A, 1e18);
        vm.stopPrank();

        vm.prank(address(facade));
        newCore.scheduleRewards(Pool.A, 10 days);

        vm.warp(block.timestamp + 15 days);

        vm.prank(address(facade));
        newCore.reanchorRewards(Pool.A);

        PoolInfo memory afterPoolInfo = newCore.getPool(Pool.A);

        assertEq(afterPoolInfo.periodFinish, block.timestamp + 1 days);
    }

    function testReanchorRewardsRevertsWhenIndexCapacityInsufficient() public {
        (EngineHarness harness, DualPoolStakingAdmin facade) = _newHarness();

        deal(address(tokenB), ops, 1e18);
        vm.startPrank(ops);
        tokenB.approve(address(harness), 1e18);
        harness.fundRewards(Pool.A, 1e18);
        vm.stopPrank();

        harness.seedPool(Pool.A, 0, 0, 10 days, 0, 1e18);
        harness.seedAcc(Pool.A, type(uint256).max - 1e50);

        vm.warp(block.timestamp + 15 days);

        vm.prank(address(facade));
        vm.expectRevert(DualPoolAdminModule.RewardIndexCapacity.selector);
        harness.reanchorRewards(Pool.A);
    }

    function testReanchorRewardsEmitsRewardReanchored() public {
        (DualPoolStaking newCore, DualPoolStakingAdmin facade) = _deployWithFacade();
        uint256 maxRate = newCore.maxRewardRateA();

        deal(address(tokenB), ops, 1e18);
        vm.startPrank(ops);
        tokenB.approve(address(newCore), 1e18);
        newCore.fundRewards(Pool.A, 1e18);
        vm.stopPrank();

        vm.prank(address(facade));
        newCore.scheduleRewards(Pool.A, 10 days);

        vm.warp(block.timestamp + 5 days);

        vm.expectEmit(true, false, false, false, address(newCore));
        emit DualPoolRewardEngine.RewardReanchored(
            Pool.A, true, 5 days, maxRate, block.timestamp, block.timestamp + 5 days
        );
        vm.prank(address(facade));
        newCore.reanchorRewards(Pool.A);
    }

    function _reanchorCapacityHarness(uint256 budget)
        internal
        returns (EngineHarness harness, DualPoolStakingAdmin facade)
    {
        (harness, facade) = _newHarness();

        deal(address(tokenB), ops, budget);
        vm.startPrank(ops);
        tokenB.approve(address(harness), budget);
        harness.fundRewards(Pool.A, budget);
        vm.stopPrank();

        uint256 headroom = 1000 * 1 days;
        harness.seedAcc(Pool.A, type(uint256).max - headroom * harness.REWARD_PRECISION());
    }

    function testReanchorRewardsIndexCapacityExactBoundarySucceeds() public {
        (EngineHarness harness, DualPoolStakingAdmin facade) = _reanchorCapacityHarness(1000 * 1 days);

        vm.prank(address(facade));
        harness.reanchorRewards(Pool.A);
        PoolInfo memory p = harness.getPool(Pool.A);
        assertEq(p.rewardRate, 1000);
    }

    function testReanchorRewardsIndexCapacityOneOverReverts() public {
        (EngineHarness harness, DualPoolStakingAdmin facade) = _reanchorCapacityHarness(1001 * 1 days);

        vm.prank(address(facade));
        vm.expectRevert(DualPoolAdminModule.RewardIndexCapacity.selector);
        harness.reanchorRewards(Pool.A);
    }
}
