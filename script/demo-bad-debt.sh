#!/usr/bin/env bash
# 补坏账演示（修复指南 N11 验收）：在本地 anvil 上造出坏账，再用 script/gov/Propose.s.sol
# 的 MODE=resolveBadDebt 走完 "时间锁 approve TokenB + 门面 resolveBadDebt" 整批提案。
#
# 为什么要改存储：坏账在正常流程中不可达（PRD 决策 L-4），所以这里用 anvil_setStorageAt
# 把某个池子的 badDebt 和 totalPending 同时加上 AMOUNT，等同测试里的 _seedDebt。
# 两个值必须一起加，否则违反 badDebt <= totalPending，后续调用会回滚 DebtExceedsPending。
# 造出来的这部分 pending 没有对应任何用户，只能用于本地演示，跑完请重启 anvil。
#
# 用法（仓库根目录）：
#   1. 另开一个终端：anvil --block-time 2
#   2. bash script/local-demo.sh
#   3. bash script/demo-bad-debt.sh [A|B] [金额，单位 TKB，默认 10]
#
# 下面的私钥是 anvil 内置的公开测试账户，只能用于本地链，脚本也会检查 chain id 必须是 31337。
set -euo pipefail

RPC="${RPC:-http://127.0.0.1:8545}"
POOL="${1:-A}"
AMOUNT_TKB="${2:-10}"

PK_DEPLOYER=0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80 # anvil #0：mint 测试币、执行提案（执行者已开放）
PK_GOV=0x59c6995e998f97a5a0044966f0945389dc9e86dae88c7a8412f4603b6b78690d      # anvil #1：治理时间锁提案人

die() { echo "✘ $*" >&2; exit 1; }
ok() { echo "  ✔ $*"; }
# 大数运算交给 node 的 BigInt（bash 整数只有 64 位，10e18 就会溢出）
big() { node -e "console.log(String($1))"; }
# cast 输出大数时会带 "[1e19]" 之类的注释，只取第一段
num() { awk '{print $1}'; }

# ---------- 0. 前置检查 ----------
[ "$(cast chain-id --rpc-url "$RPC")" = "31337" ] || die "只能在本地 anvil（chain id 31337）上运行"
[ -f deployments/31337.json ] || die "找不到 deployments/31337.json，请先运行 bash script/local-demo.sh"
case "$POOL" in
  A) IDX=0 ;;
  B) IDX=1 ;;
  *) die "池子参数只能是 A 或 B" ;;
esac

jget() { node -e "console.log(require('./deployments/31337.json')['$1'])"; }
CORE=$(jget core)
FACADE=$(jget facade)
TL_GOV=$(jget timelockGovernance)
TOKEN_B=$(jget tokenB)
[ "$(cast code --rpc-url "$RPC" "$CORE")" != "0x" ] || die "Core $CORE 上没有合约：anvil 重启过？请重新运行 local-demo.sh"

AMOUNT=$(cast to-wei "$AMOUNT_TKB") # MockERC20 为 18 位小数
echo "▶ 地址：Core $CORE / Facade $FACADE / 治理时间锁 $TL_GOV / TKB $TOKEN_B"
echo "  目标：Pool $POOL 造 $AMOUNT_TKB TKB 坏账，再经时间锁补上"

# ---------- 1. 从编译产物读槽位（改了合约也不会写错位置） ----------
echo "▶ 读取 DualPoolStaking 存储布局"
read -r SLOT_DEBT SLOT_PENDING < <(forge inspect DualPoolStaking storageLayout --json 2>/dev/null | node -e '
  let s = "";
  process.stdin.on("data", d => (s += d)).on("end", () => {
    const L = JSON.parse(s);
    const p = L.storage.find(x => x.label === process.argv[1]);
    if (!p) { console.error("storage layout 里没有 " + process.argv[1]); process.exit(1); }
    const m = name => {
      const f = L.types[p.type].members.find(x => x.label === name);
      if (!f || f.offset !== 0) { console.error("找不到整槽字段 " + name); process.exit(1); }
      return BigInt(p.slot) + BigInt(f.slot);
    };
    console.log(String(m("badDebt")), String(m("totalPending")));
  });
' "pool$POOL")
[ -n "${SLOT_DEBT:-}" ] || die "读取存储布局失败（合约能编译通过吗？试试 forge build）"
ok "pool$POOL.badDebt = slot $SLOT_DEBT，pool$POOL.totalPending = slot $SLOT_PENDING"

readSlot() { cast to-dec "$(cast storage --rpc-url "$RPC" "$CORE" "$1")"; }
writeSlot() { cast rpc --rpc-url "$RPC" anvil_setStorageAt "$CORE" "$(cast to-hex "$1")" "$(cast to-uint256 "$2")" >/dev/null; }

# ---------- 2. 造坏账 ----------
DEBT0=$(readSlot "$SLOT_DEBT")
PENDING0=$(readSlot "$SLOT_PENDING")
echo "▶ 造坏账（改存储前：badDebt=$DEBT0，totalPending=$PENDING0）"
writeSlot "$SLOT_DEBT" "$(big "${DEBT0}n + ${AMOUNT}n")"
writeSlot "$SLOT_PENDING" "$(big "${PENDING0}n + ${AMOUNT}n")"
DEBT1=$(readSlot "$SLOT_DEBT")
[ "$DEBT1" = "$(big "${DEBT0}n + ${AMOUNT}n")" ] || die "写入 badDebt 失败"
ok "badDebt=$DEBT1，totalPending=$(readSlot "$SLOT_PENDING")"

# 行为确认：有坏账时排期奖励必须被 BadDebtExists 拦下（以时间锁身份做 eth_call，不发交易）
BDE_SEL=$(cast sig "BadDebtExists()")
OUT=$(cast call --rpc-url "$RPC" --from "$TL_GOV" "$FACADE" "scheduleRewards(uint8,uint256)" "$IDX" 2592000 2>&1 || true)
if echo "$OUT" | grep -qiE "$BDE_SEL|BadDebtExists"; then
  ok "scheduleRewards 被 BadDebtExists 拦下，合约已进入有坏账状态"
else
  echo "  ! 没看到预期的 BadDebtExists（$BDE_SEL），cast 输出：$OUT"
fi

# ---------- 3. 给治理时间锁准备 TKB ----------
echo "▶ 给治理时间锁 mint $AMOUNT_TKB TKB（补坏账的钱由时间锁出）"
cast send --rpc-url "$RPC" --private-key "$PK_DEPLOYER" "$TOKEN_B" "mint(address,uint256)" "$TL_GOV" "$AMOUNT" >/dev/null
balB() { cast call --rpc-url "$RPC" "$TOKEN_B" "balanceOf(address)(uint256)" "$1" | num; }
TL_BAL0=$(balB "$TL_GOV")
CORE_BAL0=$(balB "$CORE")
ok "时间锁 TKB=$TL_BAL0，Core TKB=$CORE_BAL0"

# ---------- 4. 用 Propose.s.sol 排期整批提案 ----------
SALT=$(cast to-uint256 "$(date +%s)") # 每次运行换一个 salt，脚本可以重复跑
propose() {
  MODE=resolveBadDebt AMOUNT="$AMOUNT" SALT="$SALT" ACTION="$1" \
    forge script script/gov/Propose.s.sol:Propose --rpc-url "$RPC" "${@:2}"
}
echo "▶ 排期：MODE=resolveBadDebt ACTION=schedule（SALT=$SALT）"
propose schedule --private-key "$PK_GOV" --broadcast
ok "已排期"

echo "▶ 负面检查：延迟没到就执行，应当被拒绝"
if propose execute --private-key "$PK_DEPLOYER" --broadcast >/dev/null 2>&1; then
  die "延迟未到却执行成功了"
fi
ok "延迟未到，执行被拒绝"

# ---------- 5. 快进并执行 ----------
DELAY=$(cast call --rpc-url "$RPC" "$TL_GOV" "getMinDelay()(uint256)" | num)
echo "▶ 本地链快进 $DELAY 秒"
cast rpc --rpc-url "$RPC" evm_increaseTime "$DELAY" >/dev/null
cast rpc --rpc-url "$RPC" evm_mine >/dev/null

echo "▶ 执行：ACTION=execute"
propose execute --private-key "$PK_DEPLOYER" --broadcast
ok "已执行"

# ---------- 6. 核对结果 ----------
echo "▶ 核对结果"
DEBT2=$(readSlot "$SLOT_DEBT")
[ "$DEBT2" = "$DEBT0" ] || die "badDebt 应回到 $DEBT0，实际 $DEBT2"
ok "pool$POOL.badDebt：$DEBT1 → $DEBT2"

TL_BAL1=$(balB "$TL_GOV")
CORE_BAL1=$(balB "$CORE")
[ "$TL_BAL1" = "$(big "${TL_BAL0}n - ${AMOUNT}n")" ] || die "时间锁 TKB 应减少 $AMOUNT，实际 $TL_BAL0 → $TL_BAL1"
[ "$CORE_BAL1" = "$(big "${CORE_BAL0}n + ${AMOUNT}n")" ] || die "Core TKB 应增加 $AMOUNT，实际 $CORE_BAL0 → $CORE_BAL1"
ok "时间锁 TKB：$TL_BAL0 → $TL_BAL1；Core TKB：$CORE_BAL0 → $CORE_BAL1"

ALLOW=$(cast call --rpc-url "$RPC" "$TOKEN_B" "allowance(address,address)(uint256)" "$TL_GOV" "$CORE" | num)
[ "$ALLOW" = "0" ] || die "时间锁对 Core 的授权应已用完，实际剩 $ALLOW"
ok "时间锁对 Core 的授权已用完（allowance=0）"

echo "✔ 补坏账流程走通。造出来的 pending 没有对应用户，请重启 anvil 再做其他演示。"
