// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {DualPoolStaking} from "../src/core/DualPoolStaking.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {Pool, PoolInfo} from "../src/StakeTypes.sol";

contract InvariantHandler is Test {
    DualPoolStaking public immutable core;
    IERC20 public immutable tokenA;
    IERC20 public immutable tokenB;
    address[] public actors;

    constructor(DualPoolStaking _core, IERC20 _tokenA, IERC20 _tokenB, address[] memory _actors) {
        core = _core;
        tokenA = _tokenA;
        tokenB = _tokenB;
        actors = _actors;
    }

    function _pick(uint256 seed) internal view returns (address) {
        return actors[seed % actors.length];
    }

    function stakeA(uint256 seed, uint256 amt) external {
        if (core.paused() || core.emergencyMode() || core.shutdownMode()) return;

        address addr = _pick(seed);
        uint256 bal = tokenA.balanceOf(addr);
        if (bal == 0) return;
        amt = bound(amt, 1, bal);

        vm.startPrank(addr);
        tokenA.approve(address(core), amt);
        core.stakeA(amt);
        vm.stopPrank();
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

    function withdrawA(uint256 seed, uint256 amt) external {
        if (core.paused() || core.emergencyMode() || core.shutdownMode()) return;

        address addr = _pick(seed);
        (uint256 staked,,) = core.userInfoA(addr);
        if (staked == 0) return;
        amt = bound(amt, 1, staked);

        vm.prank(addr);
        core.withdrawA(amt);
    }

    function withdrawB(uint256 seed, uint256 amt) external {
        if (core.paused() || core.emergencyMode() || core.shutdownMode()) return;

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

    function actorsLength() external view returns (uint256) {
        return actors.length;
    }

    function claimB(uint256 seed) external {
        if (core.paused() || core.emergencyMode() || core.shutdownMode()) return;

        address addr = _pick(seed);

        uint256 last = core.lastClaimTime(addr);
        if (last != 0 && block.timestamp < last + core.CLAIM_COOLDOWN()) return;

        (uint256 stakedB, uint256 rewardsB, uint256 rewardPaidB) = core.userInfoB(addr);

        PoolInfo memory poolInfoA = core.getPool(Pool.A);
        PoolInfo memory poolInfoB = core.getPool(Pool.B);

        if (poolInfoA.badDebt != 0 || poolInfoB.badDebt != 0) return;

        uint256 accrued = Math.mulDiv(stakedB, poolInfoB.accRewardPerToken - rewardPaidB, core.REWARD_PRECISION());
        if (rewardsB == 0 && accrued == 0) return;

        vm.prank(addr);
        core.claimB();
    }

    function compoundB(uint256 seed) external {
        if (core.paused() || core.emergencyMode() || core.shutdownMode()) return;
        address addr = _pick(seed);

        uint256 last = core.lastClaimTime(addr);
        if (last != 0 && block.timestamp < last + core.CLAIM_COOLDOWN()) return;

        (uint256 stakedA, uint256 rewardsA, uint256 rewardPaidA) = core.userInfoA(addr);
        (uint256 stakedB, uint256 rewardsB, uint256 rewardPaidB) = core.userInfoB(addr);

        PoolInfo memory poolInfoA = core.getPool(Pool.A);
        PoolInfo memory poolInfoB = core.getPool(Pool.B);

        if (poolInfoA.badDebt != 0 || poolInfoB.badDebt != 0) return;

        uint256 accruedA = Math.mulDiv(stakedA, poolInfoA.accRewardPerToken - rewardPaidA, core.REWARD_PRECISION());
        uint256 accruedB = Math.mulDiv(stakedB, poolInfoB.accRewardPerToken - rewardPaidB, core.REWARD_PRECISION());

        if (rewardsA + accruedA + rewardsB + accruedB == 0) return;

        vm.prank(addr);
        core.compoundB();
    }
}
