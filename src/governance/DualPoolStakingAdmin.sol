// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

import {IDualPoolStakingAdmin} from "../interfaces/IDualPoolStakingAdmin.sol";
import {DualPoolStaking} from "../core/DualPoolStaking.sol";
import {Pool} from "../StakeTypes.sol";

contract DualPoolStakingAdmin is IDualPoolStakingAdmin {
    address public immutable core;
    address public immutable timelockGovernance;
    address public immutable timelockSuper;

    error NotGovernanceTimelock();
    error NotSuperTimelock();
    error ZeroAddress();
    error SameAddress();
    error NotAContract();

    modifier onlyGovernanceTimelock() {
        if (msg.sender != timelockGovernance) revert NotGovernanceTimelock();
        _;
    }

    modifier onlySuperTimelock() {
        if (msg.sender != timelockSuper) revert NotSuperTimelock();
        _;
    }

    constructor(address _core, address _gov, address _super) {
        if (_core == address(0) || _gov == address(0) || _super == address(0)) revert ZeroAddress();
        if (_gov == _super) revert SameAddress();
        if (_core.code.length == 0 || _gov.code.length == 0 || _super.code.length == 0) revert NotAContract();

        core = _core;
        timelockGovernance = _gov;
        timelockSuper = _super;

        emit FacadeDeployed(_core, _gov, _super);
    }

    function _emitFacadeExecuted(bytes4 selector) internal {
        emit FacadeExecuted(selector, msg.sender, block.timestamp);
    }

    function scheduleRewards(Pool pool, uint256 duration) external onlyGovernanceTimelock {
        _emitFacadeExecuted(IDualPoolStakingAdmin.scheduleRewards.selector);
        DualPoolStaking(core).scheduleRewards(pool, duration);
    }

    function cancelRewardSchedule(Pool pool) external onlyGovernanceTimelock {
        _emitFacadeExecuted(IDualPoolStakingAdmin.cancelRewardSchedule.selector);
        DualPoolStaking(core).cancelRewardSchedule(pool);
    }

    function recoverToken(IERC20 token, address to, uint256 amount) external onlyGovernanceTimelock {
        _emitFacadeExecuted(IDualPoolStakingAdmin.recoverToken.selector);
        DualPoolStaking(core).recoverToken(token, to, amount);
    }

    function rebalanceBudgets(Pool from, Pool to, uint256 amt) external onlyGovernanceTimelock {
        _emitFacadeExecuted(IDualPoolStakingAdmin.rebalanceBudgets.selector);
        DualPoolStaking(core).rebalanceBudgets(from, to, amt);
    }

    function claimFees() external onlyGovernanceTimelock {
        _emitFacadeExecuted(IDualPoolStakingAdmin.claimFees.selector);
        DualPoolStaking(core).claimFees();
    }

    function unpause() external onlyGovernanceTimelock {
        _emitFacadeExecuted(IDualPoolStakingAdmin.unpause.selector);
        DualPoolStaking(core).unpause();
    }

    function activateShutdown() external onlyGovernanceTimelock {
        _emitFacadeExecuted(IDualPoolStakingAdmin.activateShutdown.selector);
        DualPoolStaking(core).activateShutdown();
    }

    function resolveBadDebt(uint256 amount) external onlyGovernanceTimelock {
        _emitFacadeExecuted(IDualPoolStakingAdmin.resolveBadDebt.selector);
        DualPoolStaking(core).resolveBadDebt(timelockGovernance, amount);
    }

    function reanchorRewards(Pool pool) external onlyGovernanceTimelock {
        _emitFacadeExecuted(IDualPoolStakingAdmin.reanchorRewards.selector);
        DualPoolStaking(core).reanchorRewards(pool);
    }

    function forceShutdownFinalize() external onlyGovernanceTimelock {
        _emitFacadeExecuted(IDualPoolStakingAdmin.forceShutdownFinalize.selector);
        DualPoolStaking(core).forceShutdownFinalize();
    }

    function setFeeRecipient(address newFeeRecipient) external onlyGovernanceTimelock {
        _emitFacadeExecuted(IDualPoolStakingAdmin.setFeeRecipient.selector);
        DualPoolStaking(core).setFeeRecipient(newFeeRecipient);
    }

    function setFees(uint256 penaltyBP, uint256 withdrawBP, uint256 midTermBP) external onlyGovernanceTimelock {
        _emitFacadeExecuted(IDualPoolStakingAdmin.setFees.selector);
        DualPoolStaking(core).setFees(penaltyBP, withdrawBP, midTermBP);
    }

    function setLockDuration(uint256 newLockDuration) external onlyGovernanceTimelock {
        _emitFacadeExecuted(IDualPoolStakingAdmin.setLockDuration.selector);
        DualPoolStaking(core).setLockDuration(newLockDuration);
    }

    function setMaxTransferFeeBP(uint256 newMaxTransferFeeBP) external onlyGovernanceTimelock {
        _emitFacadeExecuted(IDualPoolStakingAdmin.setMaxTransferFeeBP.selector);
        DualPoolStaking(core).setMaxTransferFeeBP(newMaxTransferFeeBP);
    }

    function setMinClaimAmount(uint256 newMinClaimAmount) external onlyGovernanceTimelock {
        _emitFacadeExecuted(IDualPoolStakingAdmin.setMinClaimAmount.selector);
        DualPoolStaking(core).setMinClaimAmount(newMinClaimAmount);
    }

    function setMaxTVLCap(Pool pool, uint256 newMaxTVLCap) external onlyGovernanceTimelock {
        _emitFacadeExecuted(IDualPoolStakingAdmin.setMaxTVLCap.selector);
        DualPoolStaking(core).setMaxTVLCap(pool, newMaxTVLCap);
    }

    function setMinEarlyExitAmountB(uint256 newMinEarlyExitAmountB) external onlyGovernanceTimelock {
        _emitFacadeExecuted(IDualPoolStakingAdmin.setMinEarlyExitAmountB.selector);
        DualPoolStaking(core).setMinEarlyExitAmountB(newMinEarlyExitAmountB);
    }

    function setRewardDuration(Pool pool, uint256 newRewardDuration) external onlyGovernanceTimelock {
        _emitFacadeExecuted(IDualPoolStakingAdmin.setRewardDuration.selector);
        DualPoolStaking(core).setRewardDuration(pool, newRewardDuration);
    }

    function setMinStakeAmount(Pool pool, uint256 newMinStakeAmount) external onlyGovernanceTimelock {
        _emitFacadeExecuted(IDualPoolStakingAdmin.setMinStakeAmount.selector);
        DualPoolStaking(core).setMinStakeAmount(pool, newMinStakeAmount);
    }

    function setUserModule(address newModule) external onlySuperTimelock {
        _emitFacadeExecuted(IDualPoolStakingAdmin.setUserModule.selector);
        DualPoolStaking(core).setUserModule(newModule);
    }

    function setAdminModule(address newModule) external onlySuperTimelock {
        _emitFacadeExecuted(IDualPoolStakingAdmin.setAdminModule.selector);
        DualPoolStaking(core).setAdminModule(newModule);
    }

    function setAdmin(address newAdmin, bool enabled) external onlySuperTimelock {
        _emitFacadeExecuted(IDualPoolStakingAdmin.setAdmin.selector);
        DualPoolStaking(core).setAdmin(newAdmin, enabled);
    }

    function setOperator(address newOperator, bool enabled) external onlySuperTimelock {
        _emitFacadeExecuted(IDualPoolStakingAdmin.setOperator.selector);
        DualPoolStaking(core).setOperator(newOperator, enabled);
    }

    function transferSuperAdmin(address newSuperAdmin) external onlySuperTimelock {
        _emitFacadeExecuted(IDualPoolStakingAdmin.transferSuperAdmin.selector);
        DualPoolStaking(core).transferSuperAdmin(newSuperAdmin);
    }
}
