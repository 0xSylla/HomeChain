"use client";

import Link from "next/link";
import { useAccount } from "wagmi";
import { ConnectButton } from "@rainbow-me/rainbowkit";

export default function Home() {
  const { isConnected } = useAccount();

  return (
    <div className="flex min-h-[70vh] flex-col items-center justify-center text-center">
      <h1 className="mb-4 text-6xl font-bold">
        Borrow Against <span className="text-green-400">Your Home</span>
      </h1>
      <p className="mb-8 max-w-2xl text-lg text-gray-400">
        Tokenize your property as an NFT, deposit it as collateral, and borrow
        GHO or USDC — with cross-chain liquidity powered by Chainlink CCIP.
      </p>

      {isConnected ? (
        <Link
          href="/onboard"
          className="rounded-xl bg-green-500 px-8 py-4 text-lg font-bold text-white transition-colors hover:bg-green-600"
        >
          Get Started
        </Link>
      ) : (
        <ConnectButton />
      )}

      <div className="mt-16 grid max-w-4xl grid-cols-3 gap-8">
        {[
          {
            title: "Tokenize",
            desc: "Mint an NFT backed by your property's appraised value with on-chain SVG art.",
          },
          {
            title: "Borrow",
            desc: "Choose GHO or USDC and borrow up to your LTV ratio with fuzzy-logic interest rates.",
          },
          {
            title: "Cross-Chain",
            desc: "Liquidity flows seamlessly between L1 and L2 via Chainlink CCIP.",
          },
        ].map((item) => (
          <div
            key={item.title}
            className="rounded-xl border border-gray-800 bg-gray-900 p-6"
          >
            <h3 className="mb-2 text-xl font-bold text-green-400">
              {item.title}
            </h3>
            <p className="text-sm text-gray-400">{item.desc}</p>
          </div>
        ))}
      </div>
    </div>
  );
}
