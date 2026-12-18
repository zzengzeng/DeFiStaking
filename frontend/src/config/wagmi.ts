import { connectorsForWallets } from "@rainbow-me/rainbowkit";
import {
  coinbaseWallet,
  injectedWallet,
  metaMaskWallet,
  rabbyWallet,
  walletConnectWallet,
} from "@rainbow-me/rainbowkit/wallets";
import { createConfig, http } from "wagmi";
import { anvil, sepolia } from "wagmi/chains";
import { anvilDevWallet } from "./devWallet";

/**
 * 链配置：通过 NEXT_PUBLIC_CHAIN 选择 local（anvil）或 sepolia。
 * 前端只需要 Core 地址：TokenA / TokenB 地址从 Core 链上读取，避免两处配置不一致。
 */
const chainName = process.env.NEXT_PUBLIC_CHAIN ?? "local";
export const targetChain = chainName === "sepolia" ? sepolia : anvil;

export const rpcUrl =
  process.env.NEXT_PUBLIC_RPC_URL || targetChain.rpcUrls.default.http[0];

/**
 * 读取历史日志（eth_getLogs）用的 RPC，可与主 RPC 分开。
 * 很多免费 RPC 对 eth_getLogs 的区块范围限制很严（例如 Alchemy 免费版只允许约 10 个区块），
 * 「我的仓位」「治理」页需要从部署区块一路查到最新，所以单独配一个范围宽松的节点。
 * 未配置时沿用主 RPC。真实项目通常用 The Graph / 自建索引替代这一步。
 */
export const logsRpcUrl = process.env.NEXT_PUBLIC_LOGS_RPC_URL || rpcUrl;

// WalletConnect 需要在 cloud.reown.com 申请 projectId；没有配置时只启用浏览器插件钱包。
const projectId = process.env.NEXT_PUBLIC_WC_PROJECT_ID ?? "";

const connectors = connectorsForWallets(
  [
    {
      groupName: "推荐",
      wallets: projectId
        ? [metaMaskWallet, rabbyWallet, coinbaseWallet, walletConnectWallet]
        : [injectedWallet, rabbyWallet, coinbaseWallet],
    },
    ...(targetChain.id === anvil.id
      ? [{ groupName: "本地开发", wallets: [anvilDevWallet] }]
      : []),
  ],
  { appName: "DualPool Staking", projectId: projectId || "local-dev" },
);

export const wagmiConfig = createConfig({
  chains: [targetChain],
  connectors,
  // 两条链都给 transport（类型要求），实际只启用 targetChain
  transports: {
    [anvil.id]: http(targetChain.id === anvil.id ? rpcUrl : undefined),
    [sepolia.id]: http(targetChain.id === sepolia.id ? rpcUrl : undefined),
  },
  ssr: true,
});

declare module "wagmi" {
  interface Register {
    config: typeof wagmiConfig;
  }
}
