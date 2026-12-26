// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Script, console2} from "forge-std/Script.sol";
import {TimelockController} from "@openzeppelin/contracts/governance/TimelockController.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IDualPoolStakingAdmin} from "../../src/interfaces/IDualPoolStakingAdmin.sol";

/// @title 通用治理提案脚本：时间锁 schedule / execute / cancel / status
/// @notice 地址从 deployments/<chainid>.json 读取。
///
/// 两种模式（MODE）：
///   single（默认）    对 Facade 的一次调用，调用数据放进 CALLDATA，例如：
///                     cast calldata "setFees(uint256,uint256,uint256)" 1000 100 50
///   resolveBadDebt    补坏账：脚本自动拼两笔调用，走 scheduleBatch / executeBatch
///                       [0] tokenB.approve(core, AMOUNT)   时间锁授权 core 划走代币 B
///                       [1] facade.resolveBadDebt(AMOUNT)  core 从时间锁划走 AMOUNT 还坏账
///                     执行前时间锁地址上必须已有 >= AMOUNT 的代币 B。
///
/// 环境变量：
///   MODE       single（默认） | resolveBadDebt
///   CALLDATA   single 模式必填
///   AMOUNT     resolveBadDebt 模式必填，代币 B 最小单位（18 位小数时 10 个 = 10000000000000000000）
///   ACTION     schedule（默认） | execute | cancel | status
///   TIMELOCK   gov（默认，48h：参数、奖励、费用、补坏账） | super（72h：模块、角色）
///   SALT       可选，bytes32，默认 0。同样的调用想重复提案时换一个 salt
///   FORCE      可选，默认 false。预检失败时默认拒绝排期，确有需要再设 true
///
/// 用法（签名账户用 --account / --private-key 传入，脚本本身不读私钥）：
///   预览（不发交易，打印给 Safe 用的 to / data）：
///     forge script script/gov/Propose.s.sol --rpc-url sepolia --sender <提案人地址>
///   测试网直接发出：
///     forge script script/gov/Propose.s.sol --rpc-url sepolia --account <keystore> --broadcast
contract Propose is Script {
    struct Ctx {
        TimelockController tl;
        string tlName;
        bool isBatch; // false：单笔 schedule/execute；true：scheduleBatch/executeBatch
        address[] targets;
        uint256[] values;
        bytes[] datas;
        bytes32 salt;
        bytes32 id;
        // 仅 resolveBadDebt 模式使用
        address tokenB;
        uint256 amount;
    }

    function run() external {
        Ctx memory c = _context();
        string memory action = vm.envOr("ACTION", string("schedule"));

        console2.log("Timelock:", c.tlName, address(c.tl));
        console2.log("Batch:", c.isBatch);
        for (uint256 i = 0; i < c.targets.length; i++) {
            console2.log("Call", i, "target:", c.targets[i]);
            console2.logBytes(c.datas[i]);
        }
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
        bool force = vm.envOr("FORCE", false);

        // 补坏账：时间锁里没有足够的代币 B，执行时一定失败，排期前就拦下
        if (c.tokenB != address(0)) {
            uint256 bal = IERC20(c.tokenB).balanceOf(address(c.tl));
            console2.log("Timelock tokenB balance:", bal);
            console2.log("Required AMOUNT:        ", c.amount);
            if (bal < c.amount) {
                console2.log("WARNING: timelock does not hold enough tokenB yet; fund it before execute");
                require(force, "timelock lacks tokenB; fund it first or set FORCE=true");
            }
        }

        // 预检：假装时间锁现在就按顺序执行全部调用（在同一个快照里，第二笔能看到第一笔的 approve）。
        // 只是提醒：48h 后链上状态可能变化，执行时仍可能失败。
        uint256 snap = vm.snapshotState();
        bool ok = true;
        bytes memory ret;
        uint256 failedAt;
        for (uint256 i = 0; i < c.targets.length; i++) {
            vm.prank(address(c.tl));
            (ok, ret) = c.targets[i].call{value: c.values[i]}(c.datas[i]);
            if (!ok) {
                failedAt = i;
                break;
            }
        }
        vm.revertToState(snap);
        if (!ok) {
            console2.log("Preflight FAILED at call", failedAt, "- revert data:");
            console2.logBytes(ret);
            console2.log("First 4 bytes = error selector; list them with: forge inspect DualPoolAdminModule errors");
            // 默认拦下：提案排进时间锁后等 48h 才发现执行不了，白等一轮
            require(force, "preflight failed; set FORCE=true to schedule anyway");
        } else {
            console2.log("Preflight: all calls succeed if executed now");
        }

        bytes memory scheduleData = c.isBatch
            ? abi.encodeCall(
                TimelockController.scheduleBatch, (c.targets, c.values, c.datas, bytes32(0), c.salt, delay)
            )
            : abi.encodeCall(
                    TimelockController.schedule, (c.targets[0], c.values[0], c.datas[0], bytes32(0), c.salt, delay)
                );
        console2.log("--- For Safe Transaction Builder ---");
        console2.log("to:   ", address(c.tl));
        console2.log("value: 0");
        console2.log("data:");
        console2.logBytes(scheduleData);

        vm.startBroadcast();
        if (c.isBatch) {
            c.tl.scheduleBatch(c.targets, c.values, c.datas, bytes32(0), c.salt, delay);
        } else {
            c.tl.schedule(c.targets[0], c.values[0], c.datas[0], bytes32(0), c.salt, delay);
        }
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
        if (c.isBatch) {
            c.tl.executeBatch(c.targets, c.values, c.datas, bytes32(0), c.salt);
        } else {
            c.tl.execute(c.targets[0], c.values[0], c.datas[0], bytes32(0), c.salt);
        }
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

        c.salt = vm.envOr("SALT", bytes32(0));
        address facade = vm.parseJsonAddress(json, ".facade");
        string memory mode = vm.envOr("MODE", string("single"));

        if (_eq(mode, "single")) {
            bytes memory data = vm.envBytes("CALLDATA");
            require(data.length >= 4, "CALLDATA empty");
            c.targets = new address[](1);
            c.values = new uint256[](1);
            c.datas = new bytes[](1);
            c.targets[0] = facade;
            c.datas[0] = data;
            // 单笔仍用 hashOperation：已经排期的老提案 id 不变
            c.id = c.tl.hashOperation(facade, 0, data, bytes32(0), c.salt);
        } else if (_eq(mode, "resolveBadDebt")) {
            // Facade.resolveBadDebt 只允许治理时间锁调用，付款人也固定是它
            require(_eq(c.tlName, "gov"), "resolveBadDebt must use TIMELOCK=gov");
            c.amount = vm.envUint("AMOUNT");
            require(c.amount > 0, "AMOUNT is zero");
            c.tokenB = vm.parseJsonAddress(json, ".tokenB");
            // 被授权方必须是 core：admin 模块在 core 里 delegatecall 执行，safeTransferFrom 的调用者是 core
            address core = vm.parseJsonAddress(json, ".core");

            c.isBatch = true;
            c.targets = new address[](2);
            c.values = new uint256[](2);
            c.datas = new bytes[](2);
            c.targets[0] = c.tokenB;
            c.datas[0] = abi.encodeCall(IERC20.approve, (core, c.amount));
            c.targets[1] = facade;
            c.datas[1] = abi.encodeCall(IDualPoolStakingAdmin.resolveBadDebt, (c.amount));
            c.id = c.tl.hashOperationBatch(c.targets, c.values, c.datas, bytes32(0), c.salt);
        } else {
            revert("MODE must be single | resolveBadDebt");
        }
    }

    function _eq(string memory a, string memory b) internal pure returns (bool) {
        return keccak256(bytes(a)) == keccak256(bytes(b));
    }
}
