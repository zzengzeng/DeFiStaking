// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {AccessControl} from "@openzeppelin/contracts/access/AccessControl.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {DualPoolRewardEngine} from "./DualPoolRewardEngine.sol";

/// @title DualPoolBase
/// @notice 唯一的共享存储根（PRD 存储规则）。Core 与所有 delegatecall 模块都必须继承本合约，
///         从而拥有逐槽一致的线性存储布局。
/// @dev 存储规则（PRD §1.5，由 script/check-storage-layout.mjs 强制）：
///      1. Core 的全部线性状态只能在本合约及其父合约（DualPoolStorageLayout / Pausable / Ownable /
///         AccessControl / ReentrancyGuard）中声明。
///      2. DualPoolRoles、DualPoolStaking 以及任何模块禁止声明线性状态变量；
///         CI 断言每个模块的布局与 Core 完全相同。
///      3. 模块新增私有状态必须使用 ERC-7201 命名空间存储（模板见 test/ModuleStorage.t.sol）。
///      4. 已部署后本合约布局永久冻结：只允许追加到命名空间，不得增删、重排线性变量。
abstract contract DualPoolBase is DualPoolRewardEngine, Ownable, AccessControl, ReentrancyGuard {
    error RoleUpdateForbidden(bytes32 role, address account);
    error RenounceForbidden(bytes32 role, address callerConfirm);
    error RenounceOwnershipForbidden();

    /// @notice ADMIN_ROLE 单例持有者（PRD §2.1.1 第 10 条）
    address public currentAdmin;
    /// @notice 当前管理模块（delegatecall 目标）
    address public adminModule;
    /// @notice 当前用户模块（delegatecall 目标）
    address public userModule;

    function grantRole(bytes32 role, address account) public pure override {
        revert RoleUpdateForbidden(role, account);
    }

    function revokeRole(bytes32 role, address account) public pure override {
        revert RoleUpdateForbidden(role, account);
    }

    function renounceRole(bytes32 role, address callerConfirmation) public pure override {
        revert RenounceForbidden(role, callerConfirmation);
    }

    function renounceOwnership() public pure override {
        revert RenounceOwnershipForbidden();
    }
}
