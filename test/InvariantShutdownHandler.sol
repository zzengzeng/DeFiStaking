// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {BaseTest} from "./BaseTest.sol";
import {DualPoolStaking} from "../src/core/DualPoolStaking.sol";
import {Pool, PoolInfo} from "../src/StakeTypes.sol";

contract ShutdownHandler is Test {
    DualPoolStaking public immutable core;
    IERC20 public immutable tokenB;
    address public immutable ops;
    address public immutable admin;
    address[] public actors;

    constructor(DualPoolStaking _core, IERC20 _tokenB, address _ops, address _admin, address[] memory _actors) {
        core = _core;
        tokenB = _tokenB;
        ops = _ops;
        admin = _admin;
        actors = _actors;
    }

    function _pick(uint256 seed) internal view returns (address) {
        return actors[seed % actors.length];
    }

    function stakeB(uint256 seed, uint256 amt) external {
        if (core.paused() || core.emergencyMode() || core.shutdownMode()) return;
        address addr = _pick(seed);
        uint256 bal = tokenB.balanceOf(addr);
        if (bal == 0) return;
        amt = bound(amt, 1, bal);

        vm.startPrank(addr);
        tokenB.approve(address(core), amt);
        core.stakeB(amt);
        vm.stopPrank();
    }

    function withdrawB(uint256 seed, uint256 amt) external {
        if (core.emergencyMode() && !core.shutdownMode()) return;
        if (!core.shutdownMode() && core.paused()) return;

        address addr = _pick(seed);
        (uint256 staked,,) = core.userInfoB(addr);
        if (staked == 0) return;
        amt = bound(amt, 1, staked);

        if (block.timestamp < core.unlockTimeB(addr)) {
            uint256 minE = core.minEarlyExitAmountB();
            if (amt < minE) amt = minE;
            if (amt > staked) return;
        }

        vm.prank(addr);
        core.withdrawB(amt);
    }

    function warp(uint256 dt) external {
        vm.warp(block.timestamp + bound(dt, 0, 3 days));
    }

    function shutdownNow() external {
        if (core.shutdownMode()) return;
        vm.prank(ops);
        core.enableEmergencyMode();
        vm.prank(admin);
        core.activateShutdown();
    }

    function finalizeNow() external {
        if (!core.shutdownMode() || core.shutdownFinalized()) return;
        uint256 due = core.shutdownAt() + core.SHUTDOWN_DEADLOCK_BYPASS() + 1;
        if (block.timestamp < due) vm.warp(due);

        vm.prank(admin);
        core.forceShutdownFinalize();
    }
}
