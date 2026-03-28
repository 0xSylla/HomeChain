// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {MockPropertyOracle} from "../../src/oracle/MockPropertyOracle.sol";

contract MockPropertyOracleTest is Test {
    MockPropertyOracle oracle;
    address owner = address(this);

    uint256 constant TOKEN_ID = 1;
    int256 constant PRICE = 500_000e8; // $500k

    function setUp() public {
        oracle = new MockPropertyOracle();
    }

    // ===================== Basic price setting =====================

    function test_setAndGetPrice() public {
        oracle.setPrice(TOKEN_ID, PRICE);
        (int256 price, uint256 updatedAt) = oracle.getPrice(TOKEN_ID);
        assertEq(price, PRICE);
        assertEq(updatedAt, block.timestamp);
    }

    function test_decimals() public view {
        assertEq(oracle.decimals(), 8);
    }

    function test_revert_setPriceZero() public {
        vm.expectRevert(MockPropertyOracle.MockPropertyOracle__PriceMustBePositive.selector);
        oracle.setPrice(TOKEN_ID, 0);
    }

    function test_revert_setPriceNegative() public {
        vm.expectRevert(MockPropertyOracle.MockPropertyOracle__PriceMustBePositive.selector);
        oracle.setPrice(TOKEN_ID, -1);
    }

    function test_revert_setPriceNotOwner() public {
        vm.prank(makeAddr("rando"));
        vm.expectRevert();
        oracle.setPrice(TOKEN_ID, PRICE);
    }

    // ===================== Staleness =====================

    function test_revert_stalePrice() public {
        oracle.setPrice(TOKEN_ID, PRICE);

        // Warp past staleness threshold (24h + 1s)
        vm.warp(block.timestamp + 24 hours + 1);

        vm.expectRevert(abi.encodeWithSelector(MockPropertyOracle.MockPropertyOracle__StalePrice.selector, TOKEN_ID));
        oracle.getPrice(TOKEN_ID);
    }

    function test_getPriceAtBoundary() public {
        oracle.setPrice(TOKEN_ID, PRICE);

        // Exactly at 24h — should still be valid
        vm.warp(block.timestamp + 24 hours);
        (int256 price,) = oracle.getPrice(TOKEN_ID);
        assertEq(price, PRICE);
    }

    function test_getPriceUnsafe_ignoresStaleness() public {
        oracle.setPrice(TOKEN_ID, PRICE);
        vm.warp(block.timestamp + 48 hours);

        // getPrice reverts, getPriceUnsafe does not
        vm.expectRevert();
        oracle.getPrice(TOKEN_ID);

        (int256 price,) = oracle.getPriceUnsafe(TOKEN_ID);
        assertEq(price, PRICE);
    }

    // ===================== Deviation circuit breaker =====================

    function test_deviationFlag_triggered() public {
        oracle.setPrice(TOKEN_ID, PRICE);

        // Drop price by 21% (more than 20% threshold)
        int256 newPrice = PRICE * 79 / 100;
        oracle.setPrice(TOKEN_ID, newPrice);

        assertTrue(oracle.s_deviationFlagged(TOKEN_ID));
    }

    function test_deviationFlag_notTriggered_smallDrop() public {
        oracle.setPrice(TOKEN_ID, PRICE);

        // Drop price by 19% (less than 20% threshold)
        int256 newPrice = PRICE * 81 / 100;
        oracle.setPrice(TOKEN_ID, newPrice);

        assertFalse(oracle.s_deviationFlagged(TOKEN_ID));
    }

    function test_deviationFlag_notTriggered_priceIncrease() public {
        oracle.setPrice(TOKEN_ID, PRICE);

        // Increase price — should never flag
        oracle.setPrice(TOKEN_ID, PRICE * 2);

        assertFalse(oracle.s_deviationFlagged(TOKEN_ID));
    }

    function test_clearDeviationFlag() public {
        oracle.setPrice(TOKEN_ID, PRICE);
        oracle.setPrice(TOKEN_ID, PRICE * 70 / 100); // 30% drop → flagged
        assertTrue(oracle.s_deviationFlagged(TOKEN_ID));

        oracle.clearDeviationFlag(TOKEN_ID);
        assertFalse(oracle.s_deviationFlagged(TOKEN_ID));
    }

    function test_revert_clearDeviationNotOwner() public {
        vm.prank(makeAddr("rando"));
        vm.expectRevert();
        oracle.clearDeviationFlag(TOKEN_ID);
    }

    // ===================== Fuzz =====================

    function testFuzz_setPricePositive(uint256 tokenId, int256 price) public {
        vm.assume(price > 0 && price <= type(int128).max);
        oracle.setPrice(tokenId, price);
        (int256 stored,) = oracle.getPrice(tokenId);
        assertEq(stored, price);
    }

    function testFuzz_deviationOnlyOnDrop(int256 initialPrice, int256 newPrice) public {
        vm.assume(initialPrice > 1e8 && initialPrice <= type(int128).max);
        vm.assume(newPrice > 0 && newPrice <= type(int128).max);

        oracle.setPrice(TOKEN_ID, initialPrice);
        oracle.setPrice(TOKEN_ID, newPrice);

        if (newPrice >= initialPrice) {
            // Price didn't drop, should not flag
            assertFalse(oracle.s_deviationFlagged(TOKEN_ID));
        }
        // If it dropped, the flag state depends on the magnitude — we just ensure no revert
    }
}
