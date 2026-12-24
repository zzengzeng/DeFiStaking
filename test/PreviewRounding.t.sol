// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {BaseTest} from "./BaseTest.sol";
import {Pool, PoolInfo} from "../src/StakeTypes.sol";

/// 第 9 条：前端 previewRewards 必须与合约 _accrueSlice 的分段取整一致。
/// 以 claimB 的实际到账为基准，对照两种前端算法：
///   - 旧算法：整段一次算完再取整（会多算）
///   - 新算法：按 MAX_DELTA_TIME 分段，每段向下取整（frontend/src/lib/protocol.ts）
contract PreviewRoundingTest is BaseTest {
    /// 复刻旧版前端：整段一次算完。
    function _previewOneShot(PoolInfo memory p, uint256 staked, uint256 paid, uint256 rewards, uint256 t)
        internal
        view
        returns (uint256)
    {
        uint256 acc = p.accRewardPerToken;
        uint256 target = t < p.periodFinish ? t : p.periodFinish;
        if (target > p.lastUpdateTime && p.totalStaked > 0) {
            acc += p.rewardRate * (target - p.lastUpdateTime) * core.REWARD_PRECISION() / p.totalStaked;
        }
        return rewards + staked * (acc - paid) / core.REWARD_PRECISION();
    }

    /// 复刻新版前端：每段最多 MAX_DELTA_TIME，每段单独向下取整。
    function _previewSegmented(PoolInfo memory p, uint256 staked, uint256 paid, uint256 rewards, uint256 t)
        internal
        view
        returns (uint256)
    {
        uint256 acc = p.accRewardPerToken;
        uint256 target = t < p.periodFinish ? t : p.periodFinish;
        if (p.totalStaked > 0) {
            uint256 last = p.lastUpdateTime;
            while (last < target) {
                uint256 dt = target - last > core.MAX_DELTA_TIME() ? core.MAX_DELTA_TIME() : target - last;
                acc += p.rewardRate * dt * core.REWARD_PRECISION() / p.totalStaked;
                last += dt;
            }
        }
        return rewards + staked * (acc - paid) / core.REWARD_PRECISION();
    }

    function testClaimBMatchesSegmentedPreviewOver35Days() public {
        // rate = 1 wei/s：35 天预算 3,024,000 wei
        _fundAndSchedule(Pool.B, 35 days, 35 days);
        deal(address(tokenB), bob, 7e18);
        vm.startPrank(bob);
        tokenB.approve(address(core), 7e18);
        core.stakeB(7e18);
        vm.stopPrank();
        assertEq(core.getPool(Pool.B).rewardRate, 1, "rate");

        // 35 天无人结算 → 合约领取时拆成 30d + 5d 两段
        vm.warp(block.timestamp + 35 days);

        // 领取前按链上状态做两种预览（前端拿到的就是这些数据）
        PoolInfo memory p = core.getPool(Pool.B);
        (uint256 staked, uint256 rewards, uint256 paid) = core.userInfoB(bob);
        uint256 oneShot = _previewOneShot(p, staked, paid, rewards, block.timestamp);
        uint256 segmented = _previewSegmented(p, staked, paid, rewards, block.timestamp);

        // 以实际到账为准
        uint256 before = tokenB.balanceOf(bob);
        vm.prank(bob);
        core.claimB();
        uint256 received = tokenB.balanceOf(bob) - before;

        assertEq(received, 3_023_999, "actual: per-segment floor");
        assertEq(oneShot, 3_024_000, "old preview over-estimates by 1 wei");
        assertEq(segmented, received, "new preview == actual");
    }
}
