// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {IAccessControl} from "@openzeppelin/contracts/access/IAccessControl.sol";
import {DeployDualPool} from "../script/DeployDualPool.s.sol";
import {DualPoolStakingAdmin} from "../src/governance/DualPoolStakingAdmin.sol";
import {DualPoolUserModule} from "../src/core/DualPoolUserModule.sol";
import {Pool} from "../src/StakeTypes.sol";
import {MockERC20} from "./mocks/MockERC20.sol";

contract DeployHarness is DeployDualPool {
    function checkConfig(Config memory c, address deployer) external view {
        _checkConfig(c, deployer);
    }
}

contract DeployTest is Test {
    uint256 constant DEPLOYER_PK = 0xA11CE;
    address deployer = vm.addr(DEPLOYER_PK);
    address gov = makeAddr("govProposer");
    address sup = makeAddr("superProposer");
    address ops = makeAddr("operator");
    address treasury = makeAddr("treasury");
    MockERC20 tokenA;
    MockERC20 tokenB;
    DeployDualPool script;
    DeployDualPool.Deployed d;

    function setUp() public {
        tokenA = new MockERC20("TokenA", "TKA", 18);
        tokenB = new MockERC20("TokenB", "TKB", 18);

        vm.setEnv("PRIVATE_KEY", vm.toString(DEPLOYER_PK));
        vm.setEnv("TOKEN_A", vm.toString(address(tokenA)));
        vm.setEnv("TOKEN_B", vm.toString(address(tokenB)));
        vm.setEnv("REWARD_RATE_CAP_SUPPLY", "1000000000000000000000000"); // 1_000_000e18
        vm.setEnv("UNPAUSE_COOLDOWN", "86400");
        vm.setEnv("TIMELOCK_GOV_PROPOSER", vm.toString(gov));
        vm.setEnv("TIMELOCK_SUPER_PROPOSER", vm.toString(sup));
        vm.setEnv("OPERATOR", vm.toString(ops));
        vm.setEnv("TREASURY", vm.toString(treasury));
        vm.setEnv("MAX_TVL_CAP_A", "1000000000000000000000000");
        vm.setEnv("MAX_TVL_CAP_B", "1000000000000000000000000");
        vm.setEnv("MIN_STAKE_A", "1000000000000000000");
        vm.setEnv("MIN_STAKE_B", "1000000000000000000");
        vm.setEnv("MIN_CLAIM", "1000000000000000");

        script = new DeployDualPool();
        d = script.run();
    }

    function testRunDeploysEverything() public view {
        assertGt(address(d.core).code.length, 0, "core not deployed");
        assertGt(address(d.facade).code.length, 0, "facade not deployed");
        assertGt(address(d.adminModule).code.length, 0, "adminModule not deployed");
        assertGt(address(d.userModule).code.length, 0, "userModule not deployed");
        assertGt(address(d.timelockGov).code.length, 0, "timelockGov not deployed");
        assertGt(address(d.timelockSuper).code.length, 0, "timelockSuper not deployed");
    }

    function testDeployerCannotAdminAfterHandover() public {
        bytes32 role = d.core.ADMIN_ROLE();
        vm.prank(deployer);
        vm.expectRevert(
            abi.encodeWithSelector(IAccessControl.AccessControlUnauthorizedAccount.selector, deployer, role)
        );
        d.core.setFeeRecipient(deployer);
    }

    function testDeployerCannotSwapModuleAfterHandover() public {
        DualPoolUserModule evil = new DualPoolUserModule();
        bytes32 role = d.core.DEFAULT_ADMIN_ROLE();
        vm.prank(deployer);
        vm.expectRevert(
            abi.encodeWithSelector(IAccessControl.AccessControlUnauthorizedAccount.selector, deployer, role)
        );
        d.core.setUserModule(address(evil));
    }

    function testOperatorCanPause() public {
        vm.prank(ops);
        d.core.pause();
        assertTrue(d.core.paused());
    }

    function testGovernanceTimelockCanScheduleRewards() public {
        uint256 budget = 700e18;
        deal(address(tokenB), ops, budget);
        vm.startPrank(ops);
        tokenB.approve(address(d.core), budget);
        d.core.fundRewards(Pool.B, budget);
        vm.stopPrank();

        bytes memory data = abi.encodeCall(DualPoolStakingAdmin.scheduleRewards, (Pool.B, 7 days));

        vm.prank(gov);
        d.timelockGov.schedule(address(d.facade), 0, data, bytes32(0), bytes32(0), 48 hours);

        vm.warp(vm.getBlockTimestamp() + 48 hours - 1);
        vm.expectRevert();
        d.timelockGov.execute(address(d.facade), 0, data, bytes32(0), bytes32(0));

        vm.warp(vm.getBlockTimestamp() + 1);
        vm.prank(makeAddr("anyone"));
        d.timelockGov.execute(address(d.facade), 0, data, bytes32(0), bytes32(0));

        assertEq(d.core.getPool(Pool.B).rewardRate, budget / 7 days, "schedule not active");
    }

    function testGovernanceTimelockCannotSwapModule() public {
        DualPoolUserModule evil = new DualPoolUserModule();
        bytes memory data = abi.encodeCall(DualPoolStakingAdmin.setUserModule, (address(evil)));

        vm.prank(gov);
        d.timelockGov.schedule(address(d.facade), 0, data, bytes32(0), bytes32(0), 48 hours);
        vm.warp(vm.getBlockTimestamp() + 48 hours);

        vm.expectRevert(DualPoolStakingAdmin.NotSuperTimelock.selector);
        d.timelockGov.execute(address(d.facade), 0, data, bytes32(0), bytes32(0));
    }

    function _goodConfig() internal view returns (DeployDualPool.Config memory c) {
        c = DeployDualPool.Config({
            tokenA: address(tokenA),
            tokenB: address(tokenB),
            rewardRateCapSupply: 1_000_000e18,
            unpauseCooldown: 24 hours,
            govProposer: gov,
            superProposer: sup,
            operator: ops,
            treasury: treasury,
            maxTVLCapA: 1e24,
            maxTVLCapB: 1e24,
            minStakeA: 1e18,
            minStakeB: 1e18,
            minClaim: 1e15
        });
    }

    function testCheckConfigRejectsSameProposer() public {
        DeployHarness h = new DeployHarness();
        DeployDualPool.Config memory c = _goodConfig();
        c.superProposer = c.govProposer;
        vm.expectRevert(bytes("gov and super proposer must differ"));
        h.checkConfig(c, deployer);
    }

    function testCheckConfigRejectsOperatorIsProposer() public {
        DeployHarness h = new DeployHarness();
        DeployDualPool.Config memory c = _goodConfig();
        c.operator = c.govProposer;
        vm.expectRevert(bytes("operator must differ from proposers"));
        h.checkConfig(c, deployer);
    }

    function testCheckConfigRejectsDeployerAsTreasury() public {
        DeployHarness h = new DeployHarness();
        DeployDualPool.Config memory c = _goodConfig();
        c.treasury = deployer;
        vm.expectRevert(bytes("treasury must not be deployer"));
        h.checkConfig(c, deployer);
    }

    function testCheckConfigRequiresMultisigOnMainnet() public {
        DeployHarness h = new DeployHarness();
        DeployDualPool.Config memory c = _goodConfig();
        vm.chainId(42161);
        vm.expectRevert(bytes("operator must be a multisig contract"));
        h.checkConfig(c, deployer);
    }
}

