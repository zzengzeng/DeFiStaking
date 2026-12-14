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

const rpcUrl = process.env.NEXT_PUBLIC_RPC_URL || targetChain.rpcUrls.default.http[0];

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
    ...(targetChain.id === anvil.id ? [{ groupName: "本地开发", wallets: [anvilDevWallet] }] : []),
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
