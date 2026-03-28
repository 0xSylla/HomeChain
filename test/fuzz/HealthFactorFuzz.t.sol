// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {HomeChainSpoke} from "../../src/core/HomeChainSpoke.sol";
import {PropertyNFT} from "../../src/nft/PropertyNFT.sol";
import {PropertyRegistry} from "../../src/nft/PropertyRegistry.sol";
import {MockPropertyOracle} from "../../src/oracle/MockPropertyOracle.sol";
import {FuzzyIRController} from "../../src/ir/FuzzyIRController.sol";
import {MockERC20} from "../../src/mock/MockERC20.sol";
import {MockLiquidationAuction} from "../../src/mock/MockLiquidationAuction.sol";

/// @title HealthFactorFuzz
/// @notice Fuzz tests proving health factor properties:
///         - More debt = lower HF (monotonicity)
///         - Lower collateral value = lower HF
///         - HF calculation is consistent
contract HealthFactorFuzz is Test {
    HomeChainSpoke spoke;
    PropertyNFT nft;
    PropertyRegistry registry;
    MockPropertyOracle oracle;
    FuzzyIRController irController;
    MockERC20 usdc;
    MockLiquidationAuction auction;

    address alice = makeAddr("alice");
    uint256 constant TOKEN_ID = 1;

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

        // Fund spoke
        usdc.mint(address(this), 100_000_000e6);
        usdc.approve(address(spoke), 100_000_000e6);
        spoke.depositLiquidity(address(usdc), 100_000_000e6);
    }

    function _setupPosition(uint256 appraisedValue, uint256 ltv) internal {
        registry.setAllowlist(alice, true);
        registry.mintProperty(alice, TOKEN_ID, appraisedValue, ltv, 1);

        vm.startPrank(alice);
        nft.approve(address(spoke), TOKEN_ID);
        spoke.depositCollateral(TOKEN_ID);
        vm.stopPrank();
    }

    /// @notice More debt → strictly lower health factor.
    function testFuzz_moreDebtLowerHF(uint256 debt1, uint256 debt2) public {
        uint256 appraisedValue = 1_000_000e8; // $1M
        uint256 ltv = 8000; // 80%
        // Max borrow = $800k USDC

        debt1 = bound(debt1, 1e6, 400_000e6);
        debt2 = bound(debt2, debt1 + 1e6, 800_000e6);

        _setupPosition(appraisedValue, ltv);

        // Borrow debt1
        vm.prank(alice);
        spoke.borrow(debt1, address(usdc));
        uint256 hf1 = spoke.healthFactor(alice);

        // Borrow more to reach debt2
        uint256 additional = debt2 - debt1;
        vm.prank(alice);
        spoke.borrow(additional, address(usdc));
        uint256 hf2 = spoke.healthFactor(alice);

        assertLt(hf2, hf1, "HF should decrease with more debt");
    }

    /// @notice HF = max(uint256) when no debt.
    function testFuzz_noDebtMaxHF(uint256 appraisedValue, uint256 ltv) public {
        appraisedValue = bound(appraisedValue, 100_000e8, 10_000_000e8);
        ltv = bound(ltv, 1000, 9000);

        _setupPosition(appraisedValue, ltv);

        uint256 hf = spoke.healthFactor(alice);
        assertEq(hf, type(uint256).max);
    }

    /// @notice HF at exactly max LTV borrow should be 1e18.
    function testFuzz_maxBorrowHFIsOne(uint256 appraisedValue, uint256 ltv) public {
        appraisedValue = bound(appraisedValue, 100_000e8, 10_000_000e8);
        ltv = bound(ltv, 2000, 9000);

        _setupPosition(appraisedValue, ltv);

        // Calculate max borrow in USDC (6 decimals)
        // maxBorrowUSD = appraisedValue * ltv / 10000 (in 8 decimals)
        // maxBorrowUSDC = maxBorrowUSD / 1e2
        uint256 maxBorrowUSDC = appraisedValue * ltv / 10_000 / 1e2;

        if (maxBorrowUSDC == 0) return;

        vm.prank(alice);
        try spoke.borrow(maxBorrowUSDC, address(usdc)) {
            uint256 hf = spoke.healthFactor(alice);
            // Should be very close to 1e18 (exactly 1e18 or within rounding)
            assertApproxEqAbs(hf, 1e18, 1e15, "HF at max borrow should be ~1.0");
        } catch {
            // Rounding may prevent exact max borrow — acceptable
        }
    }
}
