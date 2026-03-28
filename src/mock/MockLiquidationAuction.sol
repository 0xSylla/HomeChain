// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC721Receiver} from "@openzeppelin/contracts/token/ERC721/IERC721Receiver.sol";

/// @title MockLiquidationAuction
/// @notice Receives liquidated PropertyNFTs. Placeholder for a real auction mechanism.
contract MockLiquidationAuction is IERC721Receiver {
    event NFTReceived(address indexed from, uint256 indexed tokenId);

    function onERC721Received(address, address from, uint256 tokenId, bytes calldata)
        external
        override
        returns (bytes4)
    {
        emit NFTReceived(from, tokenId);
        return this.onERC721Received.selector;
    }
}
