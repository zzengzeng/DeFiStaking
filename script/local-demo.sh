#!/usr/bin/env bash
# 本地演示环境：在 anvil 上部署测试代币 + 整套协议，注资并通过 48h Timelock 排期奖励，
# 最后把 Core 地址写入 frontend/.env.local。
#
# 用法（仓库根目录）：
#   1. 另开一个终端：anvil --block-time 2
#   2. bash script/local-demo.sh [你的钱包地址]
#
# 下面的私钥是 anvil 内置的公开测试账户，人人都知道，只能用于本地链，绝不能用于真实网络。
set -euo pipefail

RPC="${RPC:-http://127.0.0.1:8545}"
USER_ADDR="${1:-}"

PK_DEPLOYER=0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80 # anvil #0
PK_GOV=0x59c6995e998f97a5a0044966f0945389dc9e86dae88c7a8412f4603b6b78690d      # anvil #1
PK_OPS=0x7c852118294e51e653712a81e05800f419141751be58f605c371e15141b007a6      # anvil #3
GOV=$(cast wallet address "$PK_GOV")
SUPER=$(cast wallet address 0x5de4111afa1a4b94908f83103eb1f1706367c2e68ca870fc3fb9a804cdab365a) # anvil #2
OPS=$(cast wallet address "$PK_OPS")
TREASURY=$(cast wallet address 0x47e179ec197488593b187f80a00eb0da91f1b9d0b13f8733639f19c30a34926a) # anvil #4

E18=000000000000000000
send() { cast send --rpc-url "$RPC" "$@" >/dev/null; }

echo "▶ 编译合约"
forge build >/dev/null

echo "▶ 部署测试代币"
deploy_token() {
  forge create test/mocks/MockERC20.sol:MockERC20 --rpc-url "$RPC" --private-key "$PK_DEPLOYER" --broadcast \
    --constructor-args "$1" "$2" 18 | awk '/Deployed to:/ {print $3}'
}
TOKEN_A=$(deploy_token "Token Alpha" TKA)
TOKEN_B=$(deploy_token "Token Beta" TKB)
echo "  TKA: $TOKEN_A"
echo "  TKB: $TOKEN_B"

echo "▶ 部署协议（DeployDualPool）"
OUT=$(PRIVATE_KEY=$PK_DEPLOYER TOKEN_A=$TOKEN_A TOKEN_B=$TOKEN_B \
  REWARD_RATE_CAP_SUPPLY=1000000000$E18 UNPAUSE_COOLDOWN=86400 \
  TIMELOCK_GOV_PROPOSER=$GOV TIMELOCK_SUPER_PROPOSER=$SUPER OPERATOR=$OPS TREASURY=$TREASURY \
  MAX_TVL_CAP_A=50000$E18 MAX_TVL_CAP_B=50000$E18 MIN_STAKE_A=1$E18 MIN_STAKE_B=1$E18 MIN_CLAIM=10000000000000000 \
  forge script script/DeployDualPool.s.sol:DeployDualPool --rpc-url "$RPC" --broadcast 2>&1)
CORE=$(echo "$OUT" | awk '/Core \(DualPoolStaking\):/ {print $NF}')
FACADE=$(echo "$OUT" | awk '/Facade:/ {print $NF}')
TL_GOV=$(echo "$OUT" | awk '/TimelockGovernance \(48h\):/ {print $NF}')
if [ -z "$CORE" ]; then echo "$OUT"; echo "部署失败"; exit 1; fi
echo "  Core:   $CORE"
echo "  Facade: $FACADE"

echo "▶ 运维多签注资两个池子（各 3,000 TKB）"
send "$TOKEN_B" "mint(address,uint256)" "$OPS" 6000$E18 --private-key "$PK_DEPLOYER"
send "$TOKEN_B" "approve(address,uint256)" "$CORE" 6000$E18 --private-key "$PK_OPS"
send "$CORE" "fundRewards(uint8,uint256)" 0 3000$E18 --private-key "$PK_OPS"
send "$CORE" "fundRewards(uint8,uint256)" 1 3000$E18 --private-key "$PK_OPS"

echo "▶ 治理多签提案：两个池子各排期 30 天（48h Timelock）"
ZERO=0x0000000000000000000000000000000000000000000000000000000000000000
DATA_A=$(cast calldata "scheduleRewards(uint8,uint256)" 0 2592000)
DATA_B=$(cast calldata "scheduleRewards(uint8,uint256)" 1 2592000)
for DATA in "$DATA_A" "$DATA_B"; do
  send "$TL_GOV" "schedule(address,uint256,bytes,bytes32,bytes32,uint256)" "$FACADE" 0 "$DATA" $ZERO $ZERO 172800 \
    --private-key "$PK_GOV"
done

echo "▶ 本地链快进 48 小时，执行提案"
cast rpc --rpc-url "$RPC" evm_increaseTime 172800 >/dev/null
cast rpc --rpc-url "$RPC" evm_mine >/dev/null
for DATA in "$DATA_A" "$DATA_B"; do
  send "$TL_GOV" "execute(address,uint256,bytes,bytes32,bytes32)" "$FACADE" 0 "$DATA" $ZERO $ZERO \
    --private-key "$PK_DEPLOYER"
done

if [ -n "$USER_ADDR" ]; then
  echo "▶ 给 $USER_ADDR 发测试币和 gas"
  send "$TOKEN_A" "mint(address,uint256)" "$USER_ADDR" 10000$E18 --private-key "$PK_DEPLOYER"
  send "$TOKEN_B" "mint(address,uint256)" "$USER_ADDR" 10000$E18 --private-key "$PK_DEPLOYER"
  cast rpc --rpc-url "$RPC" anvil_setBalance "$USER_ADDR" 0x56BC75E2D63100000 >/dev/null # 100 ETH
fi

# 本地地址簿（已 gitignore）：供 script/gov/Propose.s.sol 等脚本读取
TL_SUPER=$(cast call --rpc-url "$RPC" "$FACADE" "timelockSuper()(address)")
mkdir -p deployments
cat > deployments/31337.json <<EOF
{
  "chainId": 31337,
  "startBlock": 0,
  "core": "$CORE",
  "facade": "$FACADE",
  "timelockGovernance": "$TL_GOV",
  "timelockSuper": "$TL_SUPER",
  "tokenA": "$TOKEN_A",
  "tokenB": "$TOKEN_B"
}
EOF

cat > frontend/.env.local <<EOF
NEXT_PUBLIC_CHAIN=local
NEXT_PUBLIC_RPC_URL=$RPC
NEXT_PUBLIC_CORE_ADDRESS=$CORE
NEXT_PUBLIC_ENABLE_FAUCET=true
NEXT_PUBLIC_START_BLOCK=0
EOF
echo "✔ 完成，已写入 deployments/31337.json 和 frontend/.env.local。运行：cd frontend && npm run dev"
