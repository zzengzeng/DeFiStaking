// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;
import {stdStorage, StdStorage} from "forge-std/StdStorage.sol";
import {Pool, PoolInfo} from "../src/StakeTypes.sol";
import {DualPoolStaking} from "../src/core/DualPoolStaking.sol";
import {BaseTest} from "./BaseTest.sol";
import {DualPoolRewardEngine} from "../src/core/DualPoolRewardEngine.sol";
import {MockFOTERC20} from "./mocks/MockFOTERC20.sol";
import {EngineHarness} from "./EngineHarness.sol";

contract WithdrawTest is BaseTest {
    using stdStorage for StdStorage;

    function _stakeA(address user, uint256 amount) internal {
        deal(address(tokenA), user, amount);
        vm.prank(user);
        tokenA.approve(address(core), amount);
        vm.prank(user);
        core.stakeA(amount);
    }

    function _stakeB(address user, uint256 amount) internal {
        deal(address(tokenB), user, amount);
        vm.prank(user);
        tokenB.approve(address(core), amount);
        vm.prank(user);
        core.stakeB(amount);
    }

    function testWithdrawAFull() public {
        uint256 amount = 100e18;
        _stakeA(alice, amount);

        vm.prank(alice);
        core.withdrawA(amount);
        (uint256 staked,,) = core.userInfoA(alice);
        PoolInfo memory p = core.getPool(Pool.A);
        assertEq(staked, 0);
        assertEq(p.totalStaked, 0);
    }

    function testWithdrawAPartial() public {
        uint256 amount = 100e18;
        _stakeA(alice, amount);

        vm.prank(alice);
        core.withdrawA(40e18);
        (uint256 staked,,) = core.userInfoA(alice);
        PoolInfo memory p = core.getPool(Pool.A);
        assertEq(staked, 60e18);
        assertEq(tokenA.balanceOf(address(core)), 60e18);
        assertEq(p.totalStaked, 60e18);
    }

    function testWithdrawATwicePartial() public {
        uint256 amount = 100e18;
        _stakeA(alice, amount);

        vm.startPrank(alice);
        core.withdrawA(30e18);
        core.withdrawA(20e18);
        (uint256 staked,,) = core.userInfoA(alice);
        PoolInfo memory p = core.getPool(Pool.A);
        assertEq(staked, 50e18);
        assertEq(tokenA.balanceOf(address(core)), 50e18);
        assertEq(p.totalStaked, 50e18);
        vm.stopPrank();
    }

    function testWithdrawAFullAfterTwoStakes() public {
        _stakeA(alice, 100e18);
        _stakeA(alice, 50e18);

        vm.prank(alice);
        core.withdrawA(150e18);

        (uint256 staked,,) = core.userInfoA(alice);
        PoolInfo memory p = core.getPool(Pool.A);
        assertEq(staked, 0);
        assertEq(p.totalStaked, 0);
    }

    function testWithdrawARevertsOnZero() public {
        _stakeA(alice, 100e18);

        vm.prank(alice);
        vm.expectRevert(DualPoolRewardEngine.InvalidAmount.selector);
        core.withdrawA(0);
    }

    function testWithdrawARevertsAboveStaked() public {
        _stakeA(alice, 100e18);

        vm.prank(alice);
        vm.expectRevert(DualPoolRewardEngine.InvalidAmount.selector);
        core.withdrawA(101e18);
    }

    function testWithdrawARevertsWithoutStake() public {
        vm.prank(alice);
        vm.expectRevert(DualPoolRewardEngine.InvalidAmount.selector);
        core.withdrawA(10e18);
    }

    function testWithdrawARevertsWhenPaused() public {
        _stakeA(bob, 100e18);
        vm.prank(ops);
        core.pause();

        vm.prank(bob);
        vm.expectRevert(DualPoolRewardEngine.PausedStatus.selector);
        core.withdrawA(10e18);
        vm.stopPrank();
    }

    function testWithdrawARevertsInEmergency() public {
        _stakeA(bob, 100e18);

        vm.prank(ops);
        core.enableEmergencyMode();

        vm.prank(bob);
        vm.expectRevert(DualPoolRewardEngine.EmergencyStatus.selector);
        core.withdrawA(20e18);
    }

    function testWithdrawAWorksInShutdownWhilePaused() public {
        uint256 amount = 100e18;

        _stakeA(bob, amount);

        _forceShutdown();

        assertTrue(core.paused(), "should be paused");
        assertTrue(core.emergencyMode(), "should be ememrgency");
        assertTrue(core.shutdownMode(), "should be shudown");

        vm.prank(bob);
        core.withdrawA(amount);
        (uint256 staked,,) = core.userInfoA(bob);
        PoolInfo memory p = core.getPool(Pool.A);
        assertEq(staked, 0);
        assertEq(p.totalStaked, 0);
        assertEq(tokenA.balanceOf(bob), amount);
    }

    function testWithdrawAPreservesRewards() public {
        uint256 amount = 1000e18;
        deal(address(tokenB), ops, amount);
        deal(address(tokenA), bob, 100e18);

        vm.prank(ops);
        tokenB.approve(address(core), amount);

        vm.prank(alice);
        core.setRewardDuration(Pool.A, 30 days);

        vm.prank(ops);
        core.fundRewards(Pool.A, amount);

        vm.prank(alice);
        core.scheduleRewards(Pool.A, 0);

        _stakeA(bob, 100e18);

        vm.warp(block.timestamp + 1000);

        vm.prank(bob);
        core.withdrawA(10e18);
        (, uint256 rewards,) = core.userInfoA(bob);
        assertGt(rewards, 0);

        vm.prank(bob);
        core.withdrawA(90e18);
        (uint256 staked, uint256 rewardsAfter,) = core.userInfoA(bob);
        assertEq(staked, 0);
        assertEq(rewardsAfter, rewards);
    }

    function testWithdrawASettlesRewardsFirst() public {
        uint256 amount = 1000e18;
        deal(address(tokenB), ops, amount);
        vm.prank(ops);
        tokenB.approve(address(core), amount);

        vm.prank(ops);
        core.fundRewards(Pool.A, amount);

        vm.prank(alice);
        core.scheduleRewards(Pool.A, 30 days);

        vm.prank(bob);
        _stakeA(bob, 100e18);

        vm.warp(block.timestamp + 1000);

        vm.prank(bob);
        core.withdrawA(100e18);

        (uint256 staked, uint256 rewards,) = core.userInfoA(bob);
        uint256 expectedReward = (amount / 30 days) * 1000;
        assertApproxEqAbs(rewards, expectedReward, 1);
        assertEq(staked, 0);
    }

    function testWithdrawAUpdatesSnapshot() public {
        uint256 amount = 1000e18;
        deal(address(tokenB), ops, amount);
        vm.prank(ops);
        tokenB.approve(address(core), amount);

        vm.prank(ops);
        core.fundRewards(Pool.A, amount);

        vm.prank(alice);
        core.scheduleRewards(Pool.A, 30 days);

        vm.prank(bob);
        _stakeA(bob, 100e18);

        vm.warp(block.timestamp + 1000);

        vm.prank(bob);
        core.withdrawA(100e18);

        (,, uint256 rewardPaid) = core.userInfoA(bob);
        PoolInfo memory p = core.getPool(Pool.A);
        assertEq(p.accRewardPerToken, rewardPaid);
        assertGt(rewardPaid, 0);
    }

    function testWithdrawADoesNotAffectB() public {
        uint256 amount = 1000e18;
        deal(address(tokenB), ops, amount);
        vm.prank(ops);
        tokenB.approve(address(core), amount);

        vm.prank(ops);
        core.fundRewards(Pool.A, amount);

        vm.prank(alice);
        core.scheduleRewards(Pool.A, 30 days);

        _stakeA(bob, 100e18);

        vm.warp(block.timestamp + 1000);

        vm.prank(bob);
        core.withdrawA(100e18);

        (, uint256 rewards,) = core.userInfoB(bob);
        assertEq(rewards, 0);
    }

    function testWithdrawADoesNotBlockOnBDeficit() public {
        (EngineHarness h) = _deployHarness();
        uint256 amount = 1000e18;
        deal(address(tokenB), ops, amount);

        vm.prank(ops);
        tokenB.approve(address(h), amount);

        vm.prank(ops);
        h.fundRewards(Pool.A, amount);

        vm.prank(alice);
        h.scheduleRewards(Pool.A, 30 days);

        h.seedDebt(Pool.B, 1);
        h.seedPending(Pool.B, 1);

        deal(address(tokenA), bob, 100e18);
        vm.prank(bob);
        tokenA.approve(address(h), 100e18);
        vm.prank(bob);
        h.stakeA(100e18);

        vm.warp(block.timestamp + 1000);

        vm.prank(bob);
        h.withdrawA(100e18);

        (, uint256 rewards,) = h.userInfoA(bob);
        assertGt(rewards, 0);
    }

    function testWithdrawARevertsOnPrincipalDeficit() public {
        uint256 amount = 100e18;
        _stakeA(bob, amount);

        deal(address(tokenA), address(core), 50e18);
        vm.prank(bob);
        vm.expectRevert(abi.encodeWithSelector(DualPoolRewardEngine.PrincipalDeficit.selector, Pool.A, 50e18, 100e18));
        core.withdrawA(50e18);
    }

    function testWithdrawAExactlyCovered() public {
        uint256 amount = 100e18;
        _stakeA(bob, amount);
        vm.prank(bob);
        core.withdrawA(50e18);
        PoolInfo memory p = core.getPool(Pool.A);
        assertEq(p.totalStaked, tokenA.balanceOf(address(core)));
    }

    function testWithdrawAEmitsWithdrawn() public {
        uint256 amount = 1000e18;
        deal(address(tokenB), ops, amount);
        vm.prank(ops);
        tokenB.approve(address(core), amount);

        vm.prank(ops);
        core.fundRewards(Pool.A, amount);

        vm.prank(alice);
        core.scheduleRewards(Pool.A, 30 days);

        _stakeA(bob, 100e18);

        vm.prank(bob);

        vm.expectEmit(true, true, false, true);
        emit DualPoolRewardEngine.Withdrawn(bob, Pool.A, 50e18, 0, false);
        core.withdrawA(50e18);
    }

    function testWithdrawADoesNotEmitOnRevert() public {
        _stakeA(bob, 100e18);
        vm.prank(bob);
        vm.expectRevert(DualPoolRewardEngine.InvalidAmount.selector);
        core.withdrawA(0);
    }

    function testWithdrawAWithFOTWithinCap() public {
        uint256 feeBP = 500;
        (DualPoolStaking fotCore, MockFOTERC20 fotToken) = _deployFOTACore(feeBP);
        vm.prank(deployer);

        deal(address(fotToken), bob, 100e18);

        vm.prank(bob);
        fotToken.approve(address(fotCore), 100e18);
        vm.prank(bob);
        fotCore.stakeA(100e18);
        (uint256 staked,,) = fotCore.userInfoA(bob);
        assertEq(staked, 95e18);

        vm.prank(bob);
        fotCore.withdrawA(95e18);
        (uint256 stakedAfter,,) = fotCore.userInfoA(bob);
        assertEq(stakedAfter, 0);
        assertEq(fotToken.balanceOf(bob), 90.25e18);
        assertEq(fotToken.balanceOf(address(core)), 0);
    }

    function testWithdrawBMatureFirstTier() public {
        uint256 stakeAmount = 100e18;
        _fundAndSchedule(Pool.B, 86400e18, 100 days);
        _stakeB(bob, stakeAmount);

        vm.warp(block.timestamp + 30 days);

        vm.prank(bob);
        core.withdrawB(stakeAmount);
        assertEq(core.unclaimedFeesB(), 1e18);
    }

    function testWithdrawBMatureMidTier() public {
        uint256 stakeAmount = 100e18;
        _fundAndSchedule(Pool.B, 86400e18, 100 days);
        _stakeB(bob, stakeAmount);

        uint256 coreBalanceBefore = tokenB.balanceOf(address(core));
        vm.warp(block.timestamp + 100 days);
        vm.prank(bob);
        core.withdrawB(stakeAmount);
        assertEq(core.unclaimedFeesB(), 5e17);
        assertEq(tokenB.balanceOf(bob), stakeAmount - 5e17);
        assertEq(tokenB.balanceOf(address(core)), coreBalanceBefore - stakeAmount + 5e17);
    }

    function testWithdrawBMatureNoFee() public {
        uint256 stakeAmount = 100e18;
        _fundAndSchedule(Pool.B, 86400e18, 100 days);
        _stakeB(bob, stakeAmount);

        vm.warp(block.timestamp + 200 days);
        vm.prank(bob);
        core.withdrawB(stakeAmount);
        assertEq(core.unclaimedFeesB(), 0);
    }

    function testWithdrawBMatureKeepsRewards() public {
        uint256 stakeAmount = 100e18;
        _fundAndSchedule(Pool.B, 86400e18, 100 days);
        _stakeB(bob, stakeAmount);

        vm.warp(block.timestamp + 100 days);
        vm.prank(bob);
        core.withdrawB(50e18);

        uint256 before = tokenB.balanceOf(bob);
        vm.prank(bob);
        core.claimB();
        assertGt(tokenB.balanceOf(bob), before);
    }

    function testWithdrawBMaturePartialKeepsLockAndWadp() public {
        uint256 stakeAmount = 100e18;
        _fundAndSchedule(Pool.B, 86400e18, 100 days);
        _stakeB(bob, stakeAmount);

        vm.warp(block.timestamp + 8 days);

        vm.prank(bob);
        core.withdrawB(50e18);

        assertGt(core.unlockTimeB(bob), 0);
        assertGt(core.stakeTimestampB(bob), 0);
        assertEq(core.unclaimedFeesB(), 0.5e18);
    }

    function testWithdrawBMatureFullClearsLockAndWadp() public {
        uint256 stakeAmount = 100e18;
        _fundAndSchedule(Pool.B, 86400e18, 100 days);
        _stakeB(bob, stakeAmount);

        vm.warp(block.timestamp + 8 days);

        vm.prank(bob);
        core.withdrawB(stakeAmount);
        assertEq(core.unlockTimeB(bob), 0);
        assertEq(core.stakeTimestampB(bob), 0);
    }

    function testWithdrawBRevertsOnZero() public {
        uint256 stakeAmount = 100e18;
        _fundAndSchedule(Pool.B, 86400e18, 100 days);
        _stakeB(bob, stakeAmount);

        vm.warp(block.timestamp + 1000);

        vm.prank(bob);
        vm.expectRevert(DualPoolRewardEngine.InvalidAmount.selector);
        core.withdrawB(0);
    }

    function testWithdrawBRevertsAboveStaked() public {
        uint256 stakeAmount = 100e18;
        _fundAndSchedule(Pool.B, 86400e18, 100 days);
        _stakeB(bob, stakeAmount);

        vm.warp(block.timestamp + 1000);

        vm.prank(bob);
        vm.expectRevert(DualPoolRewardEngine.InvalidAmount.selector);
        core.withdrawB(101e18);
    }

    function testWithdrawBRevertsWithoutStake() public {
        vm.prank(bob);
        vm.expectRevert(DualPoolRewardEngine.InvalidAmount.selector);
        core.withdrawB(101e18);
    }

    function testWithdrawBRevertsWhenPaused() public {
        uint256 stakeAmount = 100e18;
        _fundAndSchedule(Pool.B, 86400e18, 100 days);
        _stakeB(bob, stakeAmount);

        vm.prank(ops);
        core.pause();

        vm.prank(bob);
        vm.expectRevert(DualPoolRewardEngine.PausedStatus.selector);
        core.withdrawB(10e18);
    }

    function testWithdrawBRevertsInEmergency() public {
        uint256 stakeAmount = 100e18;
        _fundAndSchedule(Pool.B, 86400e18, 100 days);
        _stakeB(bob, stakeAmount);

        vm.prank(ops);
        core.enableEmergencyMode();

        vm.prank(bob);
        vm.expectRevert(DualPoolRewardEngine.EmergencyStatus.selector);
        core.withdrawB(10e18);
    }

    function testWithdrawBWorksInShutdown() public {
        uint256 stakeAmount = 100e18;
        _fundAndSchedule(Pool.B, 86400e18, 100 days);
        _stakeB(bob, stakeAmount);

        vm.warp(block.timestamp + 100 days);

        _forceShutdown();

        vm.prank(bob);
        core.withdrawB(stakeAmount);
        assertEq(core.unclaimedFeesB(), 0);
    }

    function testShutdownWithdrawBSucceedsWithRewardDeficit() public {
        uint256 stakeAmount = 100e18;
        uint256 deficit = 5e18;
        _fundAndSchedule(Pool.B, 86400e18, 100 days);
        _stakeB(bob, stakeAmount);

        vm.warp(block.timestamp + 100 days);
        _forceShutdown();

        core.crankCatchUpPool(Pool.A);
        core.crankCatchUpPool(Pool.B);

        PoolInfo memory a = core.getPool(Pool.A);
        PoolInfo memory b = core.getPool(Pool.B);
        uint256 required = b.totalStaked + a.totalPending + b.totalPending + a.availableRewards + b.availableRewards
            + core.unclaimedFeesB();

        deal(address(tokenB), address(core), required - deficit);
        uint256 balanceBefore = tokenB.balanceOf(address(core));
        assertGe(balanceBefore, b.totalStaked, "principal still covered");
        assertEq(b.badDebt, 0, "no booked bad debt");

        vm.prank(bob);
        core.withdrawB(stakeAmount);

        assertEq(tokenB.balanceOf(bob), stakeAmount, "principal fully returned");
        assertEq(tokenB.balanceOf(address(core)), balanceBefore - stakeAmount);

        (uint256 stakedAfter, uint256 rewardsAfter,) = core.userInfoB(bob);
        PoolInfo memory bAfter = core.getPool(Pool.B);
        assertEq(stakedAfter, 0);
        assertGt(rewardsAfter, 0, "rewards retained");
        assertEq(bAfter.totalPending, b.totalPending, "pending unchanged");
        assertEq(bAfter.totalStaked, 0);

        uint256 requiredAfter =
            a.totalPending + bAfter.totalPending + a.availableRewards + bAfter.availableRewards + core.unclaimedFeesB();
        assertEq(requiredAfter - tokenB.balanceOf(address(core)), deficit, "deficit unchanged");
    }

    /// T4/T5 验收 3：停机后存在奖励账目缺口，用户仍能全额退本；全员退出后，宽限期（365 天）一满即可 finalize，
    /// 不必等到死锁旁路的 1095 天。缺口由残值侧核销（ResidualWrittenDown），用户已记账的奖励完整保留、finalize 后仍可领取。
    function testShutdownFinalizeAfterAllExitAtGraceNotDeadlock() public {
        uint256 stakeAmount = 100e18;
        uint256 deficit = 5e18;
        vm.prank(alice);
        core.setFeeRecipient(treasury);

        _fundAndSchedule(Pool.B, 86400e18, 100 days);
        _stakeB(bob, stakeAmount);

        vm.warp(block.timestamp + 50 days); // 排期只走了一半，剩余预算作为可清扫残值
        _forceShutdown();
        uint256 shutdownAt = core.shutdownAt();

        core.crankCatchUpPool(Pool.A);
        core.crankCatchUpPool(Pool.B);

        // 制造实物缺口：余额少 5e18，但本金仍被覆盖
        deal(address(tokenB), address(core), tokenB.balanceOf(address(core)) - deficit);
        assertGe(tokenB.balanceOf(address(core)), core.getPool(Pool.B).totalStaked, "principal still covered");

        // 1) 停机下本金优先：缺口不阻断退本
        vm.prank(bob);
        core.withdrawB(stakeAmount);
        assertEq(tokenB.balanceOf(bob), stakeAmount, "principal fully returned");
        assertEq(core.getPool(Pool.A).totalStaked + core.getPool(Pool.B).totalStaked, 0, "everyone exited");
        (, uint256 bobRewards,) = core.userInfoB(bob);
        assertGt(bobRewards, 0, "rewards retained after exit");

        // 2) 宽限期差 1 秒：仍拒绝（时间条件，不是 StillStaked）
        vm.warp(shutdownAt + core.SHUTDOWN_GRACE_PERIOD() - 1);
        vm.prank(alice);
        vm.expectRevert(DualPoolRewardEngine.GracePeriodNotMet.selector);
        core.forceShutdownFinalize();

        // 3) 宽限期恰好满：finalize 成功，远早于 1095 天
        vm.warp(shutdownAt + core.SHUTDOWN_GRACE_PERIOD());
        assertLt(block.timestamp, shutdownAt + core.SHUTDOWN_DEADLOCK_BYPASS());
        vm.prank(alice);
        core.forceShutdownFinalize();

        assertTrue(core.shutdownFinalized(), "protocol finalized");
        assertEq(core.writtenOffB(), deficit, "deficit written down on residual side only");

        // 4) finalize 后用户的奖励债权仍足额可领
        vm.prank(bob);
        core.claimB();
        assertEq(tokenB.balanceOf(bob), stakeAmount + bobRewards, "booked rewards still claimable");
    }

    function testNormalWithdrawBRevertsWithRewardDeficit() public {
        uint256 stakeAmount = 100e18;
        _fundAndSchedule(Pool.B, 86400e18, 100 days);
        _stakeB(bob, stakeAmount);

        vm.warp(block.timestamp + 100 days);

        core.crankCatchUpPool(Pool.A);
        core.crankCatchUpPool(Pool.B);

        PoolInfo memory a = core.getPool(Pool.A);
        PoolInfo memory b = core.getPool(Pool.B);
        uint256 required = b.totalStaked + a.totalPending + b.totalPending + a.availableRewards + b.availableRewards
            + core.unclaimedFeesB();

        deal(address(tokenB), address(core), required - 5e18);

        vm.prank(bob);
        vm.expectPartialRevert(DualPoolRewardEngine.InvariantViolation.selector);
        core.withdrawB(stakeAmount);
    }

    function testEmergencyWithdrawBSucceedsWithRewardDeficit() public {
        uint256 stakeAmount = 100e18;
        uint256 deficit = 5e18;
        _fundAndSchedule(Pool.B, 86400e18, 100 days);
        _stakeB(bob, stakeAmount);

        vm.warp(block.timestamp + 100 days);

        vm.prank(ops);
        core.enableEmergencyMode();

        core.crankCatchUpPool(Pool.A);
        core.crankCatchUpPool(Pool.B);

        PoolInfo memory a = core.getPool(Pool.A);
        PoolInfo memory b = core.getPool(Pool.B);
        uint256 required = b.totalStaked + a.totalPending + b.totalPending + a.availableRewards + b.availableRewards
            + core.unclaimedFeesB();

        deal(address(tokenB), address(core), required - deficit);
        uint256 balanceBefore = tokenB.balanceOf(address(core));
        assertGe(balanceBefore, b.totalStaked, "principal still covered");
        assertEq(b.badDebt, 0, "no booked bad debt");

        vm.prank(bob);
        core.emergencyWithdrawB();

        assertEq(tokenB.balanceOf(bob), stakeAmount, "principal fully returned");
        assertEq(tokenB.balanceOf(address(core)), balanceBefore - stakeAmount);

        (uint256 stakedAfter, uint256 rewardsAfter,) = core.userInfoB(bob);
        PoolInfo memory bAfter = core.getPool(Pool.B);
        assertEq(stakedAfter, 0);
        assertGt(rewardsAfter, 0, "rewards retained");
        assertEq(bAfter.totalPending, b.totalPending, "pending unchanged");
        assertEq(bAfter.totalStaked, 0);

        uint256 requiredAfter =
            a.totalPending + bAfter.totalPending + a.availableRewards + bAfter.availableRewards + core.unclaimedFeesB();
        assertEq(requiredAfter - tokenB.balanceOf(address(core)), deficit, "deficit unchanged");
    }

    function testWithdrawBRevertsOnPrincipalDeficit() public {
        uint256 stakeAmount = 100e18;
        _fundAndSchedule(Pool.B, 86400e18, 100 days);
        _stakeB(bob, stakeAmount);

        vm.warp(block.timestamp + 100 days);

        deal(address(tokenB), address(core), 0);

        vm.prank(bob);
        vm.expectRevert(abi.encodeWithSelector(DualPoolRewardEngine.PrincipalDeficit.selector, Pool.B, 0, stakeAmount));
        core.withdrawB(stakeAmount);
    }

    function testWithdrawBRevertsOnZeroStakeTimestamp() public {
        uint256 stakeAmount = 100e18;
        _fundAndSchedule(Pool.B, 86400e18, 100 days);
        _stakeB(bob, stakeAmount);

        vm.warp(block.timestamp + 100 days);

        stdstore.target(address(core)).sig("stakeTimestampB(address)").with_key(bob).checked_write(uint256(0));

        assertEq(core.stakeTimestampB(bob), 0);

        vm.prank(bob);
        vm.expectRevert(DualPoolRewardEngine.InvalidStakeTimestamp.selector);
        core.withdrawB(stakeAmount);
    }

    function testWithdrawBEarlyFull() public {
        uint256 stakeAmount = 100e18;
        _fundAndSchedule(Pool.B, 86400e18, 100 days);
        _stakeB(bob, stakeAmount);

        vm.warp(block.timestamp + 3 days);

        PoolInfo memory pBefore = core.getPool(Pool.B);
        uint256 expectedRewards = pBefore.rewardRate * 3 days; // rate=1e16, 259200s → 2592e18

        vm.prank(bob);
        core.withdrawB(stakeAmount);

        PoolInfo memory pAfter = core.getPool(Pool.B);
        (, uint256 rewards,) = core.userInfoB(bob);

        assertEq(rewards, expectedRewards, "exact rewards preserved");
        assertEq(pAfter.totalPending, rewards);
        assertEq(pAfter.bookedUserRewards, rewards);
        assertEq(core.unlockTimeB(bob), 0);
        assertEq(core.stakeTimestampB(bob), 0);
    }

    function testWithdrawBEarlyPartialPreservesRewards() public {
        uint256 stakeAmount = 100e18;
        _fundAndSchedule(Pool.B, 86400e18, 100 days);
        _stakeB(bob, stakeAmount);

        vm.warp(block.timestamp + 3 days);

        PoolInfo memory p = core.getPool(Pool.B);
        uint256 expectedRewards = p.rewardRate * 3 days; // = 2592e18

        // First tiny withdrawal triggers settle, crediting rewards
        vm.prank(bob);
        core.withdrawB(1e18);
        (, uint256 rewardsAfterFirst,) = core.userInfoB(bob);

        // 断言第一次提现后奖励等于预期值（如果没收逻辑还在，这里会是 0）
        assertEq(rewardsAfterFirst, expectedRewards, "rewards credited after first withdrawal");

        uint256 beforeUnlockTimeB = core.unlockTimeB(bob);
        uint256 beforeStakeTimestampB = core.stakeTimestampB(bob);

        // Second withdrawal must not change rewards
        vm.prank(bob);
        core.withdrawB(50e18);

        uint256 afterUnlockTimeB = core.unlockTimeB(bob);
        uint256 afterStakeTimestampB = core.stakeTimestampB(bob);

        (, uint256 rewardsAfterSecond,) = core.userInfoB(bob);
        assertEq(rewardsAfterSecond, rewardsAfterFirst, "rewards unchanged by second withdrawal");
        assertEq(beforeUnlockTimeB, afterUnlockTimeB);
        assertEq(beforeStakeTimestampB, afterStakeTimestampB);
    }

    function testWithdrawBEarlyBelowMinAmount() public {
        uint256 stakeAmount = 100e18;
        _fundAndSchedule(Pool.B, 86400e18, 100 days);
        _stakeB(bob, stakeAmount);

        vm.warp(block.timestamp + 3 days);

        vm.prank(alice);
        core.setMinEarlyExitAmountB(10e18);

        vm.prank(bob);
        vm.expectRevert(DualPoolRewardEngine.BelowMinEarlyExitB.selector);
        core.withdrawB(5e18);
    }

    function testWithdrawBEarlyZeroPenaltyPreservesRewards() public {
        uint256 stakeAmount = 100e18;
        _fundAndSchedule(Pool.B, 86400e18, 100 days);
        _stakeB(bob, stakeAmount);

        vm.warp(block.timestamp + 3 days);

        PoolInfo memory pBefore = core.getPool(Pool.B);
        uint256 expectedRewards = pBefore.rewardRate * 3 days;

        vm.prank(alice);
        core.setFees(0, 100, 50);

        vm.prank(bob);
        core.withdrawB(stakeAmount);
        (, uint256 rewards,) = core.userInfoB(bob);
        assertEq(rewards, expectedRewards, "exact rewards preserved with zero penalty");
    }

    function testWithdrawBEarlyPenaltyGoesToBudget() public {
        uint256 stakeAmount = 100e18;
        _fundAndSchedule(Pool.B, 86400e18, 100 days);
        _stakeB(bob, stakeAmount);

        vm.warp(block.timestamp + 3 days);

        vm.prank(bob);
        core.claimB();

        PoolInfo memory pBefore = core.getPool(Pool.B);
        uint256 balanceBefore = tokenB.balanceOf(address(core));

        vm.prank(bob);
        core.withdrawB(stakeAmount);

        PoolInfo memory pAfter = core.getPool(Pool.B);
        uint256 balanceAfter = tokenB.balanceOf(address(core));

        assertEq(pAfter.availableRewards - pBefore.availableRewards, 10e18, "penalty added to availableRewards");
        assertEq(balanceBefore - balanceAfter, 90e18, "contract lost net principal");
    }

    function testWithdrawBEarlyEmitsWithdrawn() public {
        uint256 stakeAmount = 100e18;
        _fundAndSchedule(Pool.B, 86400e18, 100 days);
        _stakeB(bob, stakeAmount);

        vm.warp(block.timestamp + 3 days);

        vm.prank(bob);
        vm.expectEmit(true, true, false, true, address(core));
        emit DualPoolRewardEngine.Withdrawn(bob, Pool.B, stakeAmount, 10e18, true);
        core.withdrawB(stakeAmount);
    }

    function _seedBadDebt(Pool debtPool) internal returns (EngineHarness) {
        EngineHarness harness = new EngineHarness(address(tokenA), address(tokenB), CAP, 24 hours);
        harness.setUserModule(address(userModule));
        harness.seedDebt(debtPool, 1e18);
        harness.seedPending(debtPool, 1e18);

        PoolInfo memory p = harness.getPool(debtPool);
        assertEq(p.badDebt, 1e18);
        assertEq(p.totalPending, 1e18);

        return harness;
    }

    function testEmergencyWithdrawAReturnsPrincipal() public {
        uint256 amount = 100e18;
        _stakeA(alice, amount);

        vm.prank(ops);
        core.enableEmergencyMode();

        uint256 beforeBal = tokenA.balanceOf(alice);

        vm.prank(alice);
        core.emergencyWithdrawA();

        PoolInfo memory pA = core.getPool(Pool.A);
        (uint256 staked,,) = core.userInfoA(alice);
        assertEq(tokenA.balanceOf(alice) - beforeBal, amount);
        assertEq(staked, 0);
        assertEq(pA.totalStaked, 0);
    }

    function testEmergencyWithdrawAPreservesRewards() public {
        uint256 amount = 100e18;
        _stakeA(alice, amount);

        _fundAndSchedule(Pool.A, 86400e18, 100 days);

        vm.warp(block.timestamp + 1000);

        vm.prank(ops);
        core.enableEmergencyMode();

        PoolInfo memory pBefore = core.getPool(Pool.A);
        uint256 expectedRewards = pBefore.rewardRate * 1000; // ≈ 864e18

        vm.prank(alice);
        core.emergencyWithdrawA();

        // 奖励保留，不没收
        (, uint256 rewards,) = core.userInfoA(alice);
        assertApproxEqAbs(rewards, expectedRewards, 1e6, "rewards preserved");
    }

    function testEmergencyWithdrawADoesNotTouchB() public {
        uint256 amount = 100e18;
        _stakeA(bob, amount);

        _fundAndSchedule(Pool.A, 86400e18, 100 days);

        vm.warp(block.timestamp + 1000);

        vm.prank(ops);
        core.enableEmergencyMode();

        PoolInfo memory beforePoolInfoB = core.getPool(Pool.B);

        vm.prank(bob);
        core.emergencyWithdrawA();

        PoolInfo memory afterPoolInfoB = core.getPool(Pool.B);

        assertEq(beforePoolInfoB.totalStaked, afterPoolInfoB.totalStaked);
    }

    function testEmergencyWithdrawBClearsLockAndWadp() public {
        uint256 amount = 100e18;
        _stakeB(bob, amount);

        _fundAndSchedule(Pool.B, 86400e18, 100 days);

        vm.warp(block.timestamp + 1000);

        vm.prank(ops);
        core.enableEmergencyMode();

        vm.prank(bob);
        core.emergencyWithdrawB();

        assertEq(core.unlockTimeB(bob), 0);
        assertEq(core.stakeTimestampB(bob), 0);
    }

    function testEmergencyWithdrawBPreservesRewards() public {
        uint256 amount = 100e18;
        _stakeB(bob, amount);

        _fundAndSchedule(Pool.B, 86400e18, 100 days);

        vm.warp(block.timestamp + 1000);

        vm.prank(ops);
        core.enableEmergencyMode();

        PoolInfo memory pBefore = core.getPool(Pool.B);
        uint256 expectedRewards = pBefore.rewardRate * 1000;

        vm.prank(bob);
        core.emergencyWithdrawB();

        // 奖励保留，不没收
        (, uint256 rewards,) = core.userInfoB(bob);
        assertApproxEqAbs(rewards, expectedRewards, 1e6, "rewards preserved");
    }

    function testEmergencyWithdrawIgnoresPaused() public {
        uint256 amount = 100e18;
        _stakeB(bob, amount);

        _fundAndSchedule(Pool.B, 86400e18, 100 days);

        vm.warp(block.timestamp + 1000);

        vm.prank(ops);
        core.enableEmergencyMode();

        assertTrue(core.paused());
        assertTrue(core.emergencyMode());

        PoolInfo memory pBefore = core.getPool(Pool.B);
        uint256 expectedRewards = pBefore.rewardRate * 1000;

        vm.prank(bob);
        core.emergencyWithdrawB();

        // 奖励保留
        (, uint256 rewards,) = core.userInfoB(bob);
        assertApproxEqAbs(rewards, expectedRewards, 1e6, "rewards preserved");
    }

    function testEmergencyWithdrawRevertsWhenNotEmergency() public {
        uint256 amount = 100e18;
        _stakeB(bob, amount);

        _fundAndSchedule(Pool.B, 86400e18, 100 days);

        vm.warp(block.timestamp + 1000);

        vm.prank(bob);
        vm.expectRevert(DualPoolRewardEngine.WrongState.selector);
        core.emergencyWithdrawB();
    }

    function testEmergencyWithdrawRevertsInShutdown() public {
        uint256 amount = 100e18;
        _stakeB(bob, amount);

        _fundAndSchedule(Pool.B, 86400e18, 100 days);

        vm.warp(block.timestamp + 1000);

        _forceShutdown();

        vm.prank(bob);
        vm.expectRevert(DualPoolRewardEngine.WrongState.selector);
        core.emergencyWithdrawB();
    }

    function testEmergencyWithdrawRevertsWithoutStake() public {
        _fundAndSchedule(Pool.A, 86400e18, 100 days);

        vm.prank(ops);
        core.enableEmergencyMode();

        vm.prank(bob);
        vm.expectRevert(DualPoolRewardEngine.NoStake.selector);
        core.emergencyWithdrawA();
    }

    function testEmergencyWithdrawRevertsOnPrincipalDeficit() public {
        uint256 amount = 100e18;
        _stakeA(bob, amount);

        _fundAndSchedule(Pool.A, 86400e18, 100 days);

        deal(address(tokenA), address(core), 0);

        PoolInfo memory pA = core.getPool(Pool.A);

        uint256 balance = pA.stakingToken.balanceOf(address(core));

        vm.prank(ops);
        core.enableEmergencyMode();

        bytes memory err =
            abi.encodeWithSelector(DualPoolRewardEngine.PrincipalDeficit.selector, Pool.A, balance, pA.totalStaked);
        vm.prank(bob);
        vm.expectRevert(err);
        core.emergencyWithdrawA();
    }

    function testEmergencyWithdrawNotBlockedByBadDebt() public {
        (EngineHarness core) = _deployHarness();
        uint256 amount = 1000e18;
        deal(address(tokenB), ops, amount);

        vm.prank(ops);
        tokenB.approve(address(core), amount);

        vm.prank(ops);
        core.fundRewards(Pool.A, amount);

        vm.prank(alice);
        core.scheduleRewards(Pool.A, 30 days);

        core.seedDebt(Pool.B, 1);
        core.seedPending(Pool.B, 1);

        deal(address(tokenA), bob, 100e18);
        vm.prank(bob);
        tokenA.approve(address(core), 100e18);
        vm.prank(bob);
        core.stakeA(100e18);

        vm.warp(block.timestamp + 1000);

        vm.prank(ops);
        core.enableEmergencyMode();

        vm.prank(bob);
        core.emergencyWithdrawA();

        (uint256 staked,,) = core.userInfoA(bob);
        assertEq(staked, 0);
    }

    function testEmergencyWithdrawAWithFOTWithinCap() public {
        uint256 feeBP = 500;
        (DualPoolStaking fotCore, MockFOTERC20 fotToken) = _deployFOTACore(feeBP);
        vm.prank(deployer);
        fotCore.setAdmin(alice, true);

        deal(address(fotToken), bob, 100e18);

        vm.prank(bob);
        fotToken.approve(address(fotCore), 100e18);
        vm.prank(bob);
        fotCore.stakeA(100e18);
        (uint256 staked,,) = fotCore.userInfoA(bob);
        assertEq(staked, 95e18);

        vm.prank(ops);
        fotCore.enableEmergencyMode();

        vm.prank(bob);
        fotCore.emergencyWithdrawA();
        (uint256 stakedAfter,,) = fotCore.userInfoA(bob);
        assertEq(stakedAfter, 0);
        assertEq(fotToken.balanceOf(bob), 90.25e18);
        assertEq(fotToken.balanceOf(address(fotCore)), 0);
    }

    function testEmergencyWithdrawEmitsEvent() public {
        uint256 amount = 100e18;
        _stakeB(bob, amount);

        _fundAndSchedule(Pool.B, 86400e18, 100 days);

        vm.warp(block.timestamp + 1000);

        vm.prank(ops);
        core.enableEmergencyMode();

        vm.prank(bob);
        vm.expectEmit(true, true, false, true, address(core));
        emit DualPoolRewardEngine.EmergencyWithdrawn(bob, Pool.B, 100e18, 10e18, block.timestamp);
        core.emergencyWithdrawB();
    }

    function testEmergencyWithdrawARevertsWhenBCatchUpIncomplete() public {
        EngineHarness harness = new EngineHarness(address(tokenA), address(tokenB), CAP, 24 hours);
        harness.setUserModule(address(userModule));
        harness.setAdminModule(address(adminModule));
        harness.setOperator(ops, true);

        harness.seedPool(Pool.B, 0, 0, 2000 days, 10e18, 0);

        vm.warp(block.timestamp + 1501 days);

        vm.prank(ops);
        harness.enableEmergencyMode();

        vm.prank(alice);
        vm.expectRevert(DualPoolRewardEngine.CatchUpIncomplete.selector);
        harness.emergencyWithdrawA();
    }

    function testEmergencyWithdrawAPreservesRewardsWithDeficit() public {
        EngineHarness harness = new EngineHarness(address(tokenA), address(tokenB), CAP, 24 hours);
        harness.setUserModule(address(userModule));
        harness.setOperator(ops, true);

        harness.seedPool(Pool.A, 0, 0, 0, 100e18, 0);
        harness.seedUser(Pool.A, alice, 100e18, 0);
        harness.seedUserRewards(Pool.A, alice, 50e18);
        harness.seedPending(Pool.A, 50e18);
        harness.seedBooked(Pool.A, 50e18);

        harness.seedPool(Pool.B, 0, 0, 0, 300e18, 0);

        deal(address(tokenA), address(harness), 100e18);
        deal(address(tokenB), address(harness), 200e18);

        vm.prank(ops);
        harness.enableEmergencyMode();

        vm.prank(alice);
        harness.emergencyWithdrawA();

        // 奖励保留，不没收；cross-pool deficit 不影响用户账本
        assertEq(harness.getUserA(alice).rewards, 50e18, "rewards preserved");
        assertEq(harness.getPool(Pool.A).totalPending, 50e18, "pending preserved");
        assertEq(harness.getPool(Pool.A).bookedUserRewards, 50e18, "booked preserved");
        assertEq(harness.getPool(Pool.A).totalStaked, 0, "principal withdrawn");

        // 没有 cross-pool 预算回流
        assertEq(harness.getPool(Pool.B).availableRewards, 0);
        assertEq(tokenB.balanceOf(address(harness)), 200e18);
    }

    function testEmergencyWithdrawAIgnoresPaused() public {
        uint256 amount = 100e18;
        _stakeA(alice, amount);

        _fundAndSchedule(Pool.A, 86400e18, 100 days);
        vm.warp(block.timestamp + 1000);

        vm.prank(ops);
        core.enableEmergencyMode();

        assertTrue(core.paused());
        assertTrue(core.emergencyMode());

        uint256 beforeBal = tokenA.balanceOf(alice);
        PoolInfo memory pBefore = core.getPool(Pool.A);
        uint256 expectedRewards = pBefore.rewardRate * 1000;

        vm.prank(alice);
        core.emergencyWithdrawA();

        assertEq(tokenA.balanceOf(alice) - beforeBal, amount);

        (uint256 stakedA, uint256 rewardsA,) = core.userInfoA(alice);
        assertEq(stakedA, 0);
        // 奖励保留
        assertApproxEqAbs(rewardsA, expectedRewards, 1e6, "rewards preserved");
        assertEq(core.getPool(Pool.A).totalStaked, 0);
    }

    // ============ net == 0 分支测试 ============

    /// @notice 正常退出 1 wei：手续费向上取整为 1 wei，净额为 0，转账被跳过
    function testWithdrawBMatureOneWeiNetZero() public {
        _stakeB(bob, 1e18);
        vm.warp(block.timestamp + 8 days); // unlocked, holding < 90d => 100bp fee

        uint256 bobBefore = tokenB.balanceOf(bob);
        uint256 contractBefore = tokenB.balanceOf(address(core));

        vm.prank(bob);
        core.withdrawB(1); // 1 wei * 100bp / 10000 = ceil(0.01) = 1 wei fee, net = 0

        assertEq(core.unclaimedFeesB(), 1, "fee = 1 wei");
        assertEq(tokenB.balanceOf(bob), bobBefore, "bob balance unchanged (net=0)");
        assertEq(tokenB.balanceOf(address(core)), contractBefore, "contract balance unchanged");
        (uint256 staked,,) = core.userInfoB(bob);
        assertEq(staked, 1e18 - 1, "principal reduced by 1 wei");
    }

    /// @notice 仓位只剩 1 wei 时全额提现：手续费 1 wei，本金归零，锁定清空
    function testWithdrawBMatureLastWeiClearsLock() public {
        _stakeB(bob, 1); // stake 1 wei
        vm.warp(block.timestamp + 8 days);

        vm.prank(bob);
        core.withdrawB(1);

        (uint256 staked,,) = core.userInfoB(bob);
        assertEq(staked, 0, "principal cleared");
        assertEq(core.unlockTimeB(bob), 0, "lock cleared");
        assertEq(core.stakeTimestampB(bob), 0, "WADP cleared");
        assertEq(core.unclaimedFeesB(), 1, "fee = 1 wei");
    }
}
