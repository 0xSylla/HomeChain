"use client";

interface Props {
  tokenId: number;
  appraisedValue: number;   // USD with 8 decimals
  ltv: number;              // basis points
  riskTier: number;
  isLocked: boolean;
  tokenURI?: string;        // base64 SVG data URI
}

const RISK_LABELS: Record<number, string> = {
  1: "Prime",
  2: "Standard",
  3: "Distressed",
};

const RISK_COLORS: Record<number, string> = {
  1: "text-green-400 bg-green-400/10",
  2: "text-yellow-400 bg-yellow-400/10",
  3: "text-red-400 bg-red-400/10",
};

export function PropertyCard({
  tokenId,
  appraisedValue,
  ltv,
  riskTier,
  isLocked,
  tokenURI,
}: Props) {
  const valueUSD = appraisedValue / 1e8;
  const ltvPct = ltv / 100;
  const maxBorrow = (valueUSD * ltv) / 10000;

  // Try to extract SVG from data URI
  let svgContent: string | null = null;
  if (tokenURI?.startsWith("data:application/json;base64,")) {
    try {
      const json = JSON.parse(atob(tokenURI.slice(29)));
      if (json.image?.startsWith("data:image/svg+xml;base64,")) {
        svgContent = atob(json.image.slice(26));
      }
    } catch {}
  }

  return (
    <div className="overflow-hidden rounded-2xl border border-gray-800 bg-gray-900">
      {svgContent ? (
        <div
          className="h-48 w-full bg-gray-950"
          dangerouslySetInnerHTML={{ __html: svgContent }}
        />
      ) : (
        <div className="flex h-48 items-center justify-center bg-gray-950 text-6xl">
          🏠
        </div>
      )}
      <div className="p-5">
        <div className="mb-3 flex items-center justify-between">
          <h3 className="text-lg font-bold text-white">Property #{tokenId}</h3>
          <span
            className={`rounded-full px-2 py-0.5 text-xs font-bold ${RISK_COLORS[riskTier] || "text-gray-400 bg-gray-400/10"}`}
          >
            {RISK_LABELS[riskTier] || "Unknown"}
          </span>
        </div>

        <div className="space-y-2 text-sm">
          <div className="flex justify-between">
            <span className="text-gray-400">Appraised Value</span>
            <span className="font-medium text-white">
              ${valueUSD.toLocaleString()}
            </span>
          </div>
          <div className="flex justify-between">
            <span className="text-gray-400">LTV</span>
            <span className="font-medium text-white">{ltvPct}%</span>
          </div>
          <div className="flex justify-between">
            <span className="text-gray-400">Max Borrow</span>
            <span className="font-medium text-green-400">
              ${maxBorrow.toLocaleString()}
            </span>
          </div>
          <div className="flex justify-between">
            <span className="text-gray-400">Status</span>
            <span
              className={`font-medium ${isLocked ? "text-orange-400" : "text-green-400"}`}
            >
              {isLocked ? "Locked (Collateral)" : "Free"}
            </span>
          </div>
        </div>
      </div>
    </div>
  );
}
