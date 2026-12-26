// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {BaseTest} from "./BaseTest.sol";
import {DualPoolStaking} from "../src/core/DualPoolStaking.sol";
import {Pool, PoolInfo} from "../src/StakeTypes.sol";
import {ShutdownHandler} from "./InvariantShutdownHandler.sol";
import {MockERC20} from "./mocks/MockERC20.sol";

/// @dev 在 ShutdownHandler 的随机操作之外，多一个“凭空扣掉合约里的 B 币”的动作，
///      用来制造“本金还够、但奖励账目有缺口”的局面（N13）。
contract SlashingShutdownHandler is ShutdownHandler {
    constructor(DualPoolStaking _core, IERC20 _tokenB, address _ops, address _admin, address[] memory _actors)
        ShutdownHandler(_core, _tokenB, _ops, _admin, _actors)
    {}

    /// 只扣“本金以外的那部分”余额：扣完后余额仍 >= totalStakedB，奖励账目出现缺口。
    function slashB(uint256 amt) external {
        uint256 bal = tokenB.balanceOf(address(core));
        uint256 principal = core.getPool(Pool.B).totalStaked;
        if (bal <= principal) return;
        amt = bound(amt, 1, bal - principal);
        MockERC20(address(tokenB)).burn(address(core), amt);
    }
}

/// @notice N13：不变量不光要检查“钱够不够”，还要检查“用户能不能把本金取出来”。
/// @dev 这里故意制造实物缺口，所以不放偿付类不变量（它们在这里必然不成立），
///      只检查退出能力。偿付类不变量仍由 InvariantShutdown.t.sol 负责。
contract InvariantShutdownExitTest is BaseTest {
    SlashingShutdownHandler internal handler;
    address[] internal actors;

    function setUp() public override {
        super.setUp();

        deal(address(tokenB), ops, 1_000_000e18);
        vm.startPrank(ops);
        tokenB.approve(address(core), 1_000_000e18);
        core.fundRewards(Pool.B, 1_000_000e18);
        vm.stopPrank();

        vm.prank(alice);
        core.scheduleRewards(Pool.B, 365 days);

        vm.prank(alice);
        core.setFeeRecipient(treasury);

        for (uint256 i; i < 4; ++i) {
            address addr = makeAddr(vm.toString(i));
            actors.push(addr);
            deal(address(tokenB), addr, 100_000e18);
        }

        handler = new SlashingShutdownHandler(core, IERC20(address(tokenB)), ops, alice, actors);
        targetContract(address(handler));
    }

    /// 停机后（未 finalize），只要合约里的 B 币够还全部本金，
    /// 任何还有持仓的用户取出自己的全部本金都必须成功。
    function invariant_shutdownPrincipalExitable() public {
        if (!core.shutdownMode() || core.shutdownFinalized()) return;
        if (tokenB.balanceOf(address(core)) < core.getPool(Pool.B).totalStaked) return;

        for (uint256 i; i < actors.length; ++i) {
            address user = actors[i];
            (uint256 staked,,) = core.userInfoB(user);
            if (staked == 0) continue;

            // 先存档，试着取一次，再读档：只检查“能不能取”，不真的改变状态
            uint256 snap = vm.snapshotState();
            vm.prank(user);
            try core.withdrawB(staked) {}
            catch (bytes memory reason) {
                emit log_named_address("exit blocked for", user);
                emit log_named_bytes("revert data", reason);
                fail();
            }
            vm.revertToState(snap);
        }
    }
}
