// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Script, console2} from "forge-std/Script.sol";
import {TimelockController} from "@openzeppelin/contracts/governance/TimelockController.sol";

// Deploy command:
// forge script script/DeployTimelocks.s.sol:DeployTimelocks \
//   --rpc-url $SEPOLIA_RPC_URL \
//   --broadcast \
//   --verify \
//   --skip-simulation \
//   --gas-estimate-multiplier 130

contract DeployTimelocks is Script {
    function run() external {
        uint256 pk = vm.envUint("PRIVATE_KEY");

        address govProposer = vm.envAddress("TIMELOCK_GOV_PROPOSER");
        address superProposer = vm.envAddress("TIMELOCK_SUPER_PROPOSER");

        address[] memory govProposers = new address[](1);
        govProposers[0] = govProposer;

        address[] memory superProposers = new address[](1);
        superProposers[0] = superProposer;

        address[] memory executors = new address[](1);
        executors[0] = address(0);

        vm.startBroadcast(pk);

        TimelockController gov = new TimelockController(
            48 hours,
            govProposers,
            executors,
            address(0)  
        );

        TimelockController superLock = new TimelockController(
            72 hours,
            superProposers,
            executors,
            address(0)
        );

        vm.stopBroadcast();

        console2.log("TimelockGovernance:", address(gov));
        console2.log("TimelockSuper:     ", address(superLock));
    }
}