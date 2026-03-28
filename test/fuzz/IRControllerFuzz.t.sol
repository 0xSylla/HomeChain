// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {FuzzyIRController} from "../../src/ir/FuzzyIRController.sol";

/// @title IRControllerFuzz
/// @notice Deep fuzz tests for the FuzzyIRController.
///         Proves: rate bounds, monotonicity, tier ordering, continuity.
contract IRControllerFuzz is Test {
    FuzzyIRController ir;

    uint256 constant MIN_RATE = 1e25;
    uint256 constant MAX_RATE = 50e25;

    function setUp() public {
        ir = new FuzzyIRController();
    }

    /// @notice Rate is always within [MIN_RATE, MAX_RATE] for any input.
    function testFuzz_rateAlwaysInBounds(uint256 utilBps, uint8 riskTier) public view {
        uint256 rate = ir.getRate(utilBps, riskTier);
        assertGe(rate, MIN_RATE, "Rate below minimum");
        assertLe(rate, MAX_RATE, "Rate above maximum");
    }

    /// @notice For any fixed risk tier, rate is non-decreasing with utilization.
    function testFuzz_monotonic(uint256 u1, uint256 u2, uint8 tier) public view {
        tier = uint8(bound(tier, 1, 3));
        u1 = bound(u1, 0, 10_000);
        u2 = bound(u2, u1, 10_000);

        uint256 r1 = ir.getRate(u1, tier);
        uint256 r2 = ir.getRate(u2, tier);
        assertGe(r2, r1, "Rate should be non-decreasing");
    }

    /// @notice At the same utilization, higher risk tier → higher or equal rate.
    function testFuzz_tierOrdering(uint256 utilBps) public view {
        utilBps = bound(utilBps, 0, 10_000);

        uint256 ratePrime = ir.getRate(utilBps, 1);
        uint256 rateStandard = ir.getRate(utilBps, 2);
        uint256 rateDistressed = ir.getRate(utilBps, 3);

        assertGe(rateStandard, ratePrime, "Standard should be >= Prime");
        assertGe(rateDistressed, rateStandard, "Distressed should be >= Standard");
    }

    /// @notice Rate changes are continuous — adjacent utilization points don't jump wildly.
    ///         Max single-step change should be bounded (no more than 5% absolute).
    function testFuzz_continuity(uint256 utilBps, uint8 tier) public view {
        tier = uint8(bound(tier, 1, 3));
        utilBps = bound(utilBps, 0, 9_999);

        uint256 r1 = ir.getRate(utilBps, tier);
        uint256 r2 = ir.getRate(utilBps + 1, tier);

        uint256 diff = r2 > r1 ? r2 - r1 : r1 - r2;
        // Single bps step should not change rate by more than 0.5% (5e24)
        assertLe(diff, 5e24, "Rate jump too large for 1 bps step");
    }

    /// @notice 0% utilization should give the minimum rate for each tier.
    function testFuzz_zeroUtilMinRate(uint8 tier) public view {
        tier = uint8(bound(tier, 1, 3));
        uint256 rate = ir.getRate(0, tier);

        // At 0% util, we're fully in the LOW zone
        if (tier == 1) assertEq(rate, 2e25);
        else if (tier == 2) assertEq(rate, 3e25);
        else assertEq(rate, 5e25);
    }

    /// @notice 100% utilization should give the critical rate for each tier.
    function testFuzz_fullUtilMaxRate(uint8 tier) public view {
        tier = uint8(bound(tier, 1, 3));
        uint256 rate = ir.getRate(10_000, tier);

        if (tier == 1) assertEq(rate, 25e25);
        else if (tier == 2) assertEq(rate, 35e25);
        else assertEq(rate, 50e25);
    }
}
