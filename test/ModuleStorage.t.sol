// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {BaseTest} from "./BaseTest.sol";
import {DualPoolBase} from "../src/core/DualPoolBase.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";

/// @dev Forbidden pattern (rejected by CI Rule A): a module that declares a linear state var.
///      Because it inherits DualPoolBase, the var lands AFTER all Core state, so even if it slipped
///      past CI it could not corrupt owner / roles / module pointers.
contract UserModuleV2Linear is DualPoolBase {
    address public lastStaker;

    constructor() Ownable(msg.sender) {}

    function stakeA(uint256) external {
        lastStaker = msg.sender;
    }
}

/// @dev Sanctioned pattern: module-private state in an ERC-7201 namespace (template for future modules).
contract UserModuleV2Namespaced is DualPoolBase {
    /// @custom:storage-location erc7201:dualpool.storage.userModuleExample
    struct UserModuleExampleStorage {
        address lastStaker;
        uint256 stakeCalls;
    }

    // keccak256(abi.encode(uint256(keccak256("dualpool.storage.userModuleExample")) - 1)) & ~bytes32(uint256(0xff))
    bytes32 internal constant USER_MODULE_EXAMPLE_SLOT =
        0xc7f12c7f89fb5d95aeebcf2fd0d1e2c9f868d45520066c2c4a2f2cb7ff2cfd00;

    constructor() Ownable(msg.sender) {}

    function _exampleStorage() internal pure returns (UserModuleExampleStorage storage $) {
        assembly {
            $.slot := USER_MODULE_EXAMPLE_SLOT
        }
    }

    function stakeA(uint256) external {
        UserModuleExampleStorage storage $ = _exampleStorage();
        $.lastStaker = msg.sender;
        $.stakeCalls += 1;
    }
}

/// @notice Regression for audit PoC #1 (module state var overwrote Core `_owner` via delegatecall).
contract ModuleStorageTest is BaseTest {
    bytes32 internal constant EXAMPLE_SLOT = 0xc7f12c7f89fb5d95aeebcf2fd0d1e2c9f868d45520066c2c4a2f2cb7ff2cfd00;

    /// @dev After DualPoolStorageLayout gained lastUnpauseTime and emergencyAt (PRD v1.2),
    ///      the first free linear slot is now userModule + 1. Update this if layout changes.
    uint256 internal constant FIRST_FREE_SLOT = 58;

    struct CoreSnapshot {
        address owner;
        address currentAdmin;
        address adminModule;
        address userModule;
        bool deployerIsSuper;
        bool aliceIsAdmin;
        bool bobIsAdmin;
    }

    function _snap() internal view returns (CoreSnapshot memory s) {
        s.owner = core.owner();
        s.currentAdmin = core.currentAdmin();
        s.adminModule = core.adminModule();
        s.userModule = core.userModule();
        s.deployerIsSuper = core.hasRole(core.DEFAULT_ADMIN_ROLE(), deployer);
        s.aliceIsAdmin = core.hasRole(ADMIN_ROLE, alice);
        s.bobIsAdmin = core.hasRole(ADMIN_ROLE, bob);
    }

    function _assertSame(CoreSnapshot memory a, CoreSnapshot memory b) internal pure {
        assertEq(a.owner, b.owner, "owner changed");
        assertEq(a.currentAdmin, b.currentAdmin, "currentAdmin changed");
        assertEq(a.adminModule, b.adminModule, "adminModule changed");
        assertEq(a.userModule, b.userModule, "userModule changed");
        assertEq(a.deployerIsSuper, b.deployerIsSuper, "DEFAULT_ADMIN_ROLE changed");
        assertEq(a.aliceIsAdmin, b.aliceIsAdmin, "ADMIN_ROLE(alice) changed");
        assertEq(a.bobIsAdmin, b.bobIsAdmin, "ADMIN_ROLE(bob) changed");
    }

    function testLinearModuleVarCannotCorruptCoreState() public {
        UserModuleV2Linear v2 = new UserModuleV2Linear();
        vm.prank(deployer);
        core.setUserModule(address(v2));
        CoreSnapshot memory before = _snap();

        vm.prank(bob);
        core.stakeA(1);

        _assertSame(before, _snap());
        assertEq(core.owner(), deployer);
        // The stray var lands in the first free slot after all Core state.
        assertEq(address(uint160(uint256(vm.load(address(core), bytes32(FIRST_FREE_SLOT))))), bob);
    }

    function testNamespacedModuleStateIsIsolated() public {
        UserModuleV2Namespaced v2 = new UserModuleV2Namespaced();
        vm.prank(deployer);
        core.setUserModule(address(v2));
        CoreSnapshot memory before = _snap();

        vm.prank(bob);
        core.stakeA(1);
        vm.prank(ops);
        core.stakeA(1);

        _assertSame(before, _snap());
        assertEq(address(uint160(uint256(vm.load(address(core), EXAMPLE_SLOT)))), ops);
        assertEq(uint256(vm.load(address(core), bytes32(uint256(EXAMPLE_SLOT) + 1))), 2);
        // Nothing written to the linear region just past Core state.
        assertEq(vm.load(address(core), bytes32(FIRST_FREE_SLOT)), bytes32(0));
    }

    function testErc7201SlotFormula() public pure {
        bytes32 expected = keccak256(abi.encode(uint256(keccak256("dualpool.storage.userModuleExample")) - 1))
            & ~bytes32(uint256(0xff));
        assertEq(EXAMPLE_SLOT, expected);
    }
}
