"use client";

import { useState } from "react";
import { useAccount, useWriteContract, useWaitForTransactionReceipt } from "wagmi";
import { parseUnits } from "viem";
import { CONTRACTS } from "@/config/wagmi";
import { PROPERTY_REGISTRY_ABI } from "@/abi/PropertyRegistry";
import { ConnectButton } from "@rainbow-me/rainbowkit";

const PRESETS = [
  { label: "Studio Apartment", value: 250_000, sqft: 500, beds: 0 },
  { label: "Family Home", value: 750_000, sqft: 2200, beds: 4 },
  { label: "Luxury Penthouse", value: 2_500_000, sqft: 4000, beds: 5 },
];

export default function OnboardPage() {
  const { address, isConnected } = useAccount();
  const [propertyAddress, setPropertyAddress] = useState("");
  const [sqft, setSqft] = useState("");
  const [bedrooms, setBedrooms] = useState("");
  const [appraisedValue, setAppraisedValue] = useState("");
  const [ltv, setLtv] = useState("60");
  const [riskTier, setRiskTier] = useState<1 | 2 | 3>(1);
  const [tokenId, setTokenId] = useState("");

  const { data: hash, writeContract, isPending } = useWriteContract();
  const { isLoading: isConfirming, isSuccess } = useWaitForTransactionReceipt({ hash });

  function applyPreset(preset: (typeof PRESETS)[number]) {
    setAppraisedValue(preset.value.toString());
    setSqft(preset.sqft.toString());
    setBedrooms(preset.beds.toString());
  }

  function handleMint() {
    if (!address || !appraisedValue || !tokenId) return;

    const valueWith8Dec = parseUnits(appraisedValue, 8);
    const ltvBps = BigInt(Math.round(Number(ltv) * 100));

    writeContract({
      address: CONTRACTS.propertyRegistry,
      abi: PROPERTY_REGISTRY_ABI,
      functionName: "mintProperty",
      args: [address, BigInt(tokenId), valueWith8Dec, ltvBps, riskTier],
    });
  }

  if (!isConnected) {
    return (
      <div className="flex min-h-[60vh] flex-col items-center justify-center gap-4">
        <h2 className="text-2xl font-bold">Connect your wallet to get started</h2>
        <ConnectButton />
      </div>
    );
  }

  return (
    <div className="mx-auto max-w-2xl">
      <h1 className="mb-2 text-3xl font-bold">Onboard Your Property</h1>
      <p className="mb-8 text-gray-400">
        Submit property details, get an oracle valuation, and mint your PropertyNFT.
      </p>

      {/* Presets */}
      <div className="mb-6">
        <p className="mb-2 text-sm text-gray-400">Quick presets:</p>
        <div className="flex gap-2">
          {PRESETS.map((p) => (
            <button
              key={p.label}
              onClick={() => applyPreset(p)}
              className="rounded-lg border border-gray-700 bg-gray-900 px-4 py-2 text-sm text-gray-300 transition-colors hover:border-green-400 hover:text-green-400"
            >
              {p.label}
            </button>
          ))}
        </div>
      </div>

      <div className="space-y-4 rounded-xl border border-gray-800 bg-gray-900 p-6">
        <div>
          <label className="mb-1 block text-sm text-gray-400">Property Address</label>
          <input
            type="text"
            value={propertyAddress}
            onChange={(e) => setPropertyAddress(e.target.value)}
            placeholder="123 Main St, City, State"
            className="w-full rounded-lg border border-gray-700 bg-gray-800 px-4 py-3 text-white placeholder-gray-500 focus:border-green-400 focus:outline-none"
          />
        </div>

        <div className="grid grid-cols-2 gap-4">
          <div>
            <label className="mb-1 block text-sm text-gray-400">Sq. Footage</label>
            <input
              type="number"
              value={sqft}
              onChange={(e) => setSqft(e.target.value)}
              placeholder="2000"
              className="w-full rounded-lg border border-gray-700 bg-gray-800 px-4 py-3 text-white placeholder-gray-500 focus:border-green-400 focus:outline-none"
            />
          </div>
          <div>
            <label className="mb-1 block text-sm text-gray-400">Bedrooms</label>
            <input
              type="number"
              value={bedrooms}
              onChange={(e) => setBedrooms(e.target.value)}
              placeholder="3"
              className="w-full rounded-lg border border-gray-700 bg-gray-800 px-4 py-3 text-white placeholder-gray-500 focus:border-green-400 focus:outline-none"
            />
          </div>
        </div>

        <div>
          <label className="mb-1 block text-sm text-gray-400">
            Appraised Value (USD)
          </label>
          <input
            type="number"
            value={appraisedValue}
            onChange={(e) => setAppraisedValue(e.target.value)}
            placeholder="500000"
            className="w-full rounded-lg border border-gray-700 bg-gray-800 px-4 py-3 text-white placeholder-gray-500 focus:border-green-400 focus:outline-none"
          />
        </div>

        <div className="grid grid-cols-2 gap-4">
          <div>
            <label className="mb-1 block text-sm text-gray-400">LTV (%)</label>
            <input
              type="range"
              min="10"
              max="80"
              step="5"
              value={ltv}
              onChange={(e) => setLtv(e.target.value)}
              className="w-full accent-green-400"
            />
            <div className="text-right text-sm text-green-400">{ltv}%</div>
          </div>
          <div>
            <label className="mb-1 block text-sm text-gray-400">Risk Tier</label>
            <select
              value={riskTier}
              onChange={(e) => setRiskTier(Number(e.target.value) as 1 | 2 | 3)}
              className="w-full rounded-lg border border-gray-700 bg-gray-800 px-4 py-3 text-white focus:border-green-400 focus:outline-none"
            >
              <option value={1}>Prime</option>
              <option value={2}>Standard</option>
              <option value={3}>Distressed</option>
            </select>
          </div>
        </div>

        <div>
          <label className="mb-1 block text-sm text-gray-400">Token ID</label>
          <input
            type="number"
            value={tokenId}
            onChange={(e) => setTokenId(e.target.value)}
            placeholder="1"
            className="w-full rounded-lg border border-gray-700 bg-gray-800 px-4 py-3 text-white placeholder-gray-500 focus:border-green-400 focus:outline-none"
          />
        </div>

        {/* Valuation Preview */}
        {appraisedValue && (
          <div className="rounded-lg border border-gray-700 bg-gray-800/50 p-4">
            <p className="mb-1 text-xs text-gray-400">Oracle Valuation Preview</p>
            <p className="text-2xl font-bold text-green-400">
              ${Number(appraisedValue).toLocaleString()}
            </p>
            <p className="text-sm text-gray-400">
              Max Borrow: $
              {((Number(appraisedValue) * Number(ltv)) / 100).toLocaleString()}
            </p>
          </div>
        )}

        <button
          onClick={handleMint}
          disabled={isPending || isConfirming || !appraisedValue || !tokenId}
          className="w-full rounded-lg bg-green-500 py-4 text-lg font-bold text-white transition-colors hover:bg-green-600 disabled:cursor-not-allowed disabled:opacity-50"
        >
          {isPending
            ? "Confirm in Wallet..."
            : isConfirming
              ? "Minting..."
              : "Mint PropertyNFT"}
        </button>

        {isSuccess && (
          <div className="rounded-lg border border-green-500/30 bg-green-500/10 p-4 text-center text-green-400">
            PropertyNFT #{tokenId} minted successfully! Head to the{" "}
            <a href="/dashboard" className="underline">
              Dashboard
            </a>{" "}
            to view it.
          </div>
        )}
      </div>
    </div>
  );
}
