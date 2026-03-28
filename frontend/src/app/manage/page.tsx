"use client";

import { useState } from "react";
import {
  useAccount,
  useReadContract,
  useWriteContract,
  useWaitForTransactionReceipt,
} from "wagmi";
import { parseUnits } from "viem";
import { CONTRACTS } from "@/config/wagmi";
import { HOME_CHAIN_SPOKE_ABI } from "@/abi/HomeChainSpoke";
import { MOCK_PROPERTY_ORACLE_ABI } from "@/abi/MockPropertyOracle";
import { HealthFactorGauge } from "@/components/HealthFactorGauge";
import { ConnectButton } from "@rainbow-me/rainbowkit";

export default function ManagePage() {
  const { address, isConnected } = useAccount();
  const [repayAsset, setRepayAsset] = useState<"GHO" | "USDC">("USDC");
  const [repayAmount, setRepayAmount] = useState("");
  const [priceDropPct, setPriceDropPct] = useState(10);

  // Repay tx
  const {
    data: repayHash,
    writeContract: writeRepay,
    isPending: repayPending,
  } = useWriteContract();
  const { isLoading: repayConfirming, isSuccess: repaySuccess } =
    useWaitForTransactionReceipt({ hash: repayHash });

  // Simulate price drop tx
  const {
    data: simHash,
    writeContract: writeSim,
    isPending: simPending,
  } = useWriteContract();
  const { isLoading: simConfirming, isSuccess: simSuccess } =
    useWaitForTransactionReceipt({ hash: simHash });

  // Read position
  const { data: position } = useReadContract({
    address: CONTRACTS.homeChainSpoke,
    abi: HOME_CHAIN_SPOKE_ABI,
    functionName: "positions",
    args: address ? [address] : undefined,
    query: { enabled: !!address },
  });

  const tokenId = position ? Number(position[0]) : 0;

  // Read health factor
  const { data: healthFactor } = useReadContract({
    address: CONTRACTS.homeChainSpoke,
    abi: HOME_CHAIN_SPOKE_ABI,
    functionName: "healthFactor",
    args: address ? [address] : undefined,
    query: { enabled: !!address },
  });

  // Read debts
  const assetAddress = repayAsset === "GHO" ? CONTRACTS.gho : CONTRACTS.usdc;
  const assetDecimals = repayAsset === "GHO" ? 18 : 6;

  const { data: debt } = useReadContract({
    address: CONTRACTS.homeChainSpoke,
    abi: HOME_CHAIN_SPOKE_ABI,
    functionName: "getDebt",
    args: address ? [address, assetAddress] : undefined,
    query: { enabled: !!address },
  });

  // Read current oracle price
  const { data: oraclePrice } = useReadContract({
    address: CONTRACTS.oracle,
    abi: MOCK_PROPERTY_ORACLE_ABI,
    functionName: "getPriceUnsafe",
    args: tokenId ? [BigInt(tokenId)] : undefined,
    query: { enabled: tokenId > 0 },
  });

  const currentDebt = debt ? Number(debt) / 10 ** assetDecimals : 0;
  const hf = healthFactor ? Number(healthFactor) / 1e18 : Infinity;
  const currentPrice = oraclePrice ? Number(oraclePrice[0]) / 1e8 : 0;

  function handleRepay() {
    if (!repayAmount || Number(repayAmount) <= 0) return;
    writeRepay({
      address: CONTRACTS.homeChainSpoke,
      abi: HOME_CHAIN_SPOKE_ABI,
      functionName: "repay",
      args: [parseUnits(repayAmount, assetDecimals), assetAddress],
    });
  }

  function handleSimulatePriceDrop() {
    if (!oraclePrice || tokenId === 0) return;
    const newPrice = (BigInt(oraclePrice[0].toString()) * BigInt(100 - priceDropPct)) / 100n;
    writeSim({
      address: CONTRACTS.oracle,
      abi: MOCK_PROPERTY_ORACLE_ABI,
      functionName: "setPrice",
      args: [BigInt(tokenId), newPrice],
    });
  }

  if (!isConnected) {
    return (
      <div className="flex min-h-[60vh] flex-col items-center justify-center gap-4">
        <h2 className="text-2xl font-bold">Connect your wallet</h2>
        <ConnectButton />
      </div>
    );
  }

  if (tokenId === 0) {
    return (
      <div className="flex min-h-[60vh] flex-col items-center justify-center gap-4">
        <p className="text-lg text-gray-400">No active position.</p>
      </div>
    );
  }

  return (
    <div className="mx-auto max-w-2xl">
      <h1 className="mb-2 text-3xl font-bold">Manage Position</h1>
      <p className="mb-8 text-gray-400">
        Repay debt or simulate market conditions to test your position&apos;s resilience.
      </p>

      <div className="space-y-6">
        {/* Health Factor */}
        <HealthFactorGauge healthFactor={hf} />

        {/* Repay Section */}
        <div className="rounded-xl border border-gray-800 bg-gray-900 p-6">
          <h3 className="mb-4 text-lg font-bold">Repay Debt</h3>

          <div className="mb-4 flex overflow-hidden rounded-lg border border-gray-700">
            {(["GHO", "USDC"] as const).map((a) => (
              <button
                key={a}
                onClick={() => {
                  setRepayAsset(a);
                  setRepayAmount("");
                }}
                className={`flex-1 py-2 text-center text-sm font-bold transition-colors ${
                  repayAsset === a
                    ? "bg-gray-700 text-white"
                    : "text-gray-500 hover:bg-gray-800"
                }`}
              >
                {a}
              </button>
            ))}
          </div>

          <div className="mb-2 flex justify-between text-sm">
            <span className="text-gray-400">Outstanding</span>
            <span className="text-white">
              ${currentDebt.toLocaleString(undefined, { minimumFractionDigits: 2 })}
            </span>
          </div>

          <div className="mb-4 flex gap-2">
            <input
              type="number"
              value={repayAmount}
              onChange={(e) => setRepayAmount(e.target.value)}
              placeholder="0.00"
              className="flex-1 rounded-lg border border-gray-700 bg-gray-800 px-4 py-3 text-white placeholder-gray-500 focus:border-green-400 focus:outline-none"
            />
            <button
              onClick={() => setRepayAmount(currentDebt.toString())}
              className="rounded-lg border border-gray-700 bg-gray-800 px-4 py-3 text-sm text-gray-400 hover:text-white"
            >
              MAX
            </button>
          </div>

          <button
            onClick={handleRepay}
            disabled={repayPending || repayConfirming || !repayAmount}
            className="w-full rounded-lg bg-green-500 py-3 font-bold text-white transition-colors hover:bg-green-600 disabled:cursor-not-allowed disabled:opacity-50"
          >
            {repayPending
              ? "Confirm in Wallet..."
              : repayConfirming
                ? "Repaying..."
                : `Repay ${repayAmount || "0"} ${repayAsset}`}
          </button>

          {repaySuccess && (
            <div className="mt-3 rounded-lg border border-green-500/30 bg-green-500/10 p-3 text-center text-sm text-green-400">
              Repayment successful!
            </div>
          )}
        </div>

        {/* Simulate Price Drop — the "wow" demo feature */}
        <div className="rounded-xl border border-red-500/30 bg-red-500/5 p-6">
          <h3 className="mb-2 text-lg font-bold text-red-400">
            Simulate Price Drop
          </h3>
          <p className="mb-4 text-sm text-gray-400">
            Manually trigger an oracle price drop to watch your health factor degrade
            in real time. Great for demos.
          </p>

          <div className="mb-2 text-sm text-gray-400">
            Current Oracle Price:{" "}
            <span className="font-bold text-white">
              ${currentPrice.toLocaleString()}
            </span>
          </div>

          <div className="mb-4">
            <div className="mb-1 flex justify-between text-sm">
              <span className="text-gray-400">Price Drop</span>
              <span className="font-bold text-red-400">-{priceDropPct}%</span>
            </div>
            <input
              type="range"
              min="5"
              max="50"
              step="5"
              value={priceDropPct}
              onChange={(e) => setPriceDropPct(Number(e.target.value))}
              className="w-full accent-red-500"
            />
            <div className="mt-1 flex justify-between text-xs text-gray-500">
              <span>-5%</span>
              <span>-25%</span>
              <span>-50%</span>
            </div>
          </div>

          <div className="mb-4 rounded-lg border border-gray-700 bg-gray-800/50 p-3 text-sm">
            <div className="flex justify-between">
              <span className="text-gray-400">New Price</span>
              <span className="text-white">
                ${((currentPrice * (100 - priceDropPct)) / 100).toLocaleString()}
              </span>
            </div>
            <div className="flex justify-between">
              <span className="text-gray-400">Projected HF</span>
              <span
                className={`font-bold ${
                  (hf * (100 - priceDropPct)) / 100 < 1
                    ? "text-red-400"
                    : "text-yellow-400"
                }`}
              >
                {((hf * (100 - priceDropPct)) / 100).toFixed(2)}
              </span>
            </div>
          </div>

          <button
            onClick={handleSimulatePriceDrop}
            disabled={simPending || simConfirming}
            className="w-full rounded-lg border border-red-500 bg-red-500/10 py-3 font-bold text-red-400 transition-colors hover:bg-red-500/20 disabled:cursor-not-allowed disabled:opacity-50"
          >
            {simPending
              ? "Confirm in Wallet..."
              : simConfirming
                ? "Updating Oracle..."
                : `Simulate -${priceDropPct}% Price Drop`}
          </button>

          {simSuccess && (
            <div className="mt-3 rounded-lg border border-red-500/30 bg-red-500/10 p-3 text-center text-sm text-red-400">
              Oracle price updated! Refresh to see new health factor.
            </div>
          )}
        </div>
      </div>
    </div>
  );
}
