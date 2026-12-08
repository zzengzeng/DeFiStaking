// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Script, console2} from "forge-std/Script.sol";

contract SimpleContract {
    uint256 public value;

    constructor() {
        value = 123;
    }
}

contract DeploySimple is Script {
    function run() external {
        uint256 pk = vm.envUint("PRIVATE_KEY");
        vm.startBroadcast(pk);
        SimpleContract s = new SimpleContract();
        vm.stopBroadcast();
        console2.log("Simple:", address(s));
    }
}
