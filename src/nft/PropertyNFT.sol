// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";
import {Base64} from "@openzeppelin/contracts/utils/Base64.sol";

/// @title PropertyNFT
/// @notice ERC-721 representing tokenized real estate. Each token stores on-chain
///         property data and renders an SVG image showing value, LTV, and risk tier.
contract PropertyNFT is ERC721, Ownable {
    using Strings for uint256;
    using Strings for uint8;

    struct PropertyData {
        uint256 appraisedValue; // USD, 8 decimals (Chainlink format)
        uint256 ltv; // basis points, e.g. 6000 = 60%
        uint8 riskTier; // 1=Prime, 2=Standard, 3=Distressed
        uint40 lastUpdated; // timestamp of last oracle refresh
        bool isLocked; // true when deposited as collateral
    }

    mapping(uint256 tokenId => PropertyData) public s_properties;

    // Only the registry (or spoke) can mint / lock
    address public s_registry;
    address public s_spoke;

    event PropertyMinted(uint256 indexed tokenId, uint256 appraisedValue, uint256 ltv, uint8 riskTier);
    event PropertyLocked(uint256 indexed tokenId);
    event PropertyUnlocked(uint256 indexed tokenId);
    event RegistrySet(address indexed registry);
    event SpokeSet(address indexed spoke);

    error PropertyNFT__OnlyRegistry();
    error PropertyNFT__OnlySpoke();
    error PropertyNFT__PropertyIsLocked(uint256 tokenId);
    error PropertyNFT__PropertyNotLocked(uint256 tokenId);
    error PropertyNFT__AlreadyMinted(uint256 tokenId);

    modifier onlyRegistry() {
        if (msg.sender != s_registry) revert PropertyNFT__OnlyRegistry();
        _;
    }

    modifier onlySpoke() {
        if (msg.sender != s_spoke) revert PropertyNFT__OnlySpoke();
        _;
    }

    constructor() ERC721("HomeChain Property", "HCPROP") Ownable(msg.sender) {}

    function setRegistry(address _registry) external onlyOwner {
        s_registry = _registry;
        emit RegistrySet(_registry);
    }

    function setSpoke(address _spoke) external onlyOwner {
        s_spoke = _spoke;
        emit SpokeSet(_spoke);
    }

    /// @notice Mint a new property NFT. Only callable by the registry.
    function mint(address to, uint256 tokenId, uint256 appraisedValue, uint256 ltv, uint8 riskTier)
        external
        onlyRegistry
    {
        if (_ownerOf(tokenId) != address(0)) revert PropertyNFT__AlreadyMinted(tokenId);

        s_properties[tokenId] = PropertyData({
            appraisedValue: appraisedValue,
            ltv: ltv,
            riskTier: riskTier,
            lastUpdated: uint40(block.timestamp),
            isLocked: false
        });

        _mint(to, tokenId);
        emit PropertyMinted(tokenId, appraisedValue, ltv, riskTier);
    }

    /// @notice Lock NFT when deposited as collateral. Only callable by spoke.
    function lock(uint256 tokenId) external onlySpoke {
        if (s_properties[tokenId].isLocked) revert PropertyNFT__PropertyIsLocked(tokenId);
        s_properties[tokenId].isLocked = true;
        emit PropertyLocked(tokenId);
    }

    /// @notice Unlock NFT when collateral is withdrawn. Only callable by spoke.
    function unlock(uint256 tokenId) external onlySpoke {
        if (!s_properties[tokenId].isLocked) revert PropertyNFT__PropertyNotLocked(tokenId);
        s_properties[tokenId].isLocked = false;
        emit PropertyUnlocked(tokenId);
    }

    /// @notice Update appraised value from oracle. Only callable by registry.
    function updateAppraisal(uint256 tokenId, uint256 newValue) external onlyRegistry {
        s_properties[tokenId].appraisedValue = newValue;
        s_properties[tokenId].lastUpdated = uint40(block.timestamp);
    }

    /// @dev Prevent transfers of locked NFTs.
    function _update(address to, uint256 tokenId, address auth) internal override returns (address) {
        if (s_properties[tokenId].isLocked) revert PropertyNFT__PropertyIsLocked(tokenId);
        return super._update(to, tokenId, auth);
    }

    /// @notice On-chain SVG metadata for the NFT.
    function tokenURI(uint256 tokenId) public view override returns (string memory) {
        _requireOwned(tokenId);

        PropertyData memory prop = s_properties[tokenId];
        string memory tierLabel = prop.riskTier == 1 ? "Prime" : prop.riskTier == 2 ? "Standard" : "Distressed";
        string memory tierColor = prop.riskTier == 1 ? "#22c55e" : prop.riskTier == 2 ? "#eab308" : "#ef4444";

        // Format value: divide by 1e8 to get whole dollars
        uint256 dollars = prop.appraisedValue / 1e8;
        string memory valueStr = string.concat("$", dollars.toString(), ",000");

        string memory svg = string.concat(
            '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 350 350">',
            '<rect width="350" height="350" rx="20" fill="#1a1b2e"/>',
            '<text x="175" y="60" text-anchor="middle" fill="white" font-size="18" font-family="monospace">HomeChain Property</text>',
            _renderHouseIcon(),
            '<text x="175" y="220" text-anchor="middle" fill="white" font-size="24" font-family="monospace">',
            valueStr,
            "</text>",
            '<text x="175" y="260" text-anchor="middle" fill="#94a3b8" font-size="14" font-family="monospace">LTV: ',
            (prop.ltv / 100).toString(),
            "%</text>",
            '<rect x="100" y="280" width="150" height="30" rx="8" fill="',
            tierColor,
            '"/>',
            '<text x="175" y="301" text-anchor="middle" fill="white" font-size="14" font-family="monospace">',
            tierLabel,
            "</text>",
            '<text x="175" y="340" text-anchor="middle" fill="#64748b" font-size="10" font-family="monospace">#',
            tokenId.toString(),
            "</text>",
            "</svg>"
        );

        string memory json = string.concat(
            '{"name":"HomeChain Property #',
            tokenId.toString(),
            '","description":"Tokenized real estate collateral on HomeChain",',
            '"image":"data:image/svg+xml;base64,',
            Base64.encode(bytes(svg)),
            '","attributes":[',
            '{"trait_type":"Appraised Value","value":',
            prop.appraisedValue.toString(),
            "},",
            '{"trait_type":"LTV","value":',
            prop.ltv.toString(),
            "},",
            '{"trait_type":"Risk Tier","value":"',
            tierLabel,
            '"},',
            '{"trait_type":"Locked","value":"',
            prop.isLocked ? "Yes" : "No",
            '"}',
            "]}"
        );

        return string.concat("data:application/json;base64,", Base64.encode(bytes(json)));
    }

    function _renderHouseIcon() internal pure returns (string memory) {
        return string.concat(
            '<polygon points="175,80 110,140 240,140" fill="#3b82f6"/>',
            '<rect x="130" y="140" width="90" height="60" fill="#60a5fa"/>',
            '<rect x="160" y="160" width="30" height="40" fill="#1e3a5f"/>'
        );
    }
}
