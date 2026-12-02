// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {Pool} from "../StakeTypes.sol";

interface IDualPoolStakingAdmin {
    function core() external view returns (address);
    function timelockGovernance() external view returns (address);
    function timelockSuper() external view returns (address);

    function scheduleRewards(Pool pool, uint256 duration) external;
    function cancelRewardSchedule(Pool pool) external;
    function recoverToken(IERC20 token, address to, uint256 amount) external;
    function rebalanceBudgets(Pool from, Pool to, uint256 amount) external;
    function claimFees() external;
    function unpause() external;
    function activateShutdown() external;

    function setFees(uint256 penaltyBP, uint256 withdrawBP, uint256 midTermBP) external;
    function setLockDuration(uint256 newLockDuration) external;
    function setFeeRecipient(address newFeeRecipient) external;
    function setMaxTransferFeeBP(uint256 newMaxTransferFeeBP) external;
    function setMinClaimAmount(uint256 newMinClaimAmount) external;
    function setMaxTVLCap(Pool pool, uint256 newMaxTVLCap) external;
    function setMinStakeAmount(Pool pool, uint256 newMinStakeAmount) external;
    function setRewardDuration(Pool pool, uint256 newRewardDuration) external;
    function setMinEarlyExitAmountB(uint256 newMinEarlyExitAmountB) external;

    function resolveBadDebt(uint256 amount) external;
    function reanchorRewards(Pool pool) external;
    function forceShutdownFinalize() external;

    function setUserModule(address newModule) external;
    function setAdminModule(address newModule) external;
    function setAdmin(address newAdmin, bool enabled) external;
    function setOperator(address newOperator, bool enabled) external;
    function transferSuperAdmin(address newSuperAdmin) external;

    event FacadeDeployed(address indexed core, address indexed timelockGovernance, address indexed timelockSuper);
    event FacadeExecuted(bytes4 indexed selector, address indexed timelock, uint256 currentTime);
}
