import type { Metadata } from "next";
import { Geist, Geist_Mono } from "next/font/google";
import { Header } from "@/components/Header";
import { TestnetBanner } from "@/components/TestnetBanner";
import { Providers } from "./providers";
import "./globals.css";

const geistSans = Geist({ variable: "--font-geist-sans", subsets: ["latin"] });
const geistMono = Geist_Mono({ variable: "--font-geist-mono", subsets: ["latin"] });

export const metadata: Metadata = {
  title: "DualPool Staking",
  description: "双池质押：质押 TokenA / TokenB，赚取 TokenB 奖励",
};

export default function RootLayout({ children }: LayoutProps<"/">) {
  return (
    <html lang="zh-CN" className={`${geistSans.variable} ${geistMono.variable} h-full antialiased`}>
      <body className="flex min-h-full flex-col">
        <Providers>
          <Header />
          <TestnetBanner />
          <main className="mx-auto w-full max-w-7xl flex-1 px-4 pb-16 pt-8">{children}</main>
          <footer className="border-t border-line/60 py-6 text-center text-xs text-muted">
            DualPool Staking · 非托管协议，请自行评估风险
          </footer>
        </Providers>
      </body>
    </html>
  );
}
