// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {FuzzyIRController} from "../../src/ir/FuzzyIRController.sol";

contract FuzzyIRControllerTest is Test {
    FuzzyIRController ir;

    uint256 constant RAY = 1e27;
    uint256 constant MIN_RATE = 1e25;
    uint256 constant MAX_RATE = 50e25;

    function setUp() public {
        ir = new FuzzyIRController();
    }

    // ── Basic rate checks ──

    function test_lowUtilization_prime() public view {
        // 10% utilization, Prime tier → should be near 2% (low zone base)
        uint256 rate = ir.getRate(1000, 1);
        assertGe(rate, 2e25);
        assertLe(rate, 5e25);
    }

    function test_mediumUtilization_prime() public view {
        // 50% utilization, Prime → should be near 5%
        uint256 rate = ir.getRate(5000, 1);
        assertGe(rate, 4e25);
        assertLe(rate, 8e25);
    }

    function test_highUtilization_prime() public view {
        // 80% utilization, Prime → should be near 12%
        uint256 rate = ir.getRate(8000, 1);
        assertGe(rate, 8e25);
        assertLe(rate, 20e25);
    }

    function test_criticalUtilization_prime() public view {
        // 95% utilization, Prime → should be near 25%
        uint256 rate = ir.getRate(9500, 1);
        assertGe(rate, 15e25);
        assertLe(rate, 30e25);
    }

    function test_distressed_alwaysHigher() public view {
        // Same utilization, distressed should always be >= prime
        for (uint256 u = 0; u <= 10_000; u += 1000) {
            uint256 ratePrime = ir.getRate(u, 1);
            uint256 rateDistressed = ir.getRate(u, 3);
            assertGe(rateDistressed, ratePrime);
        }
    }

    // ── Boundary conditions ──

    function test_zeroUtilization() public view {
        uint256 rate = ir.getRate(0, 1);
        assertEq(rate, 2e25); // Pure low zone, Prime = 2%
    }

    function test_fullUtilization() public view {
        uint256 rate = ir.getRate(10_000, 1);
        assertEq(rate, 25e25); // Pure critical zone, Prime = 25%
    }

    function test_overflowUtilization_capped() public view {
        uint256 rate = ir.getRate(15_000, 1);
        assertEq(rate, ir.getRate(10_000, 1));
    }

    function test_invalidRiskTier_defaultsToStandard() public view {
        uint256 rate0 = ir.getRate(5000, 0);
        uint256 rate2 = ir.getRate(5000, 2);
        assertEq(rate0, rate2);
    }

    // ── Monotonicity: rate increases with utilization ──

    function test_monotonic_prime() public view {
        uint256 prev = ir.getRate(0, 1);
        for (uint256 u = 100; u <= 10_000; u += 100) {
            uint256 rate = ir.getRate(u, 1);
            assertGe(rate, prev, "Rate should be non-decreasing");
            prev = rate;
        }
    }

    function test_monotonic_standard() public view {
        uint256 prev = ir.getRate(0, 2);
        for (uint256 u = 100; u <= 10_000; u += 100) {
            uint256 rate = ir.getRate(u, 2);
            assertGe(rate, prev, "Rate should be non-decreasing");
            prev = rate;
        }
    }

    function test_monotonic_distressed() public view {
        uint256 prev = ir.getRate(0, 3);
        for (uint256 u = 100; u <= 10_000; u += 100) {
            uint256 rate = ir.getRate(u, 3);
            assertGe(rate, prev, "Rate should be non-decreasing");
            prev = rate;
        }
    }

    // ── Fuzz: rate always in bounds ──

    function testFuzz_rateInBounds(uint256 utilBps, uint8 riskTier) public view {
        uint256 rate = ir.getRate(utilBps, riskTier);
        assertGe(rate, MIN_RATE);
        assertLe(rate, MAX_RATE);
    }
}
