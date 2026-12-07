// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import {TimelockController} from "@openzeppelin/contracts/governance/TimelockController.sol";

contract TestTimelockDeploy is Test {
    function testDeploy() external {
        address[] memory proposers = new address[](1);
        proposers[0] = address(0x123);
        
        address[] memory executors = new address[](1);
        executors[0] = address(0);
        
        TimelockController tc = new TimelockController(
            48 hours,
            proposers,
            executors,
            address(0)
        );
        
        assertEq(tc.getMinDelay(), 48 hours);
        console.log("Deployed at:", address(tc));
    }
}
