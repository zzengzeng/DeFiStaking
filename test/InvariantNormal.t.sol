// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {BaseTest} from "./BaseTest.sol";
import {Pool, PoolInfo} from "../src/StakeTypes.sol";
import {InvariantHandler} from "./InvariantHandler.sol";

contract InvariantNormalTest is BaseTest {
    InvariantHandler internal handler;

    function setUp() public override {
        super.setUp();

        deal(address(tokenA), ops, 1_000_000e18);
        deal(address(tokenB), ops, 1_000_000e18);
        vm.startPrank(ops);
        tokenA.approve(address(core), 1_000_000e18);
        tokenB.approve(address(core), 1_000_000e18);
        core.fundRewards(Pool.B, 1_000_000e18);
        vm.stopPrank();

        vm.prank(alice);
        core.scheduleRewards(Pool.B, 365 days);

        address[] memory actors = new address[](4);

        for (uint256 i; i < actors.length; ++i) {
            address addr = makeAddr(vm.toString(i));
            actors[i] = addr;
            deal(address(tokenB), addr, 100_000e18);
        }

        handler = new InvariantHandler(core, IERC20(address(tokenA)), IERC20(address(tokenB)), actors);
        targetContract(address(handler));
    }

    function invariant_tokenBSolvent() public view {
        PoolInfo memory poolInfoA = core.getPool(Pool.A);
        PoolInfo memory poolInfoB = core.getPool(Pool.B);

        uint256 actual = tokenB.balanceOf(address(core)) + poolInfoA.badDebt + poolInfoB.badDebt;
        uint256 required = poolInfoB.totalStaked + poolInfoA.totalPending + poolInfoB.totalPending
            + poolInfoA.availableRewards + poolInfoB.availableRewards + core.unclaimedFeesB();

        assertGe(actual, required, "tokenB insolvent");
    }

    function invariant_ledgerConsistent() public view {
        PoolInfo memory poolInfoA = core.getPool(Pool.A);
        PoolInfo memory poolInfoB = core.getPool(Pool.B);

        assertLe(poolInfoA.bookedUserRewards, poolInfoA.totalPending);
        assertLe(poolInfoB.bookedUserRewards, poolInfoB.totalPending);
        assertLe(poolInfoA.badDebt, poolInfoA.totalPending);
        assertLe(poolInfoB.badDebt, poolInfoB.totalPending);
    }

    function invariant_userLedgerMatchesPool() public view {
        uint256 sumStakedA;
        uint256 sumStakedB;
        uint256 sumRewardsA;
        uint256 sumRewardsB;
        uint256 n = handler.actorsLength();

        for (uint256 i; i < n; ++i) {
            (uint256 stakedA, uint256 rewardsA,) = core.userInfoA(handler.actors(i));
            (uint256 stakedB, uint256 rewardsB,) = core.userInfoB(handler.actors(i));
            sumStakedA += stakedA;
            sumRewardsA += rewardsA;
            sumStakedB += stakedB;
            sumRewardsB += rewardsB;
        }

        PoolInfo memory poolInfoA = core.getPool(Pool.A);
        PoolInfo memory poolInfoB = core.getPool(Pool.B);
        assertEq(sumStakedA, poolInfoA.totalStaked);
        assertEq(sumRewardsA, poolInfoA.bookedUserRewards);
        assertEq(sumStakedB, poolInfoB.totalStaked);
        assertEq(sumRewardsB, poolInfoB.bookedUserRewards);
    }

    function invariant_tokenAPrincipalCovered() public view {
        PoolInfo memory poolInfoA = core.getPool(Pool.A);
        assertGe(tokenA.balanceOf(address(core)), poolInfoA.totalStaked, "tokenA principal not covered");
    }
}
