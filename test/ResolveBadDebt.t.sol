// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {BaseTest} from "./BaseTest.sol";
import {IAccessControl} from "@openzeppelin/contracts/access/IAccessControl.sol";
import {DualPoolAdminModule} from "../src/core/DualPoolAdminModule.sol";
import {DualPoolStaking} from "../src/core/DualPoolStaking.sol";
import {DualPoolStakingAdmin} from "../src/governance/DualPoolStakingAdmin.sol";
import {DualPoolRewardEngine} from "../src/core/DualPoolRewardEngine.sol";
import {EngineHarness} from "./EngineHarness.sol";
import {Pool, PoolInfo, UserInfo} from "../src/StakeTypes.sol";
import {MockFOTERC20} from "./mocks/MockFOTERC20.sol";
import {TimelockController} from "@openzeppelin/contracts/governance/TimelockController.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IDualPoolStakingAdmin} from "../src/interfaces/IDualPoolStakingAdmin.sol";

struct OpsBatch {
    address[] targets;
    uint256[] values;
    bytes[] payloads;
    bytes32 predecessor;
    bytes32 salt;
}

contract TestResolveBadDebt is BaseTest {
    function testResolveBadDebtRevertsWhenNotAdminRole() public {
        vm.prank(bob);
        vm.expectRevert(
            abi.encodeWithSelector(IAccessControl.AccessControlUnauthorizedAccount.selector, bob, ADMIN_ROLE)
        );
        core.resolveBadDebt(treasury, 20e18);
    }

    function testResolveBadDebtRevertsWhenCallerIsNotFacade() public {
        (DualPoolStaking newCore, DualPoolStakingAdmin facade) = _deployWithFacade();

        vm.prank(address(facade));
        vm.expectRevert(DualPoolAdminModule.InvalidPayer.selector);
        newCore.resolveBadDebt(bob, 20e18);
    }

    function testResolveBadDebtRevertsWhenPayerMismatch() public {
        (DualPoolStaking newCore, DualPoolStakingAdmin facade) = _deployWithFacade();

        vm.prank(address(facade));
        vm.expectRevert(DualPoolAdminModule.InvalidPayer.selector);
        newCore.resolveBadDebt(address(0x999), 20e18);
    }

    function testResolveBadDebtRevertsWhenPayerIsZero() public {
        (DualPoolStaking newCore, DualPoolStakingAdmin facade) = _deployWithFacade();

        vm.prank(address(facade));
        vm.expectRevert(DualPoolAdminModule.InvalidPayer.selector);
        newCore.resolveBadDebt(address(0), 20e18);
    }

    function testResolveBadDebtRevertsWhenPayerIsCore() public {
        (DualPoolStaking newCore, DualPoolStakingAdmin facade) = _deployWithFacade();

        vm.prank(address(facade));
        vm.expectRevert(DualPoolAdminModule.InvalidPayer.selector);
        newCore.resolveBadDebt(address(newCore), 20e18);
    }

    function testResolveBadDebtRevertsWhenZeroAmount() public {
        (DualPoolStaking newCore, DualPoolStakingAdmin facade) = _deployWithFacade();
        address _timelockGov = facade.timelockGovernance();

        vm.prank(address(facade));
        vm.expectRevert(DualPoolRewardEngine.ZeroAmount.selector);
        newCore.resolveBadDebt(_timelockGov, 0);
    }

    function _newHarness() internal returns (EngineHarness harness, DualPoolStakingAdmin facade) {
        harness = new EngineHarness(address(tokenA), address(tokenB), CAP, 24 hours);
        facade = new DualPoolStakingAdmin(address(harness), address(timelockGov), address(timelockSuper));
        harness.setUserModule(address(userModule));
        harness.setAdminModule(address(adminModule));
        harness.setAdmin(address(facade), true);
        harness.setOperator(ops, true);
        harness.transferSuperAdmin(address(facade));
    }

    function _seedDebt(EngineHarness harness, Pool pool, uint256 amount) internal {
        harness.seedDebt(pool, amount);
        harness.seedPending(pool, amount);

        PoolInfo memory p = harness.getPool(pool);
        assertEq(p.badDebt, amount);
        assertEq(p.totalPending, amount);
    }

    function testResolveBadDebtRevertsWhenNoBadDebt() public {
        (DualPoolStaking newCore, DualPoolStakingAdmin facade) = _deployWithFacade();
        address _timelockGov = facade.timelockGovernance();

        vm.prank(address(facade));
        vm.expectRevert(DualPoolAdminModule.NoBadDebt.selector);
        newCore.resolveBadDebt(_timelockGov, 10e18);
    }

    function testResolveBadDebtPoolASucceeds() public {
        (EngineHarness harness, DualPoolStakingAdmin facade) = _newHarness();
        _seedDebt(harness, Pool.A, 1);
        address _timelockGov = facade.timelockGovernance();

        deal(address(tokenB), _timelockGov, 1);
        vm.prank(_timelockGov);
        tokenB.approve(address(harness), 1);

        vm.prank(address(facade));
        harness.resolveBadDebt(_timelockGov, 1);
        assertEq(harness.getPool(Pool.A).badDebt, 0);
    }

    function testResolveBadDebtPoolBSucceeds() public {
        (EngineHarness harness, DualPoolStakingAdmin facade) = _newHarness();
        _seedDebt(harness, Pool.B, 1);
        address _timelockGov = facade.timelockGovernance();

        deal(address(tokenB), _timelockGov, 1);
        vm.prank(_timelockGov);
        tokenB.approve(address(harness), 1);

        vm.prank(address(facade));
        vm.expectEmit(true, false, false, true, address(harness));
        emit DualPoolAdminModule.BadDebtResolved(Pool.B, 1, block.timestamp);
        harness.resolveBadDebt(_timelockGov, 1);
        assertEq(harness.getPool(Pool.B).badDebt, 0);
    }

    function testResolveBadDebtPartialRepayASucceeds() public {
        (EngineHarness harness, DualPoolStakingAdmin facade) = _newHarness();
        _seedDebt(harness, Pool.A, 10);
        address _timelockGov = facade.timelockGovernance();

        deal(address(tokenB), _timelockGov, 10);
        vm.prank(_timelockGov);
        tokenB.approve(address(harness), 10);

        vm.prank(address(facade));
        harness.resolveBadDebt(_timelockGov, 5);
        assertEq(harness.getPool(Pool.A).badDebt, 5);
    }

    function testResolveBadDebtPartialRepayBSucceeds() public {
        (EngineHarness harness, DualPoolStakingAdmin facade) = _newHarness();
        _seedDebt(harness, Pool.B, 20);
        address _timelockGov = facade.timelockGovernance();

        deal(address(tokenB), _timelockGov, 20);
        vm.prank(_timelockGov);
        tokenB.approve(address(harness), 20);

        vm.prank(address(facade));
        harness.resolveBadDebt(_timelockGov, 8);
        assertEq(harness.getPool(Pool.B).badDebt, 12);
    }

    function testResolveBadDebtBothPoolsExactSucceeds() public {
        (EngineHarness harness, DualPoolStakingAdmin facade) = _newHarness();
        _seedDebt(harness, Pool.A, 10);
        _seedDebt(harness, Pool.B, 20);

        address _timelockGov = facade.timelockGovernance();

        deal(address(tokenB), _timelockGov, 30);
        vm.prank(_timelockGov);
        tokenB.approve(address(harness), 30);

        vm.prank(address(facade));
        harness.resolveBadDebt(_timelockGov, 30);
        assertEq(harness.getPool(Pool.A).badDebt, 0);
        assertEq(harness.getPool(Pool.B).badDebt, 0);
    }

    function testResolveBadDebtBothPoolsOverpaySucceeds() public {
        (EngineHarness harness, DualPoolStakingAdmin facade) = _newHarness();
        _seedDebt(harness, Pool.A, 10);
        _seedDebt(harness, Pool.B, 20);

        address _timelockGov = facade.timelockGovernance();

        deal(address(tokenB), _timelockGov, 50);
        vm.prank(_timelockGov);
        tokenB.approve(address(harness), 50);

        vm.prank(address(facade));
        harness.resolveBadDebt(_timelockGov, 50);
        assertEq(harness.getPool(Pool.A).badDebt, 0);
        assertEq(harness.getPool(Pool.B).badDebt, 0);
        assertEq(harness.getPool(Pool.B).availableRewards, 20);
    }

    function testResolveBadDebtOverpayRemainderGoesToAvailableRewardsB() public {
        (EngineHarness harness, DualPoolStakingAdmin facade) = _newHarness();
        _seedDebt(harness, Pool.A, 10);
        _seedDebt(harness, Pool.B, 20);

        address _timelockGov = facade.timelockGovernance();

        deal(address(tokenB), _timelockGov, 50);
        vm.prank(_timelockGov);
        tokenB.approve(address(harness), 50);

        PoolInfo memory beforePoolInfoB = harness.getPool(Pool.B);

        vm.prank(address(facade));
        harness.resolveBadDebt(_timelockGov, 50);
        assertEq(harness.getPool(Pool.B).availableRewards, beforePoolInfoB.availableRewards + 20);
    }

    function testResolveBadDebtFOTReceivesLessSucceeds() public {
        uint256 feeBP = 100; // 1%

        MockFOTERC20 fotToken = new MockFOTERC20("FOT", "FOT", GOOD_DECIMALS);
        fotToken.setFee(feeBP);

        vm.startPrank(deployer);
        EngineHarness fotHarness = new EngineHarness(address(tokenA), address(fotToken), CAP, 24 hours);
        fotHarness.setAdminModule(address(adminModule));

        DualPoolStakingAdmin facade =
            new DualPoolStakingAdmin(address(fotHarness), address(timelockGov), address(timelockSuper));
        fotHarness.setAdmin(address(facade), true);
        fotHarness.transferSuperAdmin(address(facade));
        vm.stopPrank();

        fotHarness.seedDebt(Pool.B, 99);

        address _timelockGov = facade.timelockGovernance();
        deal(address(fotToken), _timelockGov, 100);
        vm.prank(_timelockGov);
        fotToken.approve(address(fotHarness), 100);

        vm.prank(address(facade));
        vm.expectEmit(true, false, false, true, address(fotHarness));
        emit DualPoolAdminModule.BadDebtResolved(Pool.B, 99, block.timestamp);
        fotHarness.resolveBadDebt(_timelockGov, 100);

        assertEq(fotHarness.getPool(Pool.B).badDebt, 0);
        assertEq(fotToken.balanceOf(address(fotHarness)), 99);
    }

    function testResolveBadDebtFOTExceedsMaxTransferFeeReverts() public {
        uint256 feeBP = 3000; // 1%

        MockFOTERC20 fotToken = new MockFOTERC20("FOT", "FOT", GOOD_DECIMALS);
        fotToken.setFee(feeBP);

        vm.startPrank(deployer);
        EngineHarness fotHarness = new EngineHarness(address(tokenA), address(fotToken), CAP, 24 hours);
        fotHarness.setAdminModule(address(adminModule));

        DualPoolStakingAdmin facade =
            new DualPoolStakingAdmin(address(fotHarness), address(timelockGov), address(timelockSuper));
        fotHarness.setAdmin(address(facade), true);
        fotHarness.transferSuperAdmin(address(facade));
        vm.stopPrank();

        fotHarness.seedDebt(Pool.B, 99);

        address _timelockGov = facade.timelockGovernance();
        deal(address(fotToken), _timelockGov, 100);
        vm.prank(_timelockGov);
        fotToken.approve(address(fotHarness), 100);

        vm.prank(address(facade));
        vm.expectRevert();
        fotHarness.resolveBadDebt(_timelockGov, 100);
    }

    function testResolveBadDebtUnlocksClaimAfterRepay() public {
        (EngineHarness harness, DualPoolStakingAdmin facade) = _newHarness();
        address _timelockGov = facade.timelockGovernance();

        deal(address(tokenA), bob, 100e18);
        vm.prank(bob);
        tokenA.approve(address(harness), 100e18);

        vm.prank(bob);
        harness.stakeA(100e18);

        deal(address(tokenB), ops, 864e18);
        vm.startPrank(ops);
        tokenB.approve(address(harness), 864e18);
        harness.fundRewards(Pool.A, 864e18);
        vm.stopPrank();

        vm.prank(address(facade));
        harness.scheduleRewards(Pool.A, 86400);

        vm.warp(block.timestamp + 1000);

        deal(address(tokenB), _timelockGov, 10e18);

        vm.prank(_timelockGov);
        tokenB.approve(address(harness), 10e18);

        _seedDebt(harness, Pool.A, 10e18);

        vm.prank(bob);
        vm.expectRevert(DualPoolRewardEngine.BadDebtExists.selector);

        harness.claimA();

        vm.prank(address(facade));
        harness.resolveBadDebt(_timelockGov, 10e18);

        vm.prank(bob);
        harness.claimA();

        (, uint256 rewards,) = harness.userInfoA(bob);
        assertEq(rewards, 0);
    }

    function testResolveBadDebtWorksInEmergency() public {
        (EngineHarness harness, DualPoolStakingAdmin facade) = _newHarness();
        address _timelockGov = facade.timelockGovernance();

        _seedDebt(harness, Pool.A, 10e18);

        deal(address(tokenB), _timelockGov, 10e18);
        vm.prank(_timelockGov);
        tokenB.approve(address(harness), 10e18);

        vm.prank(ops);
        harness.enableEmergencyMode();

        vm.prank(address(facade));
        harness.resolveBadDebt(_timelockGov, 10e18);
        assertEq(harness.getPool(Pool.A).badDebt, 0);
    }

    function testResolveBadDebtWorksInShutdown() public {
        (EngineHarness harness, DualPoolStakingAdmin facade) = _newHarness();
        address _timelockGov = facade.timelockGovernance();

        _seedDebt(harness, Pool.A, 10e18);

        deal(address(tokenB), _timelockGov, 10e18);
        vm.prank(_timelockGov);
        tokenB.approve(address(harness), 10e18);

        vm.prank(ops);
        harness.enableEmergencyMode();

        vm.prank(address(facade));
        harness.activateShutdown();

        vm.prank(address(facade));
        harness.resolveBadDebt(_timelockGov, 10e18);
        assertEq(harness.getPool(Pool.A).badDebt, 0);
    }

    function testResolveBadDebtWorksWhenPaused() public {
        (EngineHarness harness, DualPoolStakingAdmin facade) = _newHarness();
        address _timelockGov = facade.timelockGovernance();

        _seedDebt(harness, Pool.A, 10e18);

        deal(address(tokenB), _timelockGov, 10e18);
        vm.prank(_timelockGov);
        tokenB.approve(address(harness), 10e18);

        vm.prank(ops);
        harness.pause();

        vm.prank(address(facade));
        harness.resolveBadDebt(_timelockGov, 10e18);
        assertEq(harness.getPool(Pool.A).badDebt, 0);
    }

    function testResolveBadDebtPreservesInvariantB() public {
        (EngineHarness harness, DualPoolStakingAdmin facade) = _newHarness();
        address _timelockGov = facade.timelockGovernance();

        _seedDebt(harness, Pool.A, 10e18);

        deal(address(tokenB), _timelockGov, 10e18);
        vm.prank(_timelockGov);
        tokenB.approve(address(harness), 10e18);

        uint256 actualBefore = _tokenBActual(harness);
        uint256 requiredBefore = _tokenBRequired(harness);

        assertEq(actualBefore, requiredBefore);

        vm.prank(address(facade));
        harness.resolveBadDebt(_timelockGov, 10e18);

        uint256 actualAfter = _tokenBActual(harness);
        uint256 requiredAfter = _tokenBRequired(harness);

        assertEq(actualAfter, requiredAfter);
    }

    function _tokenBRequired(EngineHarness harness) internal view returns (uint256) {
        PoolInfo memory poolA = harness.getPool(Pool.A);
        PoolInfo memory poolB = harness.getPool(Pool.B);
        return poolB.totalStaked + poolA.totalPending + poolB.totalPending + poolA.availableRewards
            + poolB.availableRewards + harness.unclaimedFeesB();
    }

    function _tokenBActual(EngineHarness harness) internal view returns (uint256) {
        PoolInfo memory poolA = harness.getPool(Pool.A);
        PoolInfo memory poolB = harness.getPool(Pool.B);
        return harness.rewardTokenB().balanceOf(address(harness)) + poolA.badDebt + poolB.badDebt;
    }

    function _deployRealGovTimelock(uint256 minDelay) internal returns (TimelockController gov) {
        address[] memory proposers = new address[](1);
        proposers[0] = address(this);

        address[] memory executors = new address[](1);
        executors[0] = address(0);

        gov = new TimelockController(minDelay, proposers, executors, address(0));
    }

    function _deployHarnessWithFacade(address govTimelock)
        internal
        returns (EngineHarness harness, DualPoolStakingAdmin facade)
    {
        harness = new EngineHarness(address(tokenA), address(tokenB), CAP, 24 hours);
        facade = new DualPoolStakingAdmin(address(harness), govTimelock, address(timelockSuper));

        harness.setAdminModule(address(adminModule));
        harness.setUserModule(address(userModule));
        harness.setAdmin(address(facade), true);
        harness.setOperator(ops, true);
        harness.transferSuperAdmin(address(facade));
    }

    function _buildApproveAndResolveBatch(address harness, address facade, uint256 amount)
        internal
        view
        returns (OpsBatch memory batch)
    {
        batch.targets = new address[](2);
        batch.values = new uint256[](2);
        batch.payloads = new bytes[](2);

        batch.targets[0] = address(tokenB);
        batch.payloads[0] = abi.encodeCall(IERC20.approve, (harness, amount));

        batch.targets[1] = facade;
        batch.payloads[1] = abi.encodeCall(DualPoolStakingAdmin.resolveBadDebt, (amount));

        batch.predecessor = bytes32(0);
        batch.salt = bytes32("resolveBadDebt-v1");
    }

    function testResolveBadDebtViaRealTimelockExecuteBatch() public {
        uint256 minDelay = 1;

        TimelockController govTimelock = _deployRealGovTimelock(minDelay);

        (EngineHarness harness, DualPoolStakingAdmin facade) = _deployHarnessWithFacade(address(govTimelock));

        _seedDebt(harness, Pool.A, 10e18);
        deal(address(tokenB), address(govTimelock), 10e18);

        OpsBatch memory batch = _buildApproveAndResolveBatch(address(harness), address(facade), 10e18);

        govTimelock.scheduleBatch(batch.targets, batch.values, batch.payloads, batch.predecessor, batch.salt, minDelay);

        vm.warp(block.timestamp + minDelay);

        vm.expectEmit(true, true, false, true, address(facade));
        emit IDualPoolStakingAdmin.FacadeExecuted(
            IDualPoolStakingAdmin.resolveBadDebt.selector, address(govTimelock), block.timestamp
        );

        govTimelock.executeBatch(batch.targets, batch.values, batch.payloads, batch.predecessor, batch.salt);

        assertEq(harness.getPool(Pool.A).badDebt, 0);
        assertEq(tokenB.balanceOf(address(harness)), 10e18);
        assertEq(tokenB.balanceOf(address(govTimelock)), 0);
    }

    function testResolveBadDebtViaRealTimelockRevertsBeforeDelay() public {
        uint256 minDelay = 48 hours;

        TimelockController govTimelock = _deployRealGovTimelock(minDelay);

        (EngineHarness harness, DualPoolStakingAdmin facade) = _deployHarnessWithFacade(address(govTimelock));

        _seedDebt(harness, Pool.A, 10e18);
        deal(address(tokenB), address(govTimelock), 10e18);

        OpsBatch memory batch = _buildApproveAndResolveBatch(address(harness), address(facade), 10e18);

        govTimelock.scheduleBatch(batch.targets, batch.values, batch.payloads, batch.predecessor, batch.salt, minDelay);

        bytes32 id = govTimelock.hashOperationBatch(
            batch.targets, batch.values, batch.payloads, batch.predecessor, batch.salt
        );

        assertTrue(govTimelock.isOperationPending(id));
        assertFalse(govTimelock.isOperationReady(id));

        vm.warp(block.timestamp + 10 hours);
        assertFalse(govTimelock.isOperationReady(id));

        vm.expectPartialRevert(TimelockController.TimelockUnexpectedOperationState.selector);
        govTimelock.executeBatch(batch.targets, batch.values, batch.payloads, batch.predecessor, batch.salt);

        assertEq(harness.getPool(Pool.A).badDebt, 10e18);
        assertEq(tokenB.balanceOf(address(govTimelock)), 10e18);
        assertEq(tokenB.balanceOf(address(address(harness))), 0);
    }
}
