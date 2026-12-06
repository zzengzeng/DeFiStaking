// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {BaseTest} from "./BaseTest.sol";
import {DualPoolStaking} from "../src/core/DualPoolStaking.sol";
import {Pool, PoolInfo} from "../src/StakeTypes.sol";
import {ShutdownHandler} from "./InvariantShutdownHandler.sol";

contract InvariantShutdownTest is BaseTest {
    ShutdownHandler internal handler;

    function setUp() public override {
        super.setUp();

        deal(address(tokenB), ops, 1_000_000e18);
        vm.startPrank(ops);
        tokenB.approve(address(core), 1_000_000e18);
        core.fundRewards(Pool.B, 1_000_000e18);
        vm.stopPrank();

        vm.prank(alice);
        core.scheduleRewards(Pool.B, 365 days);

        vm.prank(alice);
        core.setFeeRecipient(treasury);

        address[] memory actors = new address[](4);
        for (uint256 i; i < actors.length; ++i) {
            address addr = makeAddr(vm.toString(i));
            actors[i] = addr;
            deal(address(tokenB), addr, 100_000e18);
        }

        handler = new ShutdownHandler(core, IERC20(address(tokenB)), ops, alice, actors);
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

    function invariant_finalizedImpliesClean() public view {
        if (!core.shutdownFinalized()) return;
        PoolInfo memory poolInfoA = core.getPool(Pool.A);
        PoolInfo memory poolInfoB = core.getPool(Pool.B);
        assertEq(poolInfoA.totalStaked, 0, "A stake not cleared");
        assertEq(poolInfoB.totalStaked, 0, "B stake not cleared");
        assertEq(poolInfoA.availableRewards, 0, "A avail not swept");
        assertEq(poolInfoB.availableRewards, 0, "B avail not swept");
        assertEq(core.unclaimedFeesB(), 0, "fees not swept");
    }
}
