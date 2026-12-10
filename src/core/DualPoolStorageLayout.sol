// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

import {Pool, PoolInfo, UserInfo} from "../StakeTypes.sol";

abstract contract DualPoolStorageLayout {
    uint256 public constant MAX_APR_BP = 20000;
    uint256 public constant SECONDS_PER_YEAR = 31536000;
    uint256 public constant BASIS_POINTS = 10000;
    bytes32 public constant ADMIN_ROLE = keccak256("ADMIN_ROLE");
    bytes32 public constant OPERATOR_ROLE = keccak256("OPERATOR_ROLE");
    uint256 public constant MAX_LOCK_DURATION = 90 days;
    uint256 public constant DEFAULT_LOCK_DURATION = 7 days;
    uint256 public constant MAX_MIN_CLAIM_AMOUNT = 1e17;
    uint256 public constant MIN_REWARD_DURATION = 1 days;
    uint256 public constant MAX_REWARD_DURATION = 365 days;
    uint256 public constant MAX_EARLY_EXIT_PENALTY_BP = 2000;
    uint256 public constant MAX_WITHDRAW_BP = 500;
    uint256 public constant MAX_MIDTERM_BP = 500;
    uint256 public constant REWARD_PRECISION = 1e45;
    uint256 public constant MAX_DELTA_TIME = 30 days;
    uint256 public constant MAX_CATCHUP_ITERATIONS = 50;
    uint256 public constant MAX_REWARD_SHARES_A = 1e45;
    uint256 public constant MAX_REWARD_SHARES_B = 1e45;
    uint256 public constant CLAIM_COOLDOWN = 24 hours;
    uint256 public constant FEE_TIER_1 = 90 days;
    uint256 public constant FEE_TIER_2 = 180 days;
    uint256 public constant SHUTDOWN_GRACE_PERIOD = 365 days;
    uint256 public constant SHUTDOWN_DEADLOCK_BYPASS = 1095 days;
    uint256 public constant EMERGENCY_MAX_DURATION = 7 days; // 紧急状态最长持续时间，超时任何人可推进停机
    uint256 public constant MAX_PAUSE_DURATION = 72 hours; // 暂停最长持续时间，超时后本金可退出
    uint256 public constant REPAUSE_COOLDOWN = 48 hours; // 解除暂停后再次暂停的冷却期

    uint256 public maxTotalSupplyBForRewardRateCap;
    uint256 public maxRewardRateA;
    uint256 public maxRewardRateB;
    uint256 public lockDuration;
    uint256 public penaltyFeeBP;
    uint256 public withdrawFeeBP;
    uint256 public midTermFeeBP;
    uint256 public minEarlyExitAmountB;
    uint256 public maxTransferFeeBP;
    uint256 public minClaimAmount;
    address public feeRecipient;

    PoolInfo internal poolA;
    PoolInfo internal poolB;
    IERC20 public rewardTokenB;

    mapping(address => UserInfo) public userInfoA;
    mapping(address => UserInfo) public userInfoB;
    mapping(address => uint256) public unlockTimeB;
    mapping(address => uint256) public stakeTimestampB;
    mapping(address => uint256) public lastClaimTime;

    uint256 public unclaimedFeesB;

    bool public emergencyMode;
    bool public shutdownMode;
    uint256 public pausedAt;
    uint256 public unpauseAt;
    uint256 public shutdownAt;
    bool public shutdownFinalized;
    uint256 public terminalRewardTime;
    uint256 public writtenOffB;
    // 暂停再触发冷却相关（#2）
    uint256 public lastUnpauseTime;
    // 紧急状态超时触发停机（#3）
    uint256 public emergencyAt;

    error ZeroAddress();
    error InvalidLockDuration();
    error InvalidFeeRecipient();
    error InvalidMaxTransferFeeBP();
    error InvalidMinClaimAmount();
    error InvalidRewardDuration();
    error InvalidPenaltyFee();
    error InvalidWithdrawFee();
    error InvalidMidTermFee();

    event LockDurationUpdated(uint256 oldLockDuration, uint256 newLockDuration, uint256 currentTime);
    event FeeRecipientUpdated(address indexed oldAddr, address indexed newAddr, uint256 currentTime);
    event MaxTransferFeeBPUpdated(uint256 oldMaxTransferFeeBP, uint256 newMaxTransferFeeBP, uint256 currentTime);
    event MinClaimAmountUpdated(uint256 oldMinClaimAmount, uint256 newMinClaimAmount, uint256 currentTime);
    event MaxTVLCapUpdated(Pool indexed pool, uint256 oldCap, uint256 newCap, uint256 currentTime);
    event MinStakeAmountUpdated(Pool indexed pool, uint256 oldAmount, uint256 newAmount, uint256 currentTime);
    event RewardDurationUpdated(
        Pool indexed pool, uint256 oldRewardDuration, uint256 newRewardDuration, uint256 currentTime
    );
    event FeesUpdated(uint256 penaltyBP, uint256 withdrawBP, uint256 midTermBP, uint256 currentTime);
    event MinEarlyExitAmountBUpdated(uint256 oldEarlyExitAmount, uint256 newEarlyExitAmount, uint256 currentTime);

    error VaultDebitMismatch(uint256 expected, uint256 actual);
    error InvalidNetReceived(uint256 gross, uint256 net);
}
