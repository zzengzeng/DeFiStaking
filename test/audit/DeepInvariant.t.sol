// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test, console2} from "forge-std/Test.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {BaseTest} from "../BaseTest.sol";
import {MockERC20} from "../mocks/MockERC20.sol";
import {DualPoolStaking} from "../../src/core/DualPoolStaking.sol";
import {DualPoolStaking} from "../../src/core/DualPoolStaking.sol";
import {DualPoolRewardEngine as E} from "../../src/core/DualPoolRewardEngine.sol";
import {DualPoolAdminModule as AM} from "../../src/core/DualPoolAdminModule.sol";
import {Pool, PoolInfo} from "../../src/StakeTypes.sol";

/// @notice Audit-only full-surface handler. Calls every user / operator / admin path and records
///         any revert that is NOT in the expected set for the current state ("liveness" failures).
contract DeepHandler is Test {
    DualPoolStaking public immutable core;
    MockERC20 public immutable tokenA;
    MockERC20 public immutable tokenB;
    address public immutable ops;
    address public immutable admin;
    address[] public actors;

    uint256 public unexpected;
    uint256 public n;
    string public lastOp;
    bytes public lastErr;
    mapping(string => uint256) public calls;
    mapping(string => uint256) public succ;
    string[] public ops_;

    constructor(DualPoolStaking c, MockERC20 a, MockERC20 b, address o, address ad, address[] memory act) {
        core = c;
        tokenA = a;
        tokenB = b;
        ops = o;
        admin = ad;
        actors = act;
    }

    function actorsLength() external view returns (uint256) {
        return actors.length;
    }

    function report() external view {
        for (uint256 i; i < ops_.length; ++i) {
            console2.log(ops_[i], calls[ops_[i]], succ[ops_[i]]);
        }
    }

    // ---------------------------------------------------------------- helpers
    function _pick(uint256 s) internal view returns (address) {
        return actors[s % actors.length];
    }

    function _pool(uint256 s) internal pure returns (Pool) {
        return s % 2 == 0 ? Pool.A : Pool.B;
    }

    function _normal() internal view returns (bool) {
        return !core.paused() && !core.emergencyMode() && !core.shutdownMode();
    }

    function _exitOpen() internal view returns (bool) {
        // Shutdown: normal withdraw works (fee exempt).
        if (core.shutdownMode()) return true;
        // Emergency mode (with or without pause): normal withdraw blocked; must use emergencyWithdraw.
        if (core.emergencyMode()) return false;
        // Normal: not paused, not emergency.
        if (!core.paused()) return true;
        // Paused-expired (72h passed): withdraw works, fee exempt.
        return block.timestamp >= core.pausedAt() + core.MAX_PAUSE_DURATION();
    }

    function _sel(bytes memory err) internal pure returns (bytes4 s) {
        if (err.length >= 4) {
            assembly { s := mload(add(err, 32)) }
        }
    }

    function _record(string memory op, bytes memory err) internal {
        unexpected++;
        lastOp = op;
        lastErr = err;
        console2.log("UNEXPECTED REVERT in", op);
        console2.logBytes(err);
    }

    function _allowed(bytes memory err, bytes4[] memory ok) internal pure returns (bool) {
        bytes4 s = _sel(err);
        for (uint256 i; i < ok.length; ++i) {
            if (ok[i] == s) return true;
        }
        return false;
    }

    function _call(string memory op, address who, bytes memory data, bytes4[] memory ok) internal {
        n++;
        if (calls[op] == 0) ops_.push(op);
        calls[op]++;
        vm.prank(who);
        (bool success, bytes memory err) = address(core).call(data);
        if (success) succ[op]++;
        if (!success && !_allowed(err, ok)) _record(op, err);
    }

    function _none() internal pure returns (bytes4[] memory r) {
        r = new bytes4[](0);
    }

    // ---------------------------------------------------------------- users
    function stakeA(uint256 s, uint256 amt) external {
        if (!_normal()) return;
        address u = _pick(s);
        amt = bound(amt, 1, 10_000e18);
        tokenA.mint(u, amt);
        vm.prank(u);
        tokenA.approve(address(core), amt);
        _call("stakeA", u, abi.encodeCall(core.stakeA, (amt)), _none());
    }

    function stakeB(uint256 s, uint256 amt) external {
        if (!_normal()) return;
        address u = _pick(s);
        amt = bound(amt, 1, 10_000e18);
        tokenB.mint(u, amt);
        vm.prank(u);
        tokenB.approve(address(core), amt);
        _call("stakeB", u, abi.encodeCall(core.stakeB, (amt)), _none());
    }

    function withdrawA(uint256 s, uint256 amt) external {
        if (!_exitOpen()) return;
        address u = _pick(s);
        (uint256 st,,) = core.userInfoA(u);
        if (st == 0) return;
        amt = bound(amt, 1, st);
        _call("withdrawA", u, abi.encodeCall(core.withdrawA, (amt)), _none());
    }

    function withdrawB(uint256 s, uint256 amt) external {
        if (!_exitOpen()) return;
        address u = _pick(s);
        (uint256 st,,) = core.userInfoB(u);
        if (st == 0) return;
        amt = bound(amt, 1, st);
        if (block.timestamp < core.unlockTimeB(u) && amt < core.minEarlyExitAmountB()) {
            if (st < core.minEarlyExitAmountB()) return;
            amt = core.minEarlyExitAmountB();
        }
        _call("withdrawB", u, abi.encodeCall(core.withdrawB, (amt)), _none());
    }

    function claim(uint256 s) external {
        address u = _pick(s);
        bytes4[] memory ok = new bytes4[](6);
        ok[0] = E.NothingToClaim.selector;
        ok[1] = E.ClaimCooldownActive.selector;
        ok[2] = E.BadDebtExists.selector;
        ok[3] = E.EmergencyStatus.selector;
        ok[4] = E.PausedStatus.selector;
        ok[5] = E.BelowMinClaim.selector;
        if (s % 2 == 0) _call("claimA", u, abi.encodeCall(core.claimA, ()), ok);
        else _call("claimB", u, abi.encodeCall(core.claimB, ()), ok);
    }

    function forceClaimAll(uint256 s) external {
        address u = _pick(s);
        bytes4[] memory ok = new bytes4[](7);
        ok[0] = E.NothingToClaim.selector;
        ok[1] = E.ClaimCooldownActive.selector;
        ok[2] = E.NoPayableLiquidity.selector;
        ok[3] = E.InsufficientLiquidity.selector;
        ok[4] = E.BelowMinClaim.selector;
        ok[5] = E.EmergencyStatus.selector;
        ok[6] = E.PausedStatus.selector;
        _call("forceClaimAll", u, abi.encodeCall(core.forceClaimAll, ()), ok);
    }

    function compoundB(uint256 s) external {
        address u = _pick(s);
        bytes4[] memory ok = new bytes4[](4);
        ok[0] = E.NothingToCompound.selector;
        ok[1] = E.ClaimCooldownActive.selector;
        ok[2] = E.BadDebtExists.selector;
        ok[3] = E.WrongState.selector;
        _call("compoundB", u, abi.encodeCall(core.compoundB, ()), ok);
    }

    function emergencyWithdraw(uint256 s) external {
        if (!core.emergencyMode() || core.shutdownMode()) return;
        address u = _pick(s);
        if (s % 2 == 0) {
            (uint256 st,,) = core.userInfoA(u);
            if (st == 0) return;
            _call("emergencyWithdrawA", u, abi.encodeCall(core.emergencyWithdrawA, ()), _none());
        } else {
            (uint256 st,,) = core.userInfoB(u);
            if (st == 0) return;
            _call("emergencyWithdrawB", u, abi.encodeCall(core.emergencyWithdrawB, ()), _none());
        }
    }

    function crank(uint256 s) external {
        _call("crank", address(this), abi.encodeCall(core.crankCatchUpPool, (_pool(s))), _none());
    }

    function warp(uint256 dt) external {
        vm.warp(block.timestamp + bound(dt, 1, 10 days));
    }

    // ---------------------------------------------------------------- operator / admin
    function fund(uint256 s, uint256 amt) external {
        if (!_normal()) return;
        amt = bound(amt, 1, 100_000e18);
        tokenB.mint(ops, amt);
        vm.prank(ops);
        tokenB.approve(address(core), amt);
        _call("fundRewards", ops, abi.encodeCall(core.fundRewards, (_pool(s), amt)), _none());
    }

    function schedule(uint256 s, uint256 dur) external {
        dur = bound(dur, 1 days, 60 days);
        bytes4[] memory ok = new bytes4[](6);
        ok[0] = AM.WindowActive.selector;
        ok[1] = AM.InvalidRate.selector;
        ok[2] = E.BadDebtExists.selector;
        ok[3] = E.WrongState.selector;
        ok[4] = AM.RewardIndexCapacity.selector;
        ok[5] = AM.UnderfundedSchedule.selector;
        _call("scheduleRewards", admin, abi.encodeCall(core.scheduleRewards, (_pool(s), dur)), ok);
    }

    function cancel(uint256 s) external {
        bytes4[] memory ok = new bytes4[](2);
        ok[0] = E.NoActiveWindow.selector;
        ok[1] = E.WrongState.selector;
        _call("cancelRewardSchedule", admin, abi.encodeCall(core.cancelRewardSchedule, (_pool(s))), ok);
    }

    function reanchor(uint256 s) external {
        bytes4[] memory ok = new bytes4[](6);
        ok[0] = E.NoRewardBudget.selector;
        ok[1] = E.WrongState.selector;
        ok[2] = AM.InvalidRate.selector;
        ok[3] = E.BadDebtExists.selector;
        ok[4] = AM.RewardIndexCapacity.selector;
        ok[5] = AM.UnderfundedSchedule.selector;
        _call("reanchorRewards", admin, abi.encodeCall(core.reanchorRewards, (_pool(s))), ok);
    }

    function rebalance(uint256 s, uint256 amt) external {
        amt = bound(amt, 1, 50_000e18);
        bytes4[] memory ok = new bytes4[](4);
        ok[0] = E.InsufficientFreeBudget.selector;
        ok[1] = E.ScheduleUnderfunded.selector;
        ok[2] = E.BadDebtExists.selector;
        ok[3] = E.WrongState.selector;
        Pool from = _pool(s);
        Pool to = from == Pool.A ? Pool.B : Pool.A;
        _call("rebalanceBudgets", admin, abi.encodeCall(core.rebalanceBudgets, (from, to, amt)), ok);
    }

    function claimFees() external {
        bytes4[] memory ok = new bytes4[](2);
        ok[0] = E.NothingToClaim.selector;
        ok[1] = E.WrongState.selector;
        _call("claimFees", admin, abi.encodeCall(core.claimFees, ()), ok);
    }

    function pause(uint256 s) external {
        if (s % 3 != 0 || !_normal()) return;
        // Skip if within REPAUSE_COOLDOWN after last unpause
        uint256 lastUnpause = core.lastUnpauseTime();
        if (lastUnpause != 0 && block.timestamp < lastUnpause + core.REPAUSE_COOLDOWN()) {
            return;
        }
        bytes4[] memory ok = new bytes4[](1);
        ok[0] = DualPoolStaking.RepauseCooldownActive.selector;
        _call("pause", ops, abi.encodeCall(core.pause, ()), ok);
    }

    function unpause() external {
        if (!core.paused() || core.emergencyMode() || core.shutdownMode()) return;
        if (block.timestamp < core.unpauseAt()) vm.warp(core.unpauseAt());
        _call("unpause", admin, abi.encodeCall(core.unpause, ()), _none());
    }

    function emergencyAndShutdown(uint256 s) external {
        if (n < 80 || s % 4 != 0) return;
        if (!core.emergencyMode()) {
            _call("enableEmergencyMode", ops, abi.encodeCall(core.enableEmergencyMode, ()), _none());
        } else if (!core.shutdownMode()) {
            _call("activateShutdown", admin, abi.encodeCall(core.activateShutdown, ()), _none());
        }
    }

    function timeoutShutdown() external {
        if (!core.emergencyMode() || core.shutdownMode()) return;
        if (block.timestamp < core.emergencyAt() + core.EMERGENCY_MAX_DURATION()) {
            vm.warp(core.emergencyAt() + core.EMERGENCY_MAX_DURATION());
        }
        bytes4[] memory ok = new bytes4[](3);
        ok[0] = E.WrongState.selector;
        ok[1] = E.AlreadyShutDown.selector;
        ok[2] = E.EmergencyTimeoutNotReached.selector;
        _call("timeoutShutdown", address(this), abi.encodeCall(core.timeoutShutdown, ()), ok);
    }

    function finalize(uint256 s) external {
        if (!core.shutdownMode() || core.shutdownFinalized()) return;
        uint256 due = core.shutdownAt() + (s % 2 == 0 ? core.SHUTDOWN_GRACE_PERIOD() : core.SHUTDOWN_DEADLOCK_BYPASS());
        if (block.timestamp < due) vm.warp(due);
        bytes4[] memory ok = new bytes4[](1);
        ok[0] = E.StillStaked.selector;
        _call("forceShutdownFinalize", admin, abi.encodeCall(core.forceShutdownFinalize, ()), ok);
    }
}

contract DeepInvariantTest is BaseTest {
    DeepHandler internal h;

    function setUp() public override {
        super.setUp();
        vm.prank(alice);
        core.setFeeRecipient(treasury);
        address[] memory act = new address[](5);
        for (uint256 i; i < act.length; ++i) {
            act[i] = makeAddr(string.concat("actor", vm.toString(i)));
        }
        h = new DeepHandler(core, tokenA, tokenB, ops, alice, act);
        targetContract(address(h));
    }

    function afterInvariant() external view {
        h.report();
    }

    function _sumUser(Pool p) internal view returns (uint256 staked, uint256 booked, uint256 claimable) {
        PoolInfo memory info = core.getPool(p);
        for (uint256 i; i < h.actorsLength(); ++i) {
            address u = h.actors(i);
            (uint256 st, uint256 rw, uint256 paid) = p == Pool.A ? core.userInfoA(u) : core.userInfoB(u);
            staked += st;
            booked += rw;
            claimable += rw + Math.mulDiv(st, info.accRewardPerToken - paid, core.REWARD_PRECISION());
        }
    }

    /// forge-config: default.invariant.runs = 2000
    /// forge-config: default.invariant.depth = 150
    function invariant_noUnexpectedRevert() public view {
        assertEq(h.unexpected(), 0, string.concat("liveness failure in ", h.lastOp()));
    }

    /// forge-config: default.invariant.runs = 2000
    /// forge-config: default.invariant.depth = 150
    function invariant_solventAndConsistent() public view {
        PoolInfo memory a = core.getPool(Pool.A);
        PoolInfo memory b = core.getPool(Pool.B);
        uint256 actual = tokenB.balanceOf(address(core)) + a.badDebt + b.badDebt;
        uint256 required = b.totalStaked + a.totalPending + b.totalPending + a.availableRewards + b.availableRewards
            + core.unclaimedFeesB();
        assertGe(actual, required, "tokenB insolvent");
        assertGe(tokenA.balanceOf(address(core)), a.totalStaked, "tokenA principal");

        (uint256 sa, uint256 ba, uint256 ca) = _sumUser(Pool.A);
        (uint256 sb, uint256 bb, uint256 cb) = _sumUser(Pool.B);
        assertEq(sa, a.totalStaked, "sum stakedA");
        assertEq(sb, b.totalStaked, "sum stakedB");
        assertEq(ba, a.bookedUserRewards, "sum bookedA");
        assertEq(bb, b.bookedUserRewards, "sum bookedB");
        assertLe(ca, a.totalPending, "A: users' claimable exceeds pending");
        assertLe(cb, b.totalPending, "B: users' claimable exceeds pending");
    }

    /// forge-config: default.invariant.runs = 2000
    /// forge-config: default.invariant.depth = 150
    function invariant_noBadDebtAndScheduleFunded() public view {
        for (uint256 i; i < 2; ++i) {
            PoolInfo memory p = core.getPool(Pool(i));
            assertEq(p.badDebt, 0, "bad debt appeared");
            if (p.periodFinish > p.lastUpdateTime) {
                assertGe(p.availableRewards, p.rewardRate * (p.periodFinish - p.lastUpdateTime), "schedule underfunded");
            }
        }
    }
}
