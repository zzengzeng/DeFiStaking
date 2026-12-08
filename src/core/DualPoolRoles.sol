// SPDX-License-Identifier:MIT
pragma solidity ^0.8.20;
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {DualPoolBase} from "./DualPoolBase.sol";

/// @dev 仅含角色逻辑，禁止声明线性状态（见 DualPoolBase 存储规则）。
abstract contract DualPoolRoles is DualPoolBase {
    error SelfTransferForbidden();
    error NotCurrentAdmin(address account);

    event AdminUpdated(address indexed oldAdmin, address indexed newAdmin);

    event SuperAdminTransferred(address indexed oldSuperAdmin, address indexed newSuperAdmin, uint256 currentTime);

    constructor() Ownable(msg.sender) {}

    function setAdmin(address newAdmin, bool enabled) external onlyRole(DEFAULT_ADMIN_ROLE) nonReentrant {
        if (newAdmin == address(0)) revert ZeroAddress();
        address oldAdmin = currentAdmin;
        if (enabled) {
            if (oldAdmin == newAdmin) return;
            // 替换式授予：新持有者生效的同时撤销旧持有者，保证 ADMIN_ROLE 始终至多一个地址
            if (oldAdmin != address(0)) _revokeRole(ADMIN_ROLE, oldAdmin);
            _grantRole(ADMIN_ROLE, newAdmin);
            currentAdmin = newAdmin;
        } else {
            if (oldAdmin != newAdmin) revert NotCurrentAdmin(newAdmin);
            _revokeRole(ADMIN_ROLE, newAdmin);
            currentAdmin = address(0);
        }
        emit AdminUpdated(oldAdmin, currentAdmin);
    }

    function setOperator(address newOperator, bool enabled) external onlyRole(DEFAULT_ADMIN_ROLE) nonReentrant {
        if (newOperator == address(0)) revert ZeroAddress();
        if (enabled) _grantRole(OPERATOR_ROLE, newOperator);
        else _revokeRole(OPERATOR_ROLE, newOperator);
    }

    function transferSuperAdmin(address newSuperAdmin) external onlyRole(DEFAULT_ADMIN_ROLE) nonReentrant {
        if (newSuperAdmin == address(0)) revert ZeroAddress();
        if (newSuperAdmin == msg.sender) revert SelfTransferForbidden();
        address oldSuperAdmin = msg.sender;
        _grantRole(DEFAULT_ADMIN_ROLE, newSuperAdmin);
        _revokeRole(DEFAULT_ADMIN_ROLE, oldSuperAdmin);
        _transferOwnership(newSuperAdmin);
        emit SuperAdminTransferred(oldSuperAdmin, newSuperAdmin, block.timestamp);
    }

    function transferOwnership(address newOwner) public virtual override onlyRole(DEFAULT_ADMIN_ROLE) nonReentrant {
        if (newOwner == address(0)) revert ZeroAddress();
        _transferOwnership(newOwner);
    }
}
