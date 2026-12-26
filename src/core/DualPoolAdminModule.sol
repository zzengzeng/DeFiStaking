// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";

import {IDualPoolAdminModule} from "../interfaces/IDualPoolAdminModule.sol";
import {DelegateCallGuard} from "./DelegateCallGuard.sol";

import {DualPoolBase} from "./DualPoolBase.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Pool, PoolInfo} from "../StakeTypes.sol";

import {IDualPoolStakingAdmin} from "../interfaces/IDualPoolStakingAdmin.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

/// @dev 继承 DualPoolBase 以与 Core 逐槽一致；禁止声明线性状态，私有状态须用 ERC-7201。
contract DualPoolAdminModule is DualPoolBase, IDualPoolAdminModule, DelegateCallGuard {
    using SafeERC20 for IERC20;
    /// @dev Ownable 仅作用于模块合约自身（从不使用）的存储；delegatecall 时读写的是 Core 存储。
    constructor() Ownable(msg.sender) {}

    error WindowActive();
    error InvalidRate();
    error UnderfundedSchedule();
    error RewardIndexCapacity();
    error InvalidPayer();
    error NoBadDebt();

    event RewardScheduled(
        Pool indexed pool, uint256 effectiveDuration, uint256 newRate, uint256 time, uint256 periodFinish
    );

    event BadDebtResolved(Pool indexed pool, uint256 repayAmount, uint256 currentTime);
    event BadDebtResolvedTotal(uint256 totalRepaid, uint256 currentTime);

    function setLockDuration(uint256 newLockDuration) external override onlyDelegateCall {
        if (newLockDuration == 0 || newLockDuration > MAX_LOCK_DURATION) {
            revert InvalidLockDuration();
        }

        uint256 oldLockDuration = lockDuration;
        lockDuration = newLockDuration;
        emit LockDurationUpdated(oldLockDuration, newLockDuration, block.timestamp);
    }

    function setFeeRecipient(address newFeeRecipient) external override onlyDelegateCall {
        if (newFeeRecipient == address(0)) revert ZeroAddress();
        if (newFeeRecipient == address(this)) revert InvalidFeeRecipient();
        address oldFeeRecipient = feeRecipient;
        feeRecipient = newFeeRecipient;
        emit FeeRecipientUpdated(oldFeeRecipient, newFeeRecipient, block.timestamp);
    }

    function setMaxTransferFeeBP(uint256 newMaxTransferFeeBP) external override onlyDelegateCall {
        if (newMaxTransferFeeBP > BASIS_POINTS) revert InvalidMaxTransferFeeBP();
        uint256 old = maxTransferFeeBP;
        maxTransferFeeBP = newMaxTransferFeeBP;
        emit MaxTransferFeeBPUpdated(old, newMaxTransferFeeBP, block.timestamp);
    }

    function setMinClaimAmount(uint256 newMinClaimAmount) external override onlyDelegateCall {
        if (newMinClaimAmount > MAX_MIN_CLAIM_AMOUNT) revert InvalidMinClaimAmount();
        uint256 old = minClaimAmount;
        minClaimAmount = newMinClaimAmount;
        emit MinClaimAmountUpdated(old, newMinClaimAmount, block.timestamp);
    }

    function setMaxTVLCap(Pool pool, uint256 newMaxTVLCap) external override onlyDelegateCall {
        PoolInfo storage p = _pool(pool);
        uint256 old = p.maxTVLCap;
        p.maxTVLCap = newMaxTVLCap;
        emit MaxTVLCapUpdated(pool, old, newMaxTVLCap, block.timestamp);
    }

    function setMinStakeAmount(Pool pool, uint256 newMinStakeAmount) external override onlyDelegateCall {
        PoolInfo storage p = _pool(pool);
        uint256 old = p.minStakeAmount;
        p.minStakeAmount = newMinStakeAmount;
        emit MinStakeAmountUpdated(pool, old, newMinStakeAmount, block.timestamp);
    }

    function setRewardDuration(Pool pool, uint256 newRewardDuration) external override onlyDelegateCall {
        PoolInfo storage p = _pool(pool);
        uint256 old = p.rewardDuration;
        if (
            newRewardDuration != 0
                && (newRewardDuration < MIN_REWARD_DURATION || newRewardDuration > MAX_REWARD_DURATION)
        ) {
            revert InvalidRewardDuration();
        }
        p.rewardDuration = newRewardDuration;
        emit RewardDurationUpdated(pool, old, newRewardDuration, block.timestamp);
    }

    function setFees(uint256 penaltyBP, uint256 withdrawBP, uint256 midTermBP) external override onlyDelegateCall {
        if (penaltyBP > MAX_EARLY_EXIT_PENALTY_BP) revert InvalidPenaltyFee();
        if (withdrawBP > MAX_WITHDRAW_BP) revert InvalidWithdrawFee();
        if (midTermBP > MAX_MIDTERM_BP) revert InvalidMidTermFee();
        penaltyFeeBP = penaltyBP;
        withdrawFeeBP = withdrawBP;
        midTermFeeBP = midTermBP;
        emit FeesUpdated(penaltyBP, withdrawBP, midTermBP, block.timestamp);
    }

    function setMinEarlyExitAmountB(uint256 newMinEarlyExitAmountB) external override onlyDelegateCall {
        uint256 old = minEarlyExitAmountB;
        minEarlyExitAmountB = newMinEarlyExitAmountB;
        emit MinEarlyExitAmountBUpdated(old, newMinEarlyExitAmountB, block.timestamp);
    }

    /// @dev 速率上限策略（评审 N3，PRD §4.5）：duration 由治理填写，超 cap 直接回滚 InvalidRate，
    ///      让治理自行调整参数。预算 > maxRate × MAX_REWARD_DURATION 时任何时长都会回滚，应改用 reanchorRewards。
    function scheduleRewards(Pool pool, uint256 duration) external override onlyDelegateCall {
        if (emergencyMode || shutdownMode) revert WrongState();

        _updateGlobalA();
        _updateGlobalB();

        if (poolA.badDebt != 0 || poolB.badDebt != 0) revert BadDebtExists();

        _assertInvariantB();

        uint256 effectiveDuration = duration == 0 ? _pool(pool).rewardDuration : duration;

        if (effectiveDuration < MIN_REWARD_DURATION || effectiveDuration > MAX_REWARD_DURATION) {
            revert InvalidRewardDuration();
        }

        uint256 time = _effectiveTime();

        PoolInfo storage p = _pool(pool);

        if (p.periodFinish > time) revert WindowActive();

        uint256 newRate = p.availableRewards / effectiveDuration;
        if (newRate == 0) revert InvalidRate();
        if (newRate > _maxRewardRate(pool)) revert InvalidRate();

        if (newRate * effectiveDuration > p.availableRewards) revert UnderfundedSchedule();

        uint256 headroom = (type(uint256).max - p.accRewardPerToken) / REWARD_PRECISION;
        if (newRate > headroom / effectiveDuration) revert RewardIndexCapacity();

        p.rewardRate = newRate;
        p.periodFinish = time + effectiveDuration;
        p.lastUpdateTime = time;

        emit RewardScheduled(pool, effectiveDuration, newRate, time, p.periodFinish);
    }

    function activateShutdown() external override onlyDelegateCall {
        if (!emergencyMode) revert WrongState();
        if (shutdownMode) revert AlreadyShutDown();
        shutdownMode = true;
        shutdownAt = block.timestamp;
        emit ShutdownActivated(msg.sender, shutdownAt, block.timestamp);
    }

    /// @notice 紧急状态超时后，任何人可推进停机。终局奖励时间已冻结为 pausedAt。
    function timeoutShutdown() external override onlyDelegateCall {
        if (!emergencyMode) revert WrongState();
        if (shutdownMode) revert AlreadyShutDown();
        uint256 availableAt = emergencyAt + EMERGENCY_MAX_DURATION;
        if (block.timestamp < availableAt) revert EmergencyTimeoutNotReached(availableAt);
        shutdownMode = true;
        shutdownAt = block.timestamp;
        emit ShutdownActivated(msg.sender, shutdownAt, block.timestamp);
    }

    function claimFees() external override onlyDelegateCall {
        if (emergencyMode || shutdownMode) revert WrongState();

        if (feeRecipient == address(0)) revert ZeroAddress();

        _updateGlobalA();
        _updateGlobalB();

        if (poolA.badDebt != 0 || poolB.badDebt != 0) revert BadDebtExists();

        _assertInvariantB();

        uint256 amount = unclaimedFeesB;

        if (amount == 0) revert NothingToClaim();

        unclaimedFeesB = 0;

        _transferGross(rewardTokenB, feeRecipient, amount);

        _assertInvariantB();

        emit FeesClaimed(msg.sender, feeRecipient, amount, block.timestamp);
    }

    function cancelRewardSchedule(Pool pool) external override onlyDelegateCall {
        if (emergencyMode || shutdownMode) revert WrongState();

        _updateGlobalA();
        _updateGlobalB();

        uint256 time = _effectiveTime();
        PoolInfo storage poolInfo = _pool(pool);
        if (poolInfo.periodFinish <= time) revert NoActiveWindow();

        uint256 remainingBudget = poolInfo.availableRewards;

        poolInfo.rewardRate = 0;
        poolInfo.periodFinish = time;
        poolInfo.lastUpdateTime = time;

        emit RewardScheduleCancelled(pool, remainingBudget, time);
    }

    function rebalanceBudgets(Pool from, Pool to, uint256 amt) external override onlyDelegateCall {
        if (emergencyMode || shutdownMode) revert WrongState();
        if (from == to) revert SamePool();
        if (amt == 0) revert ZeroAmount();

        _updateGlobalA();
        _updateGlobalB();

        if (poolA.badDebt != 0 || poolB.badDebt != 0) revert BadDebtExists();

        uint256 time = _effectiveTime();
        PoolInfo storage poolFrom = _pool(from);
        uint256 remaining = poolFrom.periodFinish > time ? poolFrom.periodFinish - time : 0;
        uint256 committed = poolFrom.rewardRate * remaining;

        if (poolFrom.availableRewards < committed) revert ScheduleUnderfunded();

        uint256 freeBudget = poolFrom.availableRewards - committed;

        if (amt > freeBudget) revert InsufficientFreeBudget();

        poolFrom.availableRewards -= amt;
        _pool(to).availableRewards += amt;

        _assertInvariantB();

        emit BudgetRebalanced(from, to, amt, time);
    }

    function recoverToken(IERC20 token, address to, uint256 amount) external override onlyDelegateCall {
        if (amount == 0 || to == address(0) || to == address(this)) revert InvalidRecovery();

        if (address(token) == address(poolA.stakingToken)) {
            uint256 balance = token.balanceOf(address(this));
            if (balance <= poolA.totalStaked) revert NoExcessTokenA();
            if (amount > balance - poolA.totalStaked) revert CannotRecoverStakedTokenA();
        } else if (address(token) == address(poolB.stakingToken)) {
            _updateGlobalA();
            _updateGlobalB();
            if (poolA.badDebt != 0 || poolB.badDebt != 0) revert BadDebtExists();
            uint256 balance = token.balanceOf(address(this));
            uint256 required = _tokenBRequired();
            if (balance <= required) revert NoExcessTokenB();
            if (amount > balance - required) revert ExceedsExcess();
        } else {
            token.safeTransfer(to, amount);
            emit TokenRecovered(address(token), to, amount);
            return;
        }
        _transferGross(token, to, amount);

        emit TokenRecovered(address(token), to, amount);
    }

    function resolveBadDebt(address payer, uint256 amount) external override onlyDelegateCall {
        address governancePayer = IDualPoolStakingAdmin(msg.sender).timelockGovernance();
        if (payer != governancePayer || payer == address(0) || payer == address(this)) revert InvalidPayer();
        if (amount == 0) revert ZeroAmount();

        _updateGlobalA();
        _updateGlobalB();

        if (poolA.badDebt == 0 && poolB.badDebt == 0) revert NoBadDebt();

        uint256 remaining = _transferInMeasured(rewardTokenB, payer, amount);
        uint256 totalRepaid = 0;

        if (remaining > 0 && poolA.badDebt > 0) {
            uint256 repayA = Math.min(remaining, poolA.badDebt);
            poolA.badDebt -= repayA;
            remaining -= repayA;
            totalRepaid += repayA;
            emit BadDebtResolved(Pool.A, repayA, block.timestamp);
        }

        if (remaining > 0 && poolB.badDebt > 0) {
            uint256 repayB = Math.min(remaining, poolB.badDebt);
            poolB.badDebt -= repayB;
            remaining -= repayB;
            totalRepaid += repayB;
            emit BadDebtResolved(Pool.B, repayB, block.timestamp);
        }

        if (totalRepaid > 0) emit BadDebtResolvedTotal(totalRepaid, block.timestamp);
        if (remaining > 0) poolB.availableRewards += remaining;

        _assertInvariantB();
    }

    /// @dev 速率上限策略（评审 N3，PRD §4.5）：本入口无可调参数，速率由链上状态推算；
    ///      超 cap 时截断到 cap 并发出 RewardRateCapped，多出的预算留在 availableRewards。
    function reanchorRewards(Pool pool) external override onlyDelegateCall {
        if (emergencyMode || shutdownMode) revert WrongState();

        _updateGlobalA();
        _updateGlobalB();

        if (poolA.badDebt != 0 || poolB.badDebt != 0) revert BadDebtExists();
        _assertInvariantB();

        uint256 time = _effectiveTime();
        PoolInfo storage poolInfo = _pool(pool);
        uint256 budget = poolInfo.availableRewards;

        if (budget == 0) revert NoRewardBudget();

        uint256 remainingTime = poolInfo.periodFinish > time ? poolInfo.periodFinish - time : 0;
        uint256 maxRate = _maxRewardRate(pool);
        uint256 newRate;
        uint256 duration;
        uint256 requestedRate; // 截断前的速率；微排放分支保持 0，不会触发 RewardRateCapped
        bool wasActive = remainingTime > 0;

        if (remainingTime > 0) {
            uint256 rawRate = budget / remainingTime;
            if (rawRate == 0) {
                newRate = 1;
                duration = budget;
                poolInfo.lastUpdateTime = time;
                poolInfo.periodFinish = time + duration;
            } else {
                requestedRate = rawRate;
                newRate = rawRate > maxRate ? maxRate : rawRate;
                duration = remainingTime;
            }
        } else {
            if (budget < MIN_REWARD_DURATION) {
                duration = budget;
                newRate = 1;
            } else {
                duration = Math.min(MAX_REWARD_DURATION, Math.max(MIN_REWARD_DURATION, Math.ceilDiv(budget, maxRate)));

                requestedRate = budget / duration;
                newRate = Math.min(maxRate, requestedRate);
            }

            if (newRate == 0) revert InvalidRate();
            if (newRate * duration > budget) revert UnderfundedSchedule();
            poolInfo.lastUpdateTime = time;
            poolInfo.periodFinish = time + duration;
        }

        uint256 headroom = (type(uint256).max - poolInfo.accRewardPerToken) / REWARD_PRECISION;
        if (newRate > headroom / duration) revert RewardIndexCapacity();
        poolInfo.rewardRate = newRate;

        emit RewardReanchored(pool, wasActive, duration, newRate, time, poolInfo.periodFinish);
        if (requestedRate > newRate) {
            emit RewardRateCapped(pool, requestedRate, newRate, budget - newRate * duration);
        }
    }

    function forceShutdownFinalize() external override onlyDelegateCall {
        if (!shutdownMode) revert NotShutdown();
        if (shutdownFinalized) revert AlreadyFinalized();
        if (block.timestamp < shutdownAt + SHUTDOWN_GRACE_PERIOD) revert GracePeriodNotMet();
        if (block.timestamp < shutdownAt + SHUTDOWN_DEADLOCK_BYPASS) {
            if (poolA.totalStaked != 0 || poolB.totalStaked != 0) revert StillStaked();
        }

        _updateGlobalA();
        _updateGlobalB();

        if (poolA.badDebt != 0 || poolB.badDebt != 0) revert BadDebtExists();

        if (poolA.bookedUserRewards > poolA.totalPending || poolB.bookedUserRewards > poolB.totalPending) {
            revert BookedRewardsExceedPending();
        }

        bool hasRemainingStake = poolA.totalStaked != 0 || poolB.totalStaked != 0;

        uint256 pendingABefore = poolA.totalPending;
        uint256 pendingBBefore = poolB.totalPending;

        uint256 keptA = poolA.totalStaked != 0 ? pendingABefore : poolA.bookedUserRewards;
        uint256 keptB = poolB.totalStaked != 0 ? pendingBBefore : poolB.bookedUserRewards;
        uint256 trimmedA = pendingABefore - keptA;
        uint256 trimmedB = pendingBBefore - keptB;

        uint256 protectedB = poolB.totalStaked + keptA + keptB;
        uint256 bookResidual = poolA.availableRewards + poolB.availableRewards + unclaimedFeesB + trimmedA + trimmedB;

        uint256 balanceB = rewardTokenB.balanceOf(address(this));
        uint256 balanceA = poolA.stakingToken.balanceOf(address(this));
        if (balanceA < poolA.totalStaked) revert PrincipalADeficit();
        if (balanceB < protectedB) revert UserLiabilitiesUnfunded();

        uint256 sweep = Math.min(bookResidual, balanceB - protectedB);
        uint256 writtenDown = bookResidual - sweep;

        if (writtenDown > 0) {
            writtenOffB += writtenDown;
            emit ResidualWrittenDown(writtenDown, writtenOffB, block.timestamp);
        }

        if (sweep > 0 && (feeRecipient == address(0) || feeRecipient == address(this))) {
            revert InvalidFeeRecipient();
        }

        poolA.totalPending = keptA;
        poolB.totalPending = keptB;
        poolA.availableRewards = 0;
        poolB.availableRewards = 0;
        unclaimedFeesB = 0;
        poolA.rewardRate = 0;
        poolB.rewardRate = 0;
        poolA.periodFinish = poolA.lastUpdateTime;
        poolB.periodFinish = poolB.lastUpdateTime;

        if (sweep > 0) _transferGross(rewardTokenB, feeRecipient, sweep);

        if (rewardTokenB.balanceOf(address(this)) < protectedB) revert UserLiabilitiesUnfunded();
        _assertInvariantB();

        if (trimmedA > 0) emit OrphanTrimmed(Pool.A, pendingABefore, keptA, trimmedA, block.timestamp);
        if (trimmedB > 0) emit OrphanTrimmed(Pool.B, pendingBBefore, keptB, trimmedB, block.timestamp);
        emit ShutdownResidualSwept(protectedB, bookResidual, sweep, writtenDown, block.timestamp);

        if (!shutdownFinalized && !hasRemainingStake) {
            shutdownFinalized = true;
            emit ProtocolShutdownComplete(block.timestamp);
        }
    }
}
