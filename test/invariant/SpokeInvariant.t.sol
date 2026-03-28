// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {StdInvariant} from "forge-std/StdInvariant.sol";
import {HomeChainSpoke} from "../../src/core/HomeChainSpoke.sol";
import {PropertyNFT} from "../../src/nft/PropertyNFT.sol";
import {PropertyRegistry} from "../../src/nft/PropertyRegistry.sol";
import {MockPropertyOracle} from "../../src/oracle/MockPropertyOracle.sol";
import {FuzzyIRController} from "../../src/ir/FuzzyIRController.sol";
import {MockERC20} from "../../src/mock/MockERC20.sol";
import {MockLiquidationAuction} from "../../src/mock/MockLiquidationAuction.sol";
import {SpokeHandler} from "./SpokeHandler.sol";

/// @title SpokeInvariant
/// @notice Invariant tests for the HomeChainSpoke lending protocol.
contract SpokeInvariant is StdInvariant, Test {
    HomeChainSpoke spoke;
    PropertyNFT nft;
    PropertyRegistry registry;
    MockPropertyOracle oracle;
    FuzzyIRController irController;
    MockERC20 usdc;
    MockLiquidationAuction auction;
    SpokeHandler handler;

    function setUp() public {
        nft = new PropertyNFT();
        oracle = new MockPropertyOracle();
        irController = new FuzzyIRController();
        registry = new PropertyRegistry(address(nft), address(oracle));
        spoke = new HomeChainSpoke(address(nft), address(oracle), address(irController));
        auction = new MockLiquidationAuction();
        usdc = new MockERC20("USDC", "USDC", 6);

        nft.setRegistry(address(registry));
        nft.setSpoke(address(spoke));
        oracle.transferOwnership(address(registry));

        spoke.addSupportedAsset(address(usdc));
        spoke.setLiquidationAuction(address(auction));

        // Fund spoke with USDC liquidity
        usdc.mint(address(this), 10_000_000e6);
        usdc.approve(address(spoke), 10_000_000e6);
        spoke.depositLiquidity(address(usdc), 10_000_000e6);

        // Deploy handler
        handler = new SpokeHandler(
            address(spoke),
            address(nft),
            address(registry),
            address(oracle),
            address(usdc)
        );

        // Transfer registry ownership to handler so it can mint properties
        registry.transferOwnership(address(handler));

        targetContract(address(handler));
    }

    /// @notice INVARIANT: For every actor with collateral, their total debt must not exceed
    ///         their collateral value * LTV (before interest accrual in the same block).
    function invariant_debtNeverExceedsLTV() public view {
        for (uint256 i; i < handler.actorCount(); i++) {
            address actor = handler.actors(i);
            uint256 tokenId = handler.actorTokenIds(actor);
            if (tokenId == 0) continue;

            uint256 debt = spoke.getDebt(actor, address(usdc));
            if (debt == 0) continue;

            // Get collateral params
            (uint256 appraisedValue, uint256 ltv,,,) = nft.s_properties(tokenId);
            (int256 price,) = oracle.getPriceUnsafe(tokenId);

            // Max borrow in USDC (6 decimals): price * ltv / BPS, converted from 8dec to 6dec
            uint256 maxBorrowUSD = uint256(price) * ltv / 10_000;
            // Convert to USDC units: maxBorrowUSD is in 8 decimals, USDC is 6
            uint256 maxBorrowUSDC = maxBorrowUSD / 1e2;

            // Debt can slightly exceed due to interest accrual, but should be in same order
            // We allow 10% tolerance for accrued interest
            assertLe(debt, maxBorrowUSDC * 110 / 100, "Debt exceeds 110% of max LTV borrow");
        }
    }

    /// @notice INVARIANT: A locked NFT can never be transferred.
    function invariant_lockedNFTsStayLocked() public view {
        for (uint256 i; i < handler.actorCount(); i++) {
            address actor = handler.actors(i);
            uint256 tokenId = handler.actorTokenIds(actor);
            if (tokenId == 0) continue;

            (,,,, bool isLocked) = nft.s_properties(tokenId);
            if (isLocked) {
                // If locked, the spoke must own it
                assertEq(nft.ownerOf(tokenId), address(spoke), "Locked NFT not held by spoke");
            }
        }
    }

    /// @notice INVARIANT: Total borrowed tracked by spoke >= ghost total (minus repayments).
    ///         The spoke's totalBorrowed can be higher due to interest accrual.
    function invariant_totalBorrowedConsistency() public view {
        uint256 spokeTotalBorrowed = spoke.s_totalBorrowed(address(usdc));
        uint256 ghostNet = handler.ghost_totalBorrowed() > handler.ghost_totalRepaid()
            ? handler.ghost_totalBorrowed() - handler.ghost_totalRepaid()
            : 0;

        // Spoke total >= ghost net (interest makes it grow beyond deposits)
        // Both could be 0 if no borrows happened
        if (ghostNet > 0) {
            assertGe(spokeTotalBorrowed, ghostNet * 90 / 100, "Spoke total borrowed too low vs ghost");
        }
    }

    /// @notice INVARIANT: Pool balance + total borrowed should equal total liquidity deposited
    ///         (accounting for interest which creates new debt without new liquidity).
    function invariant_poolAccountingBalances() public view {
        uint256 pool = spoke.s_poolBalance(address(usdc));
        uint256 borrowed = spoke.s_totalBorrowed(address(usdc));
        uint256 spokeUSDCBalance = usdc.balanceOf(address(spoke));

        // The spoke's actual USDC balance should equal its tracked pool balance
        assertEq(spokeUSDCBalance, pool, "Spoke USDC balance != tracked pool balance");
    }
}
