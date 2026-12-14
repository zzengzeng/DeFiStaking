import type { Wallet } from "@rainbow-me/rainbowkit";
import { createConnector } from "wagmi";
import { mock } from "wagmi/connectors";

/**
 * 仅本地 anvil 使用的"测试账户钱包"：anvil 的内置账户是解锁的，交易直接交给节点签名，
 * 不用安装 MetaMask、不用导入私钥就能完整体验。部署到测试网 / 主网时不会出现。
 */
export const DEV_ACCOUNT = "0x9965507D1a55bcC2695C58ba16FB37d819B0A4dc" as const; // anvil #5

const icon =
  "data:image/svg+xml;utf8," +
  encodeURIComponent(
    `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 28 28"><rect width="28" height="28" rx="8" fill="#7c5cff"/><path d="M8 19l6-10 6 10z" fill="white"/></svg>`,
  );

export const anvilDevWallet = (): Wallet => ({
  id: "anvil-dev",
  name: "Anvil 测试账户",
  iconUrl: icon,
  iconBackground: "#7c5cff",
  installed: true,
  createConnector: (walletDetails) =>
    createConnector((config) => ({
      ...mock({ accounts: [DEV_ACCOUNT], features: { reconnect: true } })(config),
      ...walletDetails,
    })),
});
