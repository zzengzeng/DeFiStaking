// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {DelegateCallGuard} from "./DelegateCallGuard.sol";

import {DualPoolBase} from "./DualPoolBase.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Pool, PoolInfo, UserInfo} from "../StakeTypes.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {IDualPoolUserModule} from "../interfaces/IDualPoolUserModule.sol";

/// @dev 继承 DualPoolBase 以与 Core 逐槽一致；禁止声明线性状态，私有状态须用 ERC-7201。
contract DualPoolUserModule is DualPoolBase, IDualPoolUserModule, DelegateCallGuard {
    /// @dev Ownable 仅作用于模块合约自身（从不使用）的存储；delegatecall 时读写的是 Core 存储。
    constructor() Ownable(msg.sender) {}

    using SafeERC20 for IERC20;

    function stakeA(uint256 amount) external onlyDelegateCall {
        if (paused() || emergencyMode || shutdownMode) revert WrongState();
        if (amount == 0) revert ZeroAmount();

        _updateGlobalA();
        _settleUserA(msg.sender);

        IERC20 token = poolA.stakingToken;
        uint256 payerBefore = token.balanceOf(msg.sender);
        uint256 coreBefore = token.balanceOf(address(this));

        token.safeTransferFrom(msg.sender, address(this), amount);

        uint256 payerAfter = token.balanceOf(msg.sender);
        uint256 coreAfter = token.balanceOf(address(this));

        uint256 paid = payerBefore - payerAfter;
        uint256 received = coreAfter - coreBefore;

        if (paid != amount) revert PayerDeductionMismatch();
        if (received == 0 || received > amount) revert ReceivedExceedsAmount();
        if ((amount - received) * BASIS_POINTS > amount * maxTransferFeeBP) revert FeeExceedsCap();

        if (received < poolA.minStakeAmount) revert BelowMinStake();
        if (poolA.totalStaked + received > MAX_REWARD_SHARES_A) revert RewardShareLimit();
        if (poolA.maxTVLCap != 0 && poolA.totalStaked + received > poolA.maxTVLCap) revert CapExceeded();

        userInfoA[msg.sender].rewardPaid = poolA.accRewardPerToken;

        userInfoA[msg.sender].staked += received;
        poolA.totalStaked += received;

        if (token.balanceOf(address(this)) < poolA.totalStaked) revert InsufficientCoverage();

        emit Staked(msg.sender, Pool.A, received, 0);
    }

    function stakeB(uint256 amount) external onlyDelegateCall {
        if (paused() || emergencyMode || shutdownMode) revert WrongState();
        if (amount == 0) revert ZeroAmount();

        _updateGlobalB();
        _settleUserB(msg.sender);

        IERC20 token = poolB.stakingToken;
        uint256 payerBefore = token.balanceOf(msg.sender);
        uint256 coreBefore = token.balanceOf(address(this));
        token.safeTransferFrom(msg.sender, address(this), amount);

        uint256 payerAfter = token.balanceOf(msg.sender);
        uint256 coreAfter = token.balanceOf(address(this));

        uint256 paid = payerBefore - payerAfter;
        uint256 received = coreAfter - coreBefore;

        if (paid != amount) revert PayerDeductionMismatch();
        if (received == 0 || received > amount) revert ReceivedExceedsAmount();
        if ((amount - received) * BASIS_POINTS > amount * maxTransferFeeBP) revert FeeExceedsCap();

        if (received < poolB.minStakeAmount) revert BelowMinStake();
        if (received + poolB.totalStaked > MAX_REWARD_SHARES_B) revert RewardShareLimit();
        if (poolB.maxTVLCap != 0 && received + poolB.totalStaked > poolB.maxTVLCap) revert CapExceeded();

        uint256 oldStaked = userInfoB[msg.sender].staked;
        uint256 oldTs = stakeTimestampB[msg.sender];
        stakeTimestampB[msg.sender] = _updateWADP(oldStaked, oldTs, received);

        userInfoB[msg.sender].rewardPaid = poolB.accRewardPerToken;
        userInfoB[msg.sender].staked += received;
        poolB.totalStaked += received;

        unlockTimeB[msg.sender] = _updateRollingLock(unlockTimeB[msg.sender], lockDuration);

        _assertInvariantB();

        emit Staked(msg.sender, Pool.B, received, unlockTimeB[msg.sender]);
    }

    function _updateWADP(uint256 oldStaked, uint256 oldTimestamp, uint256 addedAmount)
        internal
        view
        returns (uint256 newTimestamp)
    {
        if (oldStaked == 0) return block.timestamp;
        if (addedAmount == 0) return oldTimestamp;
        if (oldTimestamp > block.timestamp) revert InvalidStakeTimestamp();

        // 旧起点封顶：超过 FEE_TIER_2 的资历不能转移给新资金
        uint256 cappedTimestamp = oldTimestamp;
        if (block.timestamp - oldTimestamp > FEE_TIER_2) {
            cappedTimestamp = block.timestamp - FEE_TIER_2;
        }

        return cappedTimestamp
            + Math.mulDiv(addedAmount, (block.timestamp - cappedTimestamp), oldStaked + addedAmount, Math.Rounding.Ceil);
    }

    function _updateRollingLock(uint256 _oldUnlockTime, uint256 _lockDuration)
        internal
        view
        returns (uint256 newUnlockTimeB)
    {
        uint256 fromNow = block.timestamp + _lockDuration;
        return _oldUnlockTime > fromNow ? _oldUnlockTime : fromNow;
    }

    function withdrawA(uint256 amount) external onlyDelegateCall {
        if (emergencyMode && !shutdownMode) revert EmergencyStatus();
        // 暂停超过 MAX_PAUSE_DURATION 后自动放开本金退出（协议状态不得无限期冻结本金）
        if (!shutdownMode && paused() && block.timestamp < pausedAt + MAX_PAUSE_DURATION) {
            revert PausedStatus();
        }

        if (amount == 0 || amount > userInfoA[msg.sender].staked) revert InvalidAmount();

        _updateGlobalA();
        _settleUserA(msg.sender);

        uint256 balance = poolA.stakingToken.balanceOf(address(this));
        if (balance < poolA.totalStaked) {
            revert PrincipalDeficit(Pool.A, balance, poolA.totalStaked);
        }

        userInfoA[msg.sender].staked -= amount;
        poolA.totalStaked -= amount;

        _transferGross(poolA.stakingToken, msg.sender, amount);

        emit Withdrawn(msg.sender, Pool.A, amount, 0, false);
    }

    function withdrawB(uint256 amount) external onlyDelegateCall {
        if (emergencyMode && !shutdownMode) revert EmergencyStatus();
        bool pauseExpired =
            !shutdownMode && paused() && block.timestamp >= pausedAt + MAX_PAUSE_DURATION;
        // 暂停未超时则禁止本金退出；超过 MAX_PAUSE_DURATION 后自动放开
        if (!shutdownMode && paused() && !pauseExpired) revert PausedStatus();

        if (amount == 0 || amount > userInfoB[msg.sender].staked) revert InvalidAmount();

        _updateGlobalB();
        _settleUserB(msg.sender);

        PoolInfo storage poolInfo = _pool(Pool.B);
        UserInfo storage userInfo = userInfoB[msg.sender];

        uint256 feeOrPenalty;
        bool isEarly = block.timestamp < unlockTimeB[msg.sender];

        if (shutdownMode) {
            feeOrPenalty = 0;
            isEarly = false;
        } else if (isEarly) {
            // early exit
            if (amount < minEarlyExitAmountB) revert BelowMinEarlyExitB();
            feeOrPenalty = Math.mulDiv(amount, penaltyFeeBP, BASIS_POINTS, Math.Rounding.Ceil);
            poolInfo.availableRewards += feeOrPenalty;
        } else {
            uint256 stakeTs = stakeTimestampB[msg.sender];
            if (stakeTs == 0 || stakeTs > block.timestamp) {
                revert InvalidStakeTimestamp();
            }
            feeOrPenalty = Math.mulDiv(amount, _feeBP(stakeTs), BASIS_POINTS, Math.Rounding.Ceil);
            if (feeOrPenalty > 0) unclaimedFeesB += feeOrPenalty;
        }

        uint256 net = amount - feeOrPenalty;

        userInfo.rewardPaid = poolInfo.accRewardPerToken;

        _requirePrincipalCoverageB(poolInfo.totalStaked);

        userInfo.staked -= amount;
        poolInfo.totalStaked -= amount;

        if (userInfo.staked == 0) {
            unlockTimeB[msg.sender] = 0;
            stakeTimestampB[msg.sender] = 0;
        }

        // 零额跳过转账：极小额提现时 fee == amount 导致 net == 0，无需调用 _transferGross
        if (net > 0) {
            _transferGross(rewardTokenB, msg.sender, net);
        }

        _requirePrincipalCoverageB(poolInfo.totalStaked);

        _assertInvariantB();

        emit Withdrawn(msg.sender, Pool.B, amount, feeOrPenalty, isEarly);
    }

    function _requirePrincipalCoverageB(uint256 required) internal view {
        uint256 balance = rewardTokenB.balanceOf(address(this));
        if (balance < required) revert PrincipalDeficit(Pool.B, balance, required);
    }

    function _feeBP(uint256 stakeTs) internal view returns (uint256) {
        uint256 holding = block.timestamp - stakeTs;
        if (holding < FEE_TIER_1) return withdrawFeeBP;
        if (holding < FEE_TIER_2) return midTermFeeBP;
        return 0;
    }

    function _forfeitRewards(Pool pool, address user) internal {
        UserInfo storage userInfo = pool == Pool.A ? userInfoA[user] : userInfoB[user];
        uint256 forfeited = userInfo.rewards;
        if (forfeited == 0) return;

        PoolInfo storage poolInfo = _pool(pool);
        if (poolInfo.totalPending < forfeited) revert InsufficientPending();
        if (poolInfo.bookedUserRewards < forfeited) revert InsufficientBooked();

        uint256 requiredTokenB = _tokenBRequired();
        uint256 actualTokenB = _tokenBActual();

        uint256 physicalDeficit = requiredTokenB > actualTokenB ? requiredTokenB - actualTokenB : 0;
        uint256 debtCancelled = Math.min(forfeited, poolInfo.badDebt);
        uint256 released = forfeited - debtCancelled;
        uint256 lossAbsorbed = Math.min(released, physicalDeficit);
        uint256 budgetReturned = released - lossAbsorbed;

        userInfo.rewards = 0;
        poolInfo.totalPending -= forfeited;
        poolInfo.bookedUserRewards -= forfeited;
        poolInfo.badDebt -= debtCancelled;

        if (budgetReturned > 0) {
            poolB.availableRewards += budgetReturned;
        }

        emit RewardForfeited(user, pool, forfeited, debtCancelled, lossAbsorbed, budgetReturned);
    }

    function _claim(Pool pool) internal {
        _requireClaimableState();
        _requireCooldown();

        _updateGlobalA();
        _updateGlobalB();
        _settleUser(pool, msg.sender);

        PoolInfo storage pInfo = _pool(pool);
        UserInfo storage uInfo = pool == Pool.A ? userInfoA[msg.sender] : userInfoB[msg.sender];
        if (poolA.badDebt != 0 || poolB.badDebt != 0) revert BadDebtExists();

        uint256 reward = uInfo.rewards;
        if (reward == 0) revert NothingToClaim();
        if (!shutdownMode && reward < minClaimAmount) revert BelowMinClaim();

        if (pInfo.totalPending < reward) revert InsufficientPending();
        if (pInfo.bookedUserRewards < reward) revert InsufficientBooked();

        uInfo.rewards = 0;
        pInfo.totalPending -= reward;
        pInfo.bookedUserRewards -= reward;
        lastClaimTime[msg.sender] = block.timestamp;

        _transferGross(rewardTokenB, msg.sender, reward);

        _assertInvariantB();

        uint256 paidA = pool == Pool.A ? reward : 0;
        uint256 paidB = pool == Pool.B ? reward : 0;
        emit Claimed(msg.sender, paidA, paidB, block.timestamp);
    }

    function claimA() external onlyDelegateCall {
        _claim(Pool.A);
    }

    function claimB() external onlyDelegateCall {
        _claim(Pool.B);
    }

    function _requireClaimableState() internal view {
        if (emergencyMode && !shutdownMode) revert EmergencyStatus();
        if (!shutdownMode && paused()) revert PausedStatus();
    }

    function _requireCooldown() internal view {
        uint256 last = lastClaimTime[msg.sender];
        if (last != 0 && block.timestamp < last + CLAIM_COOLDOWN) {
            revert ClaimCooldownActive(last + CLAIM_COOLDOWN);
        }
    }

    function forceClaimAll() external onlyDelegateCall {
        _requireClaimableState();
        _requireCooldown();

        _updateGlobalA();
        _updateGlobalB();

        _settleUserA(msg.sender);
        _settleUserB(msg.sender);

        if (poolA.totalPending < poolA.badDebt || poolB.totalPending < poolB.badDebt) {
            revert DebtExceedsPending();
        }

        uint256 rA = userInfoA[msg.sender].rewards;
        uint256 rB = userInfoB[msg.sender].rewards;
        if (rA + rB == 0) revert NothingToClaim();

        uint256 payA;
        uint256 payB;
        uint256 paid;

        uint256 reserved = poolB.totalStaked + unclaimedFeesB + poolA.availableRewards + poolB.availableRewards;
        uint256 balanceB = rewardTokenB.balanceOf(address(this));

        uint256 liquid = balanceB > reserved ? balanceB - reserved : 0;

        if (!shutdownMode && poolA.badDebt == 0 && poolB.badDebt == 0) {
            if (rA > 0 && rA < minClaimAmount) revert BelowMinClaim();
            if (rB > 0 && rB < minClaimAmount) revert BelowMinClaim();
            if (poolA.totalPending < rA || poolB.totalPending < rB) revert InsufficientPending();
            if (liquid < rA + rB) revert InsufficientLiquidity();
            payA = rA;
            payB = rB;
        } else {
            uint256 eligibleA = Math.min(rA, poolA.totalPending - poolA.badDebt);
            uint256 eligibleB = Math.min(rB, poolB.totalPending - poolB.badDebt);
            payA = Math.min(eligibleA, liquid);
            payB = Math.min(eligibleB, liquid - payA);
        }

        paid = payA + payB;
        if (paid == 0) revert NoPayableLiquidity();

        // 防御性检查：账本异常时 booked 可能小于 pay，避免 Panic(0x11)
        if (poolA.bookedUserRewards < payA || poolB.bookedUserRewards < payB) {
            revert InsufficientBooked();
        }

        userInfoA[msg.sender].rewards -= payA;
        userInfoB[msg.sender].rewards -= payB;
        poolA.totalPending -= payA;
        poolA.bookedUserRewards -= payA;
        poolB.totalPending -= payB;
        poolB.bookedUserRewards -= payB;
        lastClaimTime[msg.sender] = block.timestamp;

        _transferGross(rewardTokenB, msg.sender, paid);

        if (!shutdownMode && poolA.badDebt == 0 && poolB.badDebt == 0) {
            _assertInvariantB();
        } else {
            if (poolA.bookedUserRewards > poolA.totalPending || poolB.bookedUserRewards > poolB.totalPending) {
                revert BookedRewardsExceedPending();
            }
            if (poolA.badDebt > poolA.totalPending || poolB.badDebt > poolB.totalPending) {
                revert DebtExceedsPending();
            }
        }

        emit ForceClaimedAll(
            msg.sender, payA, payB, userInfoA[msg.sender].rewards, userInfoB[msg.sender].rewards, block.timestamp
        );
    }

    function emergencyWithdrawA() external onlyDelegateCall {
        if (!emergencyMode || shutdownMode) revert WrongState();
        _updateGlobalA();
        _settleUserA(msg.sender);
        _updateGlobalB();
        uint256 principal = userInfoA[msg.sender].staked;
        if (principal == 0) revert NoStake();

        uint256 balance = poolA.stakingToken.balanceOf(address(this));
        if (balance < poolA.totalStaked) {
            revert PrincipalDeficit(Pool.A, balance, poolA.totalStaked);
        }

        uint256 forfeited = userInfoA[msg.sender].rewards;

        _forfeitRewards(Pool.A, msg.sender);

        userInfoA[msg.sender].staked = 0;
        poolA.totalStaked -= principal;

        _transferGross(poolA.stakingToken, msg.sender, principal);

        _assertLedgerConsistency();

        uint256 afterBalance = poolA.stakingToken.balanceOf(address(this));
        if (afterBalance < poolA.totalStaked) {
            revert PrincipalDeficit(Pool.A, afterBalance, poolA.totalStaked);
        }

        emit EmergencyWithdrawn(msg.sender, Pool.A, principal, forfeited, block.timestamp);
    }

    function emergencyWithdrawB() external onlyDelegateCall {
        if (!emergencyMode || shutdownMode) revert WrongState();

        _updateGlobalB();
        _settleUserB(msg.sender);

        uint256 principal = userInfoB[msg.sender].staked;
        if (principal == 0) revert NoStake();

        uint256 beforeBalance = rewardTokenB.balanceOf(address(this));
        if (beforeBalance < poolB.totalStaked) {
            revert PrincipalDeficit(Pool.B, beforeBalance, poolB.totalStaked);
        }

        uint256 forfeited = userInfoB[msg.sender].rewards;
        _forfeitRewards(Pool.B, msg.sender);

        userInfoB[msg.sender].staked = 0;
        poolB.totalStaked -= principal;

        unlockTimeB[msg.sender] = 0;
        stakeTimestampB[msg.sender] = 0;

        _transferGross(rewardTokenB, msg.sender, principal);

        _assertLedgerConsistency();

        uint256 afterBalance = rewardTokenB.balanceOf(address(this));
        if (afterBalance < poolB.totalStaked) {
            revert PrincipalDeficit(Pool.B, afterBalance, poolB.totalStaked);
        }

        emit EmergencyWithdrawn(msg.sender, Pool.B, principal, forfeited, block.timestamp);
    }

    function compoundB() external onlyDelegateCall {
        if (paused() || emergencyMode || shutdownMode) revert WrongState();
        _requireCooldown();

        _updateGlobalA();
        _updateGlobalB();

        if (poolA.badDebt != 0 || poolB.badDebt != 0) revert BadDebtExists();

        _settleUserA(msg.sender);
        _settleUserB(msg.sender);

        uint256 rA = userInfoA[msg.sender].rewards;
        uint256 rB = userInfoB[msg.sender].rewards;
        if (rA + rB == 0) revert NothingToCompound();

        if (poolB.totalStaked > MAX_REWARD_SHARES_B) revert RewardShareLimit();
        if (rA + rB > MAX_REWARD_SHARES_B - poolB.totalStaked) revert RewardShareLimit();
        if (poolB.maxTVLCap != 0 && rA + rB + poolB.totalStaked > poolB.maxTVLCap) revert CapExceeded();

        if (poolA.totalPending < rA || poolB.totalPending < rB) {
            revert InsufficientPending();
        }

        if (poolA.bookedUserRewards < rA || poolB.bookedUserRewards < rB) {
            revert InsufficientBooked();
        }

        userInfoA[msg.sender].rewards = 0;
        userInfoB[msg.sender].rewards = 0;

        poolA.totalPending -= rA;
        poolB.totalPending -= rB;
        poolA.bookedUserRewards -= rA;
        poolB.bookedUserRewards -= rB;

        uint256 oldStaked = userInfoB[msg.sender].staked;
        uint256 oldTs = stakeTimestampB[msg.sender];

        poolB.totalStaked += rA + rB;
        userInfoB[msg.sender].staked += rA + rB;

        unlockTimeB[msg.sender] = _updateRollingLock(unlockTimeB[msg.sender], lockDuration);

        stakeTimestampB[msg.sender] = _updateWADP(oldStaked, oldTs, rA + rB);

        lastClaimTime[msg.sender] = block.timestamp;

        _assertInvariantB();

        emit Compounded(msg.sender, rA, rB, userInfoB[msg.sender].staked, unlockTimeB[msg.sender]);
    }
}
