// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {PropertyNFT} from "./PropertyNFT.sol";
import {MockPropertyOracle} from "../oracle/MockPropertyOracle.sol";

/// @title PropertyRegistry
/// @notice Admin-gated registry that mints PropertyNFTs after mock KYC approval.
///         Acts as the sole authorized minter for PropertyNFT.
contract PropertyRegistry is Ownable {
    PropertyNFT public immutable i_propertyNft;
    MockPropertyOracle public immutable i_oracle;

    mapping(address => bool) public s_allowlisted;

    event Allowlisted(address indexed account, bool status);
    event PropertyMinted(address indexed to, uint256 indexed tokenId, uint256 appraisedValue, uint256 ltv, uint8 riskTier);

    error PropertyRegistry__NotAllowlisted(address account);
    error PropertyRegistry__InvalidLTV();
    error PropertyRegistry__InvalidRiskTier();

    constructor(address _propertyNFT, address _oracle) Ownable(msg.sender) {
        i_propertyNft = PropertyNFT(_propertyNFT);
        i_oracle = MockPropertyOracle(_oracle);
    }

    /// @notice Add or remove an address from the allowlist (mock KYC gate).
    function setAllowlist(address account, bool status) external onlyOwner {
        s_allowlisted[account] = status;
        emit Allowlisted(account, status);
    }

    /// @notice Mint a PropertyNFT to an allowlisted user.
    /// @param to         Recipient address
    /// @param tokenId    Unique property identifier
    /// @param appraisedValue  Property value in USD (8 decimals)
    /// @param ltv        Loan-to-value in basis points (e.g., 6000 = 60%)
    /// @param riskTier   1=Prime, 2=Standard, 3=Distressed
    function mintProperty(
        address to,
        uint256 tokenId,
        uint256 appraisedValue,
        uint256 ltv,
        uint8 riskTier
    ) external onlyOwner {
        if (!s_allowlisted[to]) revert PropertyRegistry__NotAllowlisted(to);
        if (ltv == 0 || ltv > 10_000) revert PropertyRegistry__InvalidLTV();
        if (riskTier < 1 || riskTier > 3) revert PropertyRegistry__InvalidRiskTier();

        // Set oracle price
        i_oracle.setPrice(tokenId, int256(appraisedValue));

        // Mint NFT with property data
        i_propertyNft.mint(to, tokenId, appraisedValue, ltv, riskTier);

        emit PropertyMinted(to, tokenId, appraisedValue, ltv, riskTier);
    }
}
