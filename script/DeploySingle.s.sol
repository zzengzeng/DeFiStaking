// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Script, console2} from "forge-std/Script.sol";
import {TimelockController} from "@openzeppelin/contracts/governance/TimelockController.sol";

contract DeploySingle is Script {
    function run() external {
        uint256 pk = vm.envUint("PRIVATE_KEY");
        address proposer = vm.envAddress("TIMELOCK_GOV_PROPOSER");
        
        address[] memory proposers = new address[](1);
        proposers[0] = proposer;
        
        address[] memory executors = new address[](1);
        executors[0] = address(0);
        
        vm.startBroadcast(pk);
        
        TimelockController tc = new TimelockController(
            48 hours,
            proposers,
            executors,
            address(0)
        );
        
        vm.stopBroadcast();
        
        console2.log("Timelock:", address(tc));
    }
}
