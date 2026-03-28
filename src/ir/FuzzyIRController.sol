// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title FuzzyIRController
/// @notice Fuzzy logic-based interest rate controller.
///         Uses utilization ratio + risk tier as inputs to determine borrow rates.
///         Membership functions classify utilization into LOW / MEDIUM / HIGH / CRITICAL zones,
///         and rules combine these with risk tier to produce a blended rate.
contract FuzzyIRController {
    // Rates in ray (1e27 = 100%)
    uint256 public constant RAY = 1e27;

    // Rate bounds (annualized)
    uint256 public constant MIN_RATE = 1e25;   // 1%
    uint256 public constant MAX_RATE = 50e25;  // 50%

    // Utilization breakpoints (in basis points, 10000 = 100%)
    uint256 public constant U_LOW_END = 3000;       // 0-30% = low
    uint256 public constant U_MED_START = 2000;     // 20% start of medium
    uint256 public constant U_MED_END = 7000;       // 70% end of medium
    uint256 public constant U_HIGH_START = 6000;     // 60% start of high
    uint256 public constant U_HIGH_END = 9000;       // 90% end of high
    uint256 public constant U_CRIT_START = 8500;     // 85% start of critical

    // Base rates per zone per risk tier (ray). [riskTier-1][zone]
    // riskTier: 1=Prime, 2=Standard, 3=Distressed
    // zone: 0=LOW, 1=MEDIUM, 2=HIGH, 3=CRITICAL

    function getRate(uint256 utilizationBps, uint8 riskTier) external pure returns (uint256) {
        if (riskTier < 1 || riskTier > 3) riskTier = 2;
        if (utilizationBps > 10_000) utilizationBps = 10_000;

        // Compute membership degrees (0-10000 scale)
        uint256 muLow = _muLow(utilizationBps);
        uint256 muMed = _muMed(utilizationBps);
        uint256 muHigh = _muHigh(utilizationBps);
        uint256 muCrit = _muCrit(utilizationBps);

        // Lookup base rates for this risk tier
        (uint256 rLow, uint256 rMed, uint256 rHigh, uint256 rCrit) = _baseRates(riskTier);

        // Weighted average (defuzzification)
        uint256 totalWeight = muLow + muMed + muHigh + muCrit;
        if (totalWeight == 0) return MIN_RATE;

        uint256 rate = (muLow * rLow + muMed * rMed + muHigh * rHigh + muCrit * rCrit) / totalWeight;

        // Clamp
        if (rate < MIN_RATE) return MIN_RATE;
        if (rate > MAX_RATE) return MAX_RATE;
        return rate;
    }

    // ── Membership functions ──

    /// @dev LOW: full at 0%, linear ramp down from 20% to 30%
    function _muLow(uint256 u) internal pure returns (uint256) {
        if (u <= U_MED_START) return 10_000;
        if (u >= U_LOW_END) return 0;
        return (U_LOW_END - u) * 10_000 / (U_LOW_END - U_MED_START);
    }

    /// @dev MEDIUM: ramp up 20-30%, full 30-60%, ramp down 60-70%
    function _muMed(uint256 u) internal pure returns (uint256) {
        if (u <= U_MED_START || u >= U_MED_END) return 0;
        if (u <= U_LOW_END) return (u - U_MED_START) * 10_000 / (U_LOW_END - U_MED_START);
        if (u >= U_HIGH_START) return (U_MED_END - u) * 10_000 / (U_MED_END - U_HIGH_START);
        return 10_000;
    }

    /// @dev HIGH: ramp up 60-70%, full 70-85%, ramp down 85-90%
    function _muHigh(uint256 u) internal pure returns (uint256) {
        if (u <= U_HIGH_START || u >= U_HIGH_END) return 0;
        if (u <= U_MED_END) return (u - U_HIGH_START) * 10_000 / (U_MED_END - U_HIGH_START);
        if (u >= U_CRIT_START) return (U_HIGH_END - u) * 10_000 / (U_HIGH_END - U_CRIT_START);
        return 10_000;
    }

    /// @dev CRITICAL: ramp up 85-90%, full above 90%
    function _muCrit(uint256 u) internal pure returns (uint256) {
        if (u <= U_CRIT_START) return 0;
        if (u >= U_HIGH_END) return 10_000;
        return (u - U_CRIT_START) * 10_000 / (U_HIGH_END - U_CRIT_START);
    }

    /// @dev Base rates per risk tier. Returns (low, med, high, critical) in ray.
    function _baseRates(uint8 tier) internal pure returns (uint256, uint256, uint256, uint256) {
        if (tier == 1) {
            // Prime: 2%, 5%, 12%, 25%
            return (2e25, 5e25, 12e25, 25e25);
        } else if (tier == 2) {
            // Standard: 3%, 8%, 18%, 35%
            return (3e25, 8e25, 18e25, 35e25);
        } else {
            // Distressed: 5%, 12%, 25%, 50%
            return (5e25, 12e25, 25e25, 50e25);
        }
    }
}
