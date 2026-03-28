"use client";

import { useState, useMemo } from "react";
import {
  useAccount,
  useReadContract,
  useWriteContract,
  useWaitForTransactionReceipt,
} from "wagmi";
import { parseUnits } from "viem";
import { CONTRACTS } from "@/config/wagmi";
import { HOME_CHAIN_SPOKE_ABI } from "@/abi/HomeChainSpoke";
import { PROPERTY_NFT_ABI } from "@/abi/PropertyNFT";
import { HealthFactorGauge } from "@/components/HealthFactorGauge";
import { ConnectButton } from "@rainbow-me/rainbowkit";

type Asset = "GHO" | "USDC";

export default function BorrowPage() {
  const { address, isConnected } = useAccount();
  const [asset, setAsset] = useState<Asset>("USDC");
  const [amount, setAmount] = useState("");
  const [sliderPct, setSliderPct] = useState(0);

  const { data: hash, writeContract, isPending } = useWriteContract();
  const { isLoading: isConfirming, isSuccess } = useWaitForTransactionReceipt({ hash });

  // Read position
  const { data: position } = useReadContract({
    address: CONTRACTS.homeChainSpoke,
    abi: HOME_CHAIN_SPOKE_ABI,
    functionName: "positions",
    args: address ? [address] : undefined,
    query: { enabled: !!address },
  });

  const tokenId = position ? Number(position[0]) : 0;

  // Read property data for max borrow calc
  const { data: propertyData } = useReadContract({
    address: CONTRACTS.propertyNFT,
    abi: PROPERTY_NFT_ABI,
    functionName: "properties",
    args: tokenId ? [BigInt(tokenId)] : undefined,
    query: { enabled: tokenId > 0 },
  });

  // Read current health factor
  const { data: currentHF } = useReadContract({
    address: CONTRACTS.homeChainSpoke,
    abi: HOME_CHAIN_SPOKE_ABI,
    functionName: "healthFactor",
    args: address ? [address] : undefined,
    query: { enabled: !!address },
  });

  // Read current debt
  const assetAddress = asset === "GHO" ? CONTRACTS.gho : CONTRACTS.usdc;
  const assetDecimals = asset === "GHO" ? 18 : 6;

  const { data: currentDebt } = useReadContract({
    address: CONTRACTS.homeChainSpoke,
    abi: HOME_CHAIN_SPOKE_ABI,
    functionName: "getDebt",
    args: address ? [address, assetAddress] : undefined,
    query: { enabled: !!address },
  });

  // Calculate max borrow and projected HF
  const maxBorrow = useMemo(() => {
    if (!propertyData) return 0;
    const value = Number(propertyData[0]) / 1e8; // USD
    const ltv = Number(propertyData[1]);
    const maxUSD = (value * ltv) / 10_000;
    const debt = currentDebt ? Number(currentDebt) / 10 ** assetDecimals : 0;
    return Math.max(0, maxUSD - debt);
  }, [propertyData, currentDebt, assetDecimals]);

  const projectedHF = useMemo(() => {
    if (!propertyData || !amount || Number(amount) === 0) {
      return currentHF ? Number(currentHF) / 1e18 : Infinity;
    }
    const value = Number(propertyData[0]) / 1e8;
    const ltv = Number(propertyData[1]);
    const maxBorrowUSD = (value * ltv) / 10_000;
    const debt = currentDebt ? Number(currentDebt) / 10 ** assetDecimals : 0;
    const newTotalDebt = debt + Number(amount);
    if (newTotalDebt === 0) return Infinity;
    return maxBorrowUSD / newTotalDebt;
  }, [propertyData, currentDebt, amount, assetDecimals, currentHF]);

  function handleSliderChange(pct: number) {
    setSliderPct(pct);
    const borrowAmt = (maxBorrow * pct) / 100;
    setAmount(borrowAmt > 0 ? borrowAmt.toFixed(assetDecimals === 18 ? 4 : 2) : "");
  }

  function handleBorrow() {
    if (!amount || Number(amount) <= 0) return;
    writeContract({
      address: CONTRACTS.homeChainSpoke,
      abi: HOME_CHAIN_SPOKE_ABI,
      functionName: "borrow",
      args: [parseUnits(amount, assetDecimals), assetAddress],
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
        <p className="text-lg text-gray-400">No collateral deposited.</p>
        <a href="/onboard" className="rounded-lg bg-green-500 px-6 py-3 font-bold text-white hover:bg-green-600">
          Deposit Collateral First
        </a>
      </div>
    );
  }

  return (
    <div className="mx-auto max-w-2xl">
      <h1 className="mb-2 text-3xl font-bold">Borrow</h1>
      <p className="mb-8 text-gray-400">
        Choose your asset and amount. Watch the health factor impact in real time.
      </p>

      <div className="space-y-6">
        {/* Asset Toggle */}
        <div className="flex overflow-hidden rounded-xl border border-gray-800">
          {(["GHO", "USDC"] as const).map((a) => (
            <button
              key={a}
              onClick={() => {
                setAsset(a);
                setAmount("");
                setSliderPct(0);
              }}
              className={`flex-1 py-4 text-center text-lg font-bold transition-colors ${
                asset === a
                  ? a === "GHO"
                    ? "bg-purple-500/20 text-purple-400"
                    : "bg-blue-500/20 text-blue-400"
                  : "bg-gray-900 text-gray-500 hover:bg-gray-800"
              }`}
            >
              {a}
            </button>
          ))}
        </div>

        {/* Amount Input */}
        <div className="rounded-xl border border-gray-800 bg-gray-900 p-6">
          <div className="mb-2 flex items-center justify-between">
            <label className="text-sm text-gray-400">Borrow Amount</label>
            <span className="text-sm text-gray-500">
              Max: ${maxBorrow.toLocaleString(undefined, { maximumFractionDigits: 2 })}
            </span>
          </div>
          <input
            type="number"
            value={amount}
            onChange={(e) => {
              setAmount(e.target.value);
              if (maxBorrow > 0) {
                setSliderPct(Math.min(100, (Number(e.target.value) / maxBorrow) * 100));
              }
            }}
            placeholder="0.00"
            className="mb-4 w-full rounded-lg border border-gray-700 bg-gray-800 px-4 py-3 text-2xl font-bold text-white placeholder-gray-500 focus:border-green-400 focus:outline-none"
          />
          <input
            type="range"
            min="0"
            max="100"
            step="1"
            value={sliderPct}
            onChange={(e) => handleSliderChange(Number(e.target.value))}
            className="w-full accent-green-400"
          />
          <div className="mt-1 flex justify-between text-xs text-gray-500">
            <span>0%</span>
            <span>25%</span>
            <span>50%</span>
            <span>75%</span>
            <span>100%</span>
          </div>
        </div>

        {/* HF Preview */}
        <div className="grid grid-cols-2 gap-4">
          <HealthFactorGauge
            healthFactor={currentHF ? Number(currentHF) / 1e18 : Infinity}
          />
          <div>
            <p className="mb-2 text-center text-xs text-gray-400">After Borrow</p>
            <HealthFactorGauge healthFactor={projectedHF} />
          </div>
        </div>

        <button
          onClick={handleBorrow}
          disabled={isPending || isConfirming || !amount || Number(amount) <= 0}
          className="w-full rounded-lg bg-green-500 py-4 text-lg font-bold text-white transition-colors hover:bg-green-600 disabled:cursor-not-allowed disabled:opacity-50"
        >
          {isPending
            ? "Confirm in Wallet..."
            : isConfirming
              ? "Borrowing..."
              : `Borrow ${amount || "0"} ${asset}`}
        </button>

        {isSuccess && (
          <div className="rounded-lg border border-green-500/30 bg-green-500/10 p-4 text-center text-green-400">
            Successfully borrowed {amount} {asset}!
          </div>
        )}
      </div>
    </div>
  );
}
