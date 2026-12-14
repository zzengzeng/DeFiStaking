// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Script, console2} from "forge-std/Script.sol";
import {TimelockController} from "@openzeppelin/contracts/governance/TimelockController.sol";
import {DualPoolStaking} from "../src/core/DualPoolStaking.sol";
import {DualPoolAdminModule} from "../src/core/DualPoolAdminModule.sol";
import {DualPoolUserModule} from "../src/core/DualPoolUserModule.sol";
import {DualPoolStakingAdmin} from "../src/governance/DualPoolStakingAdmin.sol";
import {Pool} from "../src/StakeTypes.sol";

contract DeployDualPool is Script {
    struct Config {
        address tokenA;
        address tokenB;
        uint256 rewardRateCapSupply;
        uint256 unpauseCooldown;
        address govProposer;
        address superProposer;
        address operator;
        address treasury;
        uint256 maxTVLCapA;
        uint256 maxTVLCapB;
        uint256 minStakeA;
        uint256 minStakeB;
        uint256 minClaim;
    }

    struct Deployed {
        TimelockController timelockGov;
        TimelockController timelockSuper;
        DualPoolAdminModule adminModule;
        DualPoolUserModule userModule;
        DualPoolStaking core;
        DualPoolStakingAdmin facade;
    }

    function run() external returns (Deployed memory d) {
        uint256 pk = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(pk);
        Config memory c = _loadConfig();

        _checkConfig(c, deployer);

        vm.startBroadcast(pk);
        d = deploy(c, deployer);
        vm.stopBroadcast();

        verify(d, c, deployer);
        _log(d);
        _save(d, c, deployer);
    }

    function deploy(Config memory c, address deployer) public returns (Deployed memory d) {
        address[] memory govProposers = new address[](1);
        govProposers[0] = c.govProposer;

        address[] memory superProposers = new address[](1);
        superProposers[0] = c.superProposer;

        address[] memory executors = new address[](1);
        executors[0] = address(0);

        d.timelockGov = new TimelockController(48 hours, govProposers, executors, address(0));
        d.timelockSuper = new TimelockController(72 hours, superProposers, executors, address(0));

        d.adminModule = new DualPoolAdminModule();
        d.userModule = new DualPoolUserModule();

        d.core = new DualPoolStaking(c.tokenA, c.tokenB, c.rewardRateCapSupply, c.unpauseCooldown);

        d.facade = new DualPoolStakingAdmin(address(d.core), address(d.timelockGov), address(d.timelockSuper));

        d.core.setAdminModule(address(d.adminModule));
        d.core.setUserModule(address(d.userModule));

        d.core.setAdmin(deployer, true);
        d.core.setFeeRecipient(c.treasury);
        d.core.setMaxTVLCap(Pool.A, c.maxTVLCapA);
        d.core.setMaxTVLCap(Pool.B, c.maxTVLCapB);
        d.core.setMinStakeAmount(Pool.A, c.minStakeA);
        d.core.setMinStakeAmount(Pool.B, c.minStakeB);
        d.core.setMinClaimAmount(c.minClaim);

        d.core.setOperator(c.operator, true);
        d.core.setAdmin(address(d.facade), true);
        d.core.transferSuperAdmin(address(d.facade));
    }

    function verify(Deployed memory d, Config memory c, address deployer) public view {
        DualPoolStaking core = d.core;
        address facade = address(d.facade);
        bytes32 DEFAULT_ADMIN = core.DEFAULT_ADMIN_ROLE();
        bytes32 ADMIN = core.ADMIN_ROLE();
        bytes32 OPERATOR = core.OPERATOR_ROLE();

        require(core.currentAdmin() == facade, "currentAdmin != facade");
        require(core.hasRole(ADMIN, facade), "facade missing ADMIN_ROLE");
        require(core.hasRole(DEFAULT_ADMIN, facade), "facade missing DEFAULT_ADMIN_ROLE");
        require(core.owner() == facade, "owner != facade");
        require(core.hasRole(OPERATOR, c.operator), "operator missing OPERATOR_ROLE");
        require(!core.hasRole(ADMIN, deployer), "deployer still ADMIN");
        require(!core.hasRole(DEFAULT_ADMIN, deployer), "deployer still DEFAULT_ADMIN");
        require(!core.hasRole(OPERATOR, deployer), "deployer has OPERATOR");
        require(!core.hasRole(ADMIN, c.operator), "operator has ADMIN");
        require(!core.hasRole(DEFAULT_ADMIN, c.operator), "operator has DEFAULT_ADMIN");

        require(core.adminModule() == address(d.adminModule), "adminModule mismatch");
        require(core.userModule() == address(d.userModule), "userModule mismatch");
        require(core.feeRecipient() == c.treasury, "feeRecipient mismatch");
        require(core.minClaimAmount() == c.minClaim, "minClaim mismatch");
        require(core.getPool(Pool.A).maxTVLCap == c.maxTVLCapA, "maxTVLCapA mismatch");
        require(core.getPool(Pool.B).maxTVLCap == c.maxTVLCapB, "maxTVLCapB mismatch");
        require(core.getPool(Pool.A).minStakeAmount == c.minStakeA, "minStakeA mismatch");
        require(core.getPool(Pool.B).minStakeAmount == c.minStakeB, "minStakeB mismatch");
        require(core.UNPAUSE_COOLDOWN() == c.unpauseCooldown, "unpauseCooldown mismatch");

        require(d.facade.core() == address(core), "facade.core mismatch");
        require(d.facade.timelockGovernance() == address(d.timelockGov), "facade.gov mismatch");
        require(d.facade.timelockSuper() == address(d.timelockSuper), "facade.super mismatch");

        _verifyTimelock(d.timelockGov, 48 hours, c.govProposer, deployer);
        _verifyTimelock(d.timelockSuper, 72 hours, c.superProposer, deployer);
    }

    function _verifyTimelock(TimelockController tl, uint256 delay, address proposer, address deployer) internal view {
        bytes32 DEFAULT_ADMIN = tl.DEFAULT_ADMIN_ROLE();
        require(tl.getMinDelay() >= delay, "timelock delay too short");
        require(tl.hasRole(DEFAULT_ADMIN, address(tl)), "timelock not self-administered");
        require(!tl.hasRole(DEFAULT_ADMIN, deployer), "deployer is timelock admin");
        require(tl.hasRole(tl.PROPOSER_ROLE(), proposer), "proposer missing");
        require(!tl.hasRole(tl.PROPOSER_ROLE(), deployer), "deployer is proposer");
        require(tl.hasRole(tl.EXECUTOR_ROLE(), address(0)), "executor not open");
    }

    function _log(Deployed memory d) internal view {
        console2.log("TimelockGovernance (48h):", address(d.timelockGov));
        console2.log("TimelockSuper (72h):     ", address(d.timelockSuper));
        console2.log("AdminModule:             ", address(d.adminModule));
        console2.log("UserModule:              ", address(d.userModule));
        console2.log("Core (DualPoolStaking):  ", address(d.core));
        console2.log("Facade:                  ", address(d.facade));
        console2.log("adminModule codehash:");
        console2.logBytes32(address(d.adminModule).codehash);
        console2.log("userModule codehash:");
        console2.logBytes32(address(d.userModule).codehash);
    }

    function _loadConfig() internal view returns (Config memory c) {
        c.tokenA = vm.envAddress("TOKEN_A");
        c.tokenB = vm.envAddress("TOKEN_B");
        c.rewardRateCapSupply = vm.envUint("REWARD_RATE_CAP_SUPPLY");
        c.unpauseCooldown = vm.envOr("UNPAUSE_COOLDOWN", uint256(24 hours));
        c.govProposer = vm.envAddress("TIMELOCK_GOV_PROPOSER");
        c.superProposer = vm.envAddress("TIMELOCK_SUPER_PROPOSER");
        c.operator = vm.envAddress("OPERATOR");
        c.treasury = vm.envAddress("TREASURY");
        c.maxTVLCapA = vm.envUint("MAX_TVL_CAP_A");
        c.maxTVLCapB = vm.envUint("MAX_TVL_CAP_B");
        c.minStakeA = vm.envUint("MIN_STAKE_A");
        c.minStakeB = vm.envUint("MIN_STAKE_B");
        c.minClaim = vm.envUint("MIN_CLAIM");
    }

    function _checkConfig(Config memory c, address deployer) internal view {
        require(c.govProposer != c.superProposer, "gov and super proposer must differ");
        require(c.operator != c.govProposer && c.operator != c.superProposer, "operator must differ from proposers");
        require(c.treasury != deployer, "treasury must not be deployer");
        require(c.operator != deployer, "operator must not be deployer");
        bool isTestnet = block.chainid == 31337 || block.chainid == 11155111;
        if (!isTestnet) {
            require(c.operator.code.length > 0, "operator must be a multisig contract");
            require(c.govProposer.code.length > 0, "govProposer must be a multisig contract");
            require(c.superProposer.code.length > 0, "superProposer must be a multisig contract");
        }
    }

    function _save(Deployed memory d, Config memory c, address deployer) internal {
        if (block.chainid == 31337) return;

        string memory k = "deployment";
        vm.serializeUint(k, "chainId", block.chainid);
        vm.serializeUint(k, "startBlock", block.number); // 前端/索引器从这个区块开始查事件
        vm.serializeUint(k, "timestamp", block.timestamp);
        vm.serializeAddress(k, "deployer", deployer);
        vm.serializeAddress(k, "tokenA", c.tokenA);
        vm.serializeAddress(k, "tokenB", c.tokenB);
        vm.serializeAddress(k, "timelockGovernance", address(d.timelockGov));
        vm.serializeAddress(k, "timelockSuper", address(d.timelockSuper));
        vm.serializeAddress(k, "adminModule", address(d.adminModule));
        vm.serializeAddress(k, "userModule", address(d.userModule));
        vm.serializeAddress(k, "facade", address(d.facade));
        string memory json = vm.serializeAddress(k, "core", address(d.core));

        vm.createDir("./deployments", true);
        string memory path = string.concat("./deployments/", vm.toString(block.chainid), ".json");
        vm.writeJson(json, path);
        console2.log("Saved:", path);
    }
}
