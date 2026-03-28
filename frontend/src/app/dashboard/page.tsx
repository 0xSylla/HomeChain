"use client";

import { useAccount, useReadContract } from "wagmi";
import { CONTRACTS } from "@/config/wagmi";
import { PROPERTY_NFT_ABI } from "@/abi/PropertyNFT";
import { HOME_CHAIN_SPOKE_ABI } from "@/abi/HomeChainSpoke";
import { PropertyCard } from "@/components/PropertyCard";
import { HealthFactorGauge } from "@/components/HealthFactorGauge";
import { ConnectButton } from "@rainbow-me/rainbowkit";

export default function DashboardPage() {
  const { address, isConnected } = useAccount();

  // Read user's position from spoke
  const { data: position } = useReadContract({
    address: CONTRACTS.homeChainSpoke,
    abi: HOME_CHAIN_SPOKE_ABI,
    functionName: "positions",
    args: address ? [address] : undefined,
    query: { enabled: !!address },
  });

  const tokenId = position ? Number(position[0]) : 0;

  // Read property data
  const { data: propertyData } = useReadContract({
    address: CONTRACTS.propertyNFT,
    abi: PROPERTY_NFT_ABI,
    functionName: "properties",
    args: tokenId ? [BigInt(tokenId)] : undefined,
    query: { enabled: tokenId > 0 },
  });

  // Read token URI for SVG
  const { data: tokenURI } = useReadContract({
    address: CONTRACTS.propertyNFT,
    abi: PROPERTY_NFT_ABI,
    functionName: "tokenURI",
    args: tokenId ? [BigInt(tokenId)] : undefined,
    query: { enabled: tokenId > 0 },
  });

  // Read health factor and debts
  const { data: healthFactor } = useReadContract({
    address: CONTRACTS.homeChainSpoke,
    abi: HOME_CHAIN_SPOKE_ABI,
    functionName: "healthFactor",
    args: address ? [address] : undefined,
    query: { enabled: !!address },
  });

  const { data: debtGHO } = useReadContract({
    address: CONTRACTS.homeChainSpoke,
    abi: HOME_CHAIN_SPOKE_ABI,
    functionName: "getDebt",
    args: address ? [address, CONTRACTS.gho] : undefined,
    query: { enabled: !!address },
  });

  const { data: debtUSDC } = useReadContract({
    address: CONTRACTS.homeChainSpoke,
    abi: HOME_CHAIN_SPOKE_ABI,
    functionName: "getDebt",
    args: address ? [address, CONTRACTS.usdc] : undefined,
    query: { enabled: !!address },
  });

  if (!isConnected) {
    return (
      <div className="flex min-h-[60vh] flex-col items-center justify-center gap-4">
        <h2 className="text-2xl font-bold">Connect your wallet</h2>
        <ConnectButton />
      </div>
    );
  }

  const hf = healthFactor ? Number(healthFactor) / 1e18 : Infinity;
  const ghoDebt = debtGHO ? Number(debtGHO) / 1e18 : 0;
  const usdcDebt = debtUSDC ? Number(debtUSDC) / 1e6 : 0;

  return (
    <div>
      <h1 className="mb-8 text-3xl font-bold">Dashboard</h1>

      {tokenId === 0 ? (
        <div className="rounded-xl border border-gray-800 bg-gray-900 p-12 text-center">
          <p className="mb-4 text-lg text-gray-400">No active position found.</p>
          <a
            href="/onboard"
            className="rounded-lg bg-green-500 px-6 py-3 font-bold text-white hover:bg-green-600"
          >
            Mint a PropertyNFT
          </a>
        </div>
      ) : (
        <div className="grid gap-6 lg:grid-cols-2">
          {/* Property Card */}
          <PropertyCard
            tokenId={tokenId}
            appraisedValue={propertyData ? Number(propertyData[0]) : 0}
            ltv={propertyData ? Number(propertyData[1]) : 0}
            riskTier={propertyData ? Number(propertyData[2]) : 1}
            isLocked={propertyData ? propertyData[4] : false}
            tokenURI={tokenURI as string | undefined}
          />

          {/* Health & Debt Panel */}
          <div className="space-y-6">
            <HealthFactorGauge healthFactor={hf} />

            <div className="rounded-xl border border-gray-800 bg-gray-900 p-5">
              <h3 className="mb-4 text-lg font-bold">Outstanding Debt</h3>
              <div className="space-y-3">
                <div className="flex items-center justify-between">
                  <div className="flex items-center gap-2">
                    <span className="rounded bg-purple-400/20 px-2 py-0.5 text-xs font-bold text-purple-400">
                      GHO
                    </span>
                    <span className="text-gray-400">Stablecoin</span>
                  </div>
                  <span className="text-xl font-bold">
                    ${ghoDebt.toLocaleString(undefined, { minimumFractionDigits: 2 })}
                  </span>
                </div>
                <div className="flex items-center justify-between">
                  <div className="flex items-center gap-2">
                    <span className="rounded bg-blue-400/20 px-2 py-0.5 text-xs font-bold text-blue-400">
                      USDC
                    </span>
                    <span className="text-gray-400">Circle</span>
                  </div>
                  <span className="text-xl font-bold">
                    ${usdcDebt.toLocaleString(undefined, { minimumFractionDigits: 2 })}
                  </span>
                </div>
                <hr className="border-gray-800" />
                <div className="flex justify-between text-lg font-bold">
                  <span>Total</span>
                  <span className="text-green-400">
                    $
                    {(ghoDebt + usdcDebt).toLocaleString(undefined, {
                      minimumFractionDigits: 2,
                    })}
                  </span>
                </div>
              </div>
            </div>
          </div>
        </div>
      )}
    </div>
  );
}
