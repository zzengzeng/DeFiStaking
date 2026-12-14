// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Script, console2} from "forge-std/Script.sol";
import {TimelockController} from "@openzeppelin/contracts/governance/TimelockController.sol";

/// @title 通用治理提案脚本：对 Facade 的一次调用走时间锁 schedule / execute / cancel / status
/// @notice 地址从 deployments/<chainid>.json 读取；要调用的函数用 `cast calldata` 生成后放进 CALLDATA。
///
/// 环境变量：
///   CALLDATA   必填，对 Facade 的调用数据，例如：
///              cast calldata "setFees(uint256,uint256,uint256)" 1000 100 50
///   ACTION     schedule（默认） | execute | cancel | status
///   TIMELOCK   gov（默认，48h：参数、奖励、费用） | super（72h：模块、角色）
///   SALT       可选，bytes32，默认 0。同一个 CALLDATA 想重复提案时换一个 salt
///   FORCE      可选，默认 false。预检（假装现在执行）失败时默认拒绝排期，确有需要再设 true
///
/// 用法（签名账户用 --account / --private-key 传入，脚本本身不读私钥）：
///   预览（不发交易，打印给 Safe 用的 to / data）：
///     forge script script/gov/Propose.s.sol --rpc-url sepolia --sender <提案人地址>
///   测试网直接发出：
///     forge script script/gov/Propose.s.sol --rpc-url sepolia --account <keystore> --broadcast
contract Propose is Script {
    struct Ctx {
        TimelockController tl;
        address target;
        bytes data;
        bytes32 salt;
        bytes32 id;
        string tlName;
    }

    function run() external {
        Ctx memory c = _context();
        string memory action = vm.envOr("ACTION", string("schedule"));

        console2.log("Timelock:", c.tlName, address(c.tl));
        console2.log("Target (facade):", c.target);
        console2.log("Operation id:");
        console2.logBytes32(c.id);

        if (_eq(action, "schedule")) _schedule(c);
        else if (_eq(action, "execute")) _execute(c);
        else if (_eq(action, "cancel")) _cancel(c);
        else if (_eq(action, "status")) _status(c);
        else revert("ACTION must be schedule | execute | cancel | status");
    }

    function _schedule(Ctx memory c) internal {
        require(!c.tl.isOperation(c.id), "already scheduled: use another SALT or ACTION=status");
        uint256 delay = c.tl.getMinDelay();

        // 预检：假装时间锁现在就执行这笔调用，提前发现参数越界、权限不对等问题。
        // 只是提醒：48h 后链上状态可能变化，执行时仍可能失败。
        uint256 snap = vm.snapshotState();
        vm.prank(address(c.tl));
        (bool ok, bytes memory ret) = c.target.call(c.data);
        vm.revertToState(snap);
        if (!ok) {
            console2.log("Preflight FAILED: call would revert if executed now. Revert data:");
            console2.logBytes(ret);
            console2.log("First 4 bytes = error selector; list them with: forge inspect DualPoolAdminModule errors");
            // 默认拦下：提案排进时间锁后等 48h 才发现执行不了，白等一轮
            require(vm.envOr("FORCE", false), "preflight failed; set FORCE=true to schedule anyway");
        } else {
            console2.log("Preflight: call succeeds if executed now");
        }

        bytes memory scheduleData =
            abi.encodeCall(TimelockController.schedule, (c.target, 0, c.data, bytes32(0), c.salt, delay));
        console2.log("--- For Safe Transaction Builder ---");
        console2.log("to:   ", address(c.tl));
        console2.log("value: 0");
        console2.log("data:");
        console2.logBytes(scheduleData);

        vm.startBroadcast();
        c.tl.schedule(c.target, 0, c.data, bytes32(0), c.salt, delay);
        vm.stopBroadcast();

        console2.log("Scheduled. Executable after (unix):", block.timestamp + delay);
        console2.log("Delay (hours):", delay / 1 hours);
    }

    function _execute(Ctx memory c) internal {
        require(c.tl.isOperation(c.id), "not scheduled");
        require(!c.tl.isOperationDone(c.id), "already executed");
        uint256 eta = c.tl.getTimestamp(c.id);
        if (!c.tl.isOperationReady(c.id)) {
            console2.log("Not ready. Seconds left:", eta > block.timestamp ? eta - block.timestamp : 0);
            revert("operation not ready");
        }
        vm.startBroadcast();
        c.tl.execute(c.target, 0, c.data, bytes32(0), c.salt);
        vm.stopBroadcast();
        console2.log("Executed.");
    }

    function _cancel(Ctx memory c) internal {
        require(c.tl.isOperationPending(c.id), "not pending");
        vm.startBroadcast();
        c.tl.cancel(c.id);
        vm.stopBroadcast();
        console2.log("Cancelled.");
    }

    function _status(Ctx memory c) internal view {
        if (!c.tl.isOperation(c.id)) {
            console2.log("Status: not scheduled");
        } else if (c.tl.isOperationDone(c.id)) {
            console2.log("Status: executed");
        } else if (c.tl.isOperationReady(c.id)) {
            console2.log("Status: ready to execute");
        } else {
            uint256 eta = c.tl.getTimestamp(c.id);
            console2.log("Status: pending, seconds left:", eta - block.timestamp);
            console2.log("Executable after (unix):", eta);
        }
    }

    function _context() internal view returns (Ctx memory c) {
        string memory path = string.concat("./deployments/", vm.toString(block.chainid), ".json");
        string memory json = vm.readFile(path);

        c.tlName = vm.envOr("TIMELOCK", string("gov"));
        if (_eq(c.tlName, "gov")) {
            c.tl = TimelockController(payable(vm.parseJsonAddress(json, ".timelockGovernance")));
        } else if (_eq(c.tlName, "super")) {
            c.tl = TimelockController(payable(vm.parseJsonAddress(json, ".timelockSuper")));
        } else {
            revert("TIMELOCK must be gov | super");
        }

        c.target = vm.parseJsonAddress(json, ".facade");
        c.data = vm.envBytes("CALLDATA");
        require(c.data.length >= 4, "CALLDATA empty");
        c.salt = vm.envOr("SALT", bytes32(0));
        c.id = c.tl.hashOperation(c.target, 0, c.data, bytes32(0), c.salt);
    }

    function _eq(string memory a, string memory b) internal pure returns (bool) {
        return keccak256(bytes(a)) == keccak256(bytes(b));
    }
}
