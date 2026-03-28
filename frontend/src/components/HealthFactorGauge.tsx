"use client";

interface Props {
  healthFactor: number; // 1.0 = liquidation threshold
}

export function HealthFactorGauge({ healthFactor }: Props) {
  const clamped = Math.min(healthFactor, 5);
  const pct = (clamped / 5) * 100;

  let color = "bg-red-500";
  let label = "DANGER";
  if (healthFactor >= 2) {
    color = "bg-green-500";
    label = "SAFE";
  } else if (healthFactor >= 1.5) {
    color = "bg-yellow-500";
    label = "CAUTION";
  } else if (healthFactor >= 1) {
    color = "bg-orange-500";
    label = "AT RISK";
  }

  const display =
    healthFactor >= 1e15 ? "Infinity" : healthFactor.toFixed(2);

  return (
    <div className="rounded-xl border border-gray-800 bg-gray-900 p-5">
      <div className="mb-2 flex items-center justify-between">
        <span className="text-sm text-gray-400">Health Factor</span>
        <span
          className={`rounded-full px-2 py-0.5 text-xs font-bold ${color.replace("bg-", "text-")}`}
        >
          {label}
        </span>
      </div>
      <div className="mb-3 text-3xl font-bold text-white">{display}</div>
      <div className="h-3 w-full overflow-hidden rounded-full bg-gray-800">
        <div
          className={`h-full rounded-full transition-all duration-500 ${color}`}
          style={{ width: `${pct}%` }}
        />
      </div>
      <div className="mt-1 flex justify-between text-xs text-gray-500">
        <span>0 (Liquidation)</span>
        <span>1.0</span>
        <span>5.0+</span>
      </div>
    </div>
  );
}
