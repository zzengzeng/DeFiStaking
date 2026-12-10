// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

import {IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {Address} from "@openzeppelin/contracts/utils/Address.sol";

import {DualPoolRoles} from "./DualPoolRoles.sol";
import {Pool, PoolInfo} from "../StakeTypes.sol";

import {IDualPoolAdminModule} from "../interfaces/IDualPoolAdminModule.sol";
import {IDualPoolUserModule} from "../interfaces/IDualPoolUserModule.sol";

contract DualPoolStaking is DualPoolRoles {
    using Address for address;
    using SafeERC20 for IERC20;

    error SameToken();
    error NotAContract();
    error InvalidTokenDecimals();
    error CapZero();
    error UnpauseCooldownTooShort();
    error UnpauseCooldownTooLong();
    error RepauseCooldownActive(uint256 availableAt);

    /// @notice UNPAUSE_COOLDOWN 构造参数下限（PRD §3.1）
    uint256 public constant MIN_UNPAUSE_COOLDOWN = 1 hours;
    /// @notice 解除暂停所需的最短等待时间（immutable，仅 Core 使用；模块不应读取）
    uint256 public immutable UNPAUSE_COOLDOWN;
    error RateTooSmall();

    error ModuleNotSet();
    error ModuleNotContract();

    error ContractPaused();
    error AlreadyEmergencyMode();

    event AdminModuleUpdated(address indexed oldAdminModule, address indexed newAdminModule, uint256 currentTime);
    event UserModuleUpdated(address indexed oldUserModule, address indexed newUserModule, uint256 currentTime);
    event EmergencyModeActivated(address indexed sender, uint256 currentTime);
    event RewardsFunded(
        Pool indexed pool, address indexed sender, uint256 amount, uint256 received, uint256 currentTime
    );

    constructor(address _tokenA, address _tokenB, uint256 _cap, uint256 unpause_cooldown) {
        if (_tokenA == address(0) || _tokenB == address(0)) revert ZeroAddress();
        if (_tokenA == _tokenB) revert SameToken();
        if (_tokenA.code.length == 0 || _tokenB.code.length == 0) revert NotAContract();
        if (IERC20Metadata(_tokenB).decimals() != 18) revert InvalidTokenDecimals();
        if (_cap == 0) revert CapZero();
        if (unpause_cooldown < MIN_UNPAUSE_COOLDOWN) revert UnpauseCooldownTooShort();
        if (unpause_cooldown >= MAX_PAUSE_DURATION) revert UnpauseCooldownTooLong();

        poolA.stakingToken = IERC20(_tokenA);
        poolB.stakingToken = IERC20(_tokenB);
        rewardTokenB = IERC20(_tokenB);

        maxTotalSupplyBForRewardRateCap = _cap;
        uint256 rate = Math.mulDiv(_cap, MAX_APR_BP, BASIS_POINTS * SECONDS_PER_YEAR);
        if (rate == 0) revert RateTooSmall();
        maxRewardRateA = rate;
        maxRewardRateB = rate;

        UNPAUSE_COOLDOWN = unpause_cooldown;

        lockDuration = 7 days;
        penaltyFeeBP = 1000;
        withdrawFeeBP = 100;
        midTermFeeBP = 50;
        minEarlyExitAmountB = 10;
        maxTransferFeeBP = 1000;

        _grantRole(DEFAULT_ADMIN_ROLE, msg.sender);
    }

    function _delegateTo(address module, bytes memory data) internal {
        if (module == address(0)) revert ModuleNotSet();
        if (module.code.length == 0) revert ModuleNotContract();
        module.functionDelegateCall(data);
    }

    function setAdminModule(address newModule) external onlyRole(DEFAULT_ADMIN_ROLE) nonReentrant {
        if (newModule == address(0)) revert ModuleNotSet();
        if (newModule.code.length == 0) revert ModuleNotContract();
        address old = adminModule;
        adminModule = newModule;
        emit AdminModuleUpdated(old, newModule, block.timestamp);
    }

    function setUserModule(address newModule) external onlyRole(DEFAULT_ADMIN_ROLE) nonReentrant {
        if (newModule == address(0)) revert ModuleNotSet();
        if (newModule.code.length == 0) revert ModuleNotContract();
        address old = userModule;
        userModule = newModule;
        emit UserModuleUpdated(old, newModule, block.timestamp);
    }

    function setLockDuration(uint256 newLockDuration) external onlyRole(ADMIN_ROLE) nonReentrant {
        _delegateTo(adminModule, abi.encodeCall(IDualPoolAdminModule.setLockDuration, (newLockDuration)));
    }

    function setFeeRecipient(address newFeeRecipient) external onlyRole(ADMIN_ROLE) nonReentrant {
        _delegateTo(adminModule, abi.encodeCall(IDualPoolAdminModule.setFeeRecipient, (newFeeRecipient)));
    }

    function setMaxTransferFeeBP(uint256 newMaxTransferFeeBP) external onlyRole(ADMIN_ROLE) nonReentrant {
        _delegateTo(adminModule, abi.encodeCall(IDualPoolAdminModule.setMaxTransferFeeBP, (newMaxTransferFeeBP)));
    }

    function setMinClaimAmount(uint256 newMinClaimAmount) external onlyRole(ADMIN_ROLE) nonReentrant {
        _delegateTo(adminModule, abi.encodeCall(IDualPoolAdminModule.setMinClaimAmount, (newMinClaimAmount)));
    }

    function setMaxTVLCap(Pool pool, uint256 newMaxTVLCap) external onlyRole(ADMIN_ROLE) nonReentrant {
        _delegateTo(adminModule, abi.encodeCall(IDualPoolAdminModule.setMaxTVLCap, (pool, newMaxTVLCap)));
    }

    function setMinStakeAmount(Pool pool, uint256 newMinStakeAmount) external onlyRole(ADMIN_ROLE) nonReentrant {
        _delegateTo(adminModule, abi.encodeCall(IDualPoolAdminModule.setMinStakeAmount, (pool, newMinStakeAmount)));
    }

    function setRewardDuration(Pool pool, uint256 newRewardDuration) external onlyRole(ADMIN_ROLE) nonReentrant {
        _delegateTo(adminModule, abi.encodeCall(IDualPoolAdminModule.setRewardDuration, (pool, newRewardDuration)));
    }

    function setFees(uint256 penaltyBP, uint256 withdrawBP, uint256 midTermBP)
        external
        onlyRole(ADMIN_ROLE)
        nonReentrant
    {
        _delegateTo(adminModule, abi.encodeCall(IDualPoolAdminModule.setFees, (penaltyBP, withdrawBP, midTermBP)));
    }

    function setMinEarlyExitAmountB(uint256 newMinEarlyExitAmountB) external onlyRole(ADMIN_ROLE) nonReentrant {
        _delegateTo(adminModule, abi.encodeCall(IDualPoolAdminModule.setMinEarlyExitAmountB, (newMinEarlyExitAmountB)));
    }

    function getPool(Pool pool) external view returns (PoolInfo memory) {
        return pool == Pool.A ? poolA : poolB;
    }

    function pause() external onlyRole(OPERATOR_ROLE) nonReentrant {
        if (emergencyMode || shutdownMode) revert WrongState();
        if (paused()) revert ContractPaused();
        if (lastUnpauseTime != 0 && block.timestamp < lastUnpauseTime + REPAUSE_COOLDOWN) {
            revert RepauseCooldownActive(lastUnpauseTime + REPAUSE_COOLDOWN);
        }

        _pause();

        pausedAt = block.timestamp;
        unpauseAt = block.timestamp + UNPAUSE_COOLDOWN;
    }

    function unpause() external onlyRole(ADMIN_ROLE) nonReentrant {
        if (!paused() || emergencyMode || shutdownMode) revert WrongState();
        if (block.timestamp < unpauseAt) revert UnpauseCooldownActive(unpauseAt);
        if (pausedAt == 0) revert WrongState();

        uint256 frozenAt = pausedAt;
        uint256 delta = block.timestamp - frozenAt;

        _updateGlobalA();
        _updateGlobalB();

        _restorePoolClock(poolA, frozenAt, delta);
        _restorePoolClock(poolB, frozenAt, delta);

        pausedAt = 0;
        unpauseAt = 0;
        lastUnpauseTime = block.timestamp;
        _unpause();

        emit UnpausedAt(msg.sender, frozenAt, delta, block.timestamp);
    }

    function _restorePoolClock(PoolInfo storage p, uint256 frozenAt, uint256 delta) internal {
        if (p.periodFinish > frozenAt) {
            if (p.lastUpdateTime != frozenAt) revert CatchUpIncomplete();
            p.periodFinish += delta;
            p.lastUpdateTime += delta;
        } else {
            if (p.lastUpdateTime != p.periodFinish) revert WrongState();
        }
    }

    function enableEmergencyMode() external onlyRole(OPERATOR_ROLE) nonReentrant {
        if (emergencyMode) revert AlreadyEmergencyMode();
        if (shutdownMode) revert WrongState();

        if (!paused()) {
            _pause();
            pausedAt = block.timestamp;
        }

        emergencyMode = true;
        terminalRewardTime = pausedAt;
        emergencyAt = block.timestamp;

        emit EmergencyModeActivated(msg.sender, block.timestamp);
    }

    /// @notice 紧急状态超过 EMERGENCY_MAX_DURATION 后，任何人可将协议推进到停机。
    ///         终局奖励时间已在进入紧急模式时冻结为 pausedAt，无需调用者传参。
    function timeoutShutdown() external nonReentrant {
        _delegateTo(adminModule, abi.encodeCall(IDualPoolAdminModule.timeoutShutdown, ()));
    }

    function fundRewards(Pool pool, uint256 amount) external onlyRole(OPERATOR_ROLE) nonReentrant {
        if (paused() || emergencyMode || shutdownMode) revert WrongState();
        if (amount == 0) revert ZeroAmount();

        _updateGlobal(pool);

        uint256 received = _transferInMeasured(rewardTokenB, msg.sender, amount);

        PoolInfo storage p = _pool(pool);
        uint256 old = p.availableRewards;
        p.availableRewards = old + received;

        _assertInvariantB();

        emit RewardsFunded(pool, msg.sender, amount, received, block.timestamp);
    }

    function crankCatchUpPool(Pool pool) external nonReentrant {
        _advanceGlobal(pool, false);

        PoolInfo storage p = _pool(pool);
        uint256 target = Math.min(_effectiveTime(), p.periodFinish);

        emit PoolCatchUpCranked(pool, p.lastUpdateTime, p.lastUpdateTime >= target, block.timestamp);
    }

    function scheduleRewards(Pool pool, uint256 duration) external onlyRole(ADMIN_ROLE) nonReentrant {
        _delegateTo(adminModule, abi.encodeCall(IDualPoolAdminModule.scheduleRewards, (pool, duration)));
    }

    function activateShutdown() external onlyRole(ADMIN_ROLE) nonReentrant {
        _delegateTo(adminModule, abi.encodeCall(IDualPoolAdminModule.activateShutdown, ()));
    }

    function claimFees() external onlyRole(ADMIN_ROLE) nonReentrant {
        _delegateTo(adminModule, abi.encodeCall(IDualPoolAdminModule.claimFees, ()));
    }

    function rebalanceBudgets(Pool from, Pool to, uint256 amt) external onlyRole(ADMIN_ROLE) nonReentrant {
        _delegateTo(adminModule, abi.encodeCall(IDualPoolAdminModule.rebalanceBudgets, (from, to, amt)));
    }

    function cancelRewardSchedule(Pool pool) external onlyRole(ADMIN_ROLE) nonReentrant {
        _delegateTo(adminModule, abi.encodeCall(IDualPoolAdminModule.cancelRewardSchedule, (pool)));
    }

    function recoverToken(IERC20 token, address to, uint256 amount) external onlyRole(ADMIN_ROLE) nonReentrant {
        _delegateTo(adminModule, abi.encodeCall(IDualPoolAdminModule.recoverToken, (token, to, amount)));
    }

    function resolveBadDebt(address payer, uint256 amount) external onlyRole(ADMIN_ROLE) nonReentrant {
        _delegateTo(adminModule, abi.encodeCall(IDualPoolAdminModule.resolveBadDebt, (payer, amount)));
    }

    function reanchorRewards(Pool pool) external onlyRole(ADMIN_ROLE) nonReentrant {
        _delegateTo(adminModule, abi.encodeCall(IDualPoolAdminModule.reanchorRewards, (pool)));
    }

    function forceShutdownFinalize() external onlyRole(ADMIN_ROLE) nonReentrant {
        _delegateTo(adminModule, abi.encodeCall(IDualPoolAdminModule.forceShutdownFinalize, ()));
    }

    function stakeA(uint256 amount) external nonReentrant {
        _delegateTo(userModule, abi.encodeCall(IDualPoolUserModule.stakeA, (amount)));
    }

    function stakeB(uint256 amount) external nonReentrant {
        _delegateTo(userModule, abi.encodeCall(IDualPoolUserModule.stakeB, (amount)));
    }

    function withdrawA(uint256 amount) external nonReentrant {
        _delegateTo(userModule, abi.encodeCall(IDualPoolUserModule.withdrawA, (amount)));
    }

    function emergencyWithdrawA() external nonReentrant {
        _delegateTo(userModule, abi.encodeCall(IDualPoolUserModule.emergencyWithdrawA, ()));
    }

    function emergencyWithdrawB() external nonReentrant {
        _delegateTo(userModule, abi.encodeCall(IDualPoolUserModule.emergencyWithdrawB, ()));
    }

    function withdrawB(uint256 amount) external nonReentrant {
        _delegateTo(userModule, abi.encodeCall(IDualPoolUserModule.withdrawB, (amount)));
    }

    function claimA() external nonReentrant {
        _delegateTo(userModule, abi.encodeCall(IDualPoolUserModule.claimA, ()));
    }

    function claimB() external nonReentrant {
        _delegateTo(userModule, abi.encodeCall(IDualPoolUserModule.claimB, ()));
    }

    function forceClaimAll() external nonReentrant {
        _delegateTo(userModule, abi.encodeCall(IDualPoolUserModule.forceClaimAll, ()));
    }

    function compoundB() external nonReentrant {
        _delegateTo(userModule, abi.encodeCall(IDualPoolUserModule.compoundB, ()));
    }
}
