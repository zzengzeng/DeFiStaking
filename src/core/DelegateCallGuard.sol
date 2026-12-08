// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

abstract contract DelegateCallGuard {
    error DirectCallForbidden();

    address private immutable __self;

    constructor() {
        __self = address(this);
    }

    modifier onlyDelegateCall() {
        if (address(this) == __self) revert DirectCallForbidden();
        _;
    }
}
