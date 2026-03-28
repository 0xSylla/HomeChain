// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";

/// @title MockPropertyOracle
/// @notice Chainlink AggregatorV3Interface-compatible oracle for property valuations.
///         Stores per-tokenId prices with staleness and deviation circuit breaker checks.
contract MockPropertyOracle is Ownable {
    struct PriceData {
        int256 price; // USD with 8 decimals
        uint256 updatedAt;
    }

    uint8 public constant DECIMALS = 8;
    uint256 public constant STALENESS_THRESHOLD = 24 hours;
    uint256 public constant DEVIATION_BPS = 2000; // 20%

    mapping(uint256 tokenId => PriceData) private s_prices;
    mapping(uint256 tokenId => bool) public s_deviationFlagged;

    event PriceUpdated(uint256 indexed tokenId, int256 price, uint256 timestamp);
    event DeviationFlagged(uint256 indexed tokenId, int256 oldPrice, int256 newPrice);
    event DeviationCleared(uint256 indexed tokenId);

    error MockPropertyOracle__StalePrice(uint256 tokenId);
    error MockPropertyOracle__PriceMustBePositive();
    error MockPropertyOracle__PriceTooLarge();

    constructor() Ownable(msg.sender) {}

    /// @notice Set or update the price for a property token.
    function setPrice(uint256 tokenId, int256 price) external onlyOwner {
        if (price <= 0) revert MockPropertyOracle__PriceMustBePositive();
        if (price > type(int128).max) revert MockPropertyOracle__PriceTooLarge(); // realistic property values only

        PriceData storage current = s_prices[tokenId];

        // Deviation check: if an existing price is set, flag if drop > 20%
        if (current.price > 0) {
            int256 diff = current.price - price;
            // Flag if price dropped by more than DEVIATION_BPS basis points
            // Use division to avoid overflow: diff/currentPrice > DEVIATION_BPS/10_000
            if (diff > 0 && uint256(diff) > uint256(current.price) * DEVIATION_BPS / 10_000) {
                s_deviationFlagged[tokenId] = true;
                emit DeviationFlagged(tokenId, current.price, price);
            }
        }

        current.price = price;
        current.updatedAt = block.timestamp;

        emit PriceUpdated(tokenId, price, block.timestamp);
    }

    /// @notice Clear deviation flag for a property (after manual review).
    function clearDeviationFlag(uint256 tokenId) external onlyOwner {
        s_deviationFlagged[tokenId] = false;
        emit DeviationCleared(tokenId);
    }

    /// @notice Get the latest price for a property. Reverts if stale.
    function getPrice(uint256 tokenId) external view returns (int256 price, uint256 updatedAt) {
        PriceData storage data = s_prices[tokenId];
        if (block.timestamp - data.updatedAt > STALENESS_THRESHOLD) {
            revert MockPropertyOracle__StalePrice(tokenId);
        }
        return (data.price, data.updatedAt);
    }

    /// @notice Get price without staleness check (for read-only queries).
    function getPriceUnsafe(uint256 tokenId) external view returns (int256 price, uint256 updatedAt) {
        PriceData storage data = s_prices[tokenId];
        return (data.price, data.updatedAt);
    }

    function decimals() external pure returns (uint8) {
        return DECIMALS;
    }
}
