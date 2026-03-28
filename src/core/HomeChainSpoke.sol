// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";

import {PropertyNFT} from "../nft/PropertyNFT.sol";
import {MockPropertyOracle} from "../oracle/MockPropertyOracle.sol";
import {FuzzyIRController} from "../ir/FuzzyIRController.sol";

/// @title HomeChainSpoke
/// @notice Core lending contract modeled on the Aave V4 Spoke interface.
///         Users deposit PropertyNFTs as collateral and borrow GHO or USDC.
contract HomeChainSpoke is ReentrancyGuard, Ownable {
    using SafeERC20 for IERC20;

    // ── Types ──

    struct Position {
        uint256 tokenId;           // deposited NFT (0 = no collateral)
        mapping(address asset => uint256) debt; // outstanding debt per asset
        uint256 lastAccrual;       // timestamp of last interest accrual
    }

    // ── State ──

    PropertyNFT public immutable i_propertyNft;
    MockPropertyOracle public immutable i_oracle;
    FuzzyIRController public immutable i_irController;

    address public s_liquidationAuction;

    // Supported borrow assets
    mapping(address asset => bool) public s_supportedAssets;
    address[] public s_assetList;

    // Per-asset liquidity pool balance (deposited by protocol / LPs)
    mapping(address asset => uint256) public s_poolBalance;

    // Total borrowed per asset (for utilization calculation)
    mapping(address asset => uint256) public s_totalBorrowed;

    // Per-borrower position
    mapping(address borrower => Position) public s_positions;

    // ── Constants ──

    uint256 public constant HEALTH_FACTOR_PRECISION = 1e18;
    uint256 public constant LIQUIDATION_THRESHOLD = 1e18; // HF < 1.0 = liquidatable
    uint256 public constant BPS = 10_000;
    uint256 public constant SECONDS_PER_YEAR = 365 days;

    // ── Events ──

    event CollateralDeposited(address indexed borrower, uint256 indexed tokenId);
    event CollateralWithdrawn(address indexed borrower, uint256 indexed tokenId);
    event Borrowed(address indexed borrower, address indexed asset, uint256 amount);
    event Repaid(address indexed borrower, address indexed asset, uint256 amount);
    event Liquidated(address indexed borrower, address indexed liquidator, uint256 indexed tokenId);
    event LiquidityDeposited(address indexed asset, uint256 amount);
    event LiquidityWithdrawn(address indexed asset, uint256 amount);

    // ── Errors ──

    error HomeChainSpoke__UnsupportedAsset(address asset);
    error HomeChainSpoke__AlreadyHasCollateral();
    error HomeChainSpoke__NoCollateral();
    error HomeChainSpoke__HasOutstandingDebt();
    error HomeChainSpoke__InsufficientLiquidity();
    error HomeChainSpoke__BorrowExceedsLTV();
    error HomeChainSpoke__PositionHealthy();
    error HomeChainSpoke__ZeroAmount();
    error HomeChainSpoke__OracleDeviationFlagged(uint256 tokenId);
    error HomeChainSpoke__NoLiquidationAuction();

    constructor(address _propertyNFT, address _oracle, address _irController) Ownable(msg.sender) {
        i_propertyNft = PropertyNFT(_propertyNFT);
        i_oracle = MockPropertyOracle(_oracle);
        i_irController = FuzzyIRController(_irController);
    }

    // ── Admin ──

    function addSupportedAsset(address asset) external onlyOwner {
        if (!s_supportedAssets[asset]) {
            s_supportedAssets[asset] = true;
            s_assetList.push(asset);
        }
    }

    function setLiquidationAuction(address auction) external onlyOwner {
        s_liquidationAuction = auction;
    }

    /// @notice Deposit liquidity into the pool (protocol/LP funding).
    function depositLiquidity(address asset, uint256 amount) external {
        if (!s_supportedAssets[asset]) revert HomeChainSpoke__UnsupportedAsset(asset);
        if (amount == 0) revert HomeChainSpoke__ZeroAmount();
        IERC20(asset).safeTransferFrom(msg.sender, address(this), amount);
        s_poolBalance[asset] += amount;
        emit LiquidityDeposited(asset, amount);
    }

    /// @notice Withdraw liquidity from the pool. Owner only.
    function withdrawLiquidity(address asset, uint256 amount) external onlyOwner {
        if (amount > s_poolBalance[asset]) revert HomeChainSpoke__InsufficientLiquidity();
        s_poolBalance[asset] -= amount;
        IERC20(asset).safeTransfer(msg.sender, amount);
        emit LiquidityWithdrawn(asset, amount);
    }

    // ── Core lending ──

    /// @notice Deposit a PropertyNFT as collateral.
    function depositCollateral(uint256 tokenId) external nonReentrant {
        Position storage pos = s_positions[msg.sender];
        if (pos.tokenId != 0) revert HomeChainSpoke__AlreadyHasCollateral();

        // Transfer NFT to this contract
        i_propertyNft.transferFrom(msg.sender, address(this), tokenId);
        // Lock it
        i_propertyNft.lock(tokenId);

        pos.tokenId = tokenId;
        pos.lastAccrual = block.timestamp;

        emit CollateralDeposited(msg.sender, tokenId);
    }

    /// @notice Withdraw collateral. Only if no outstanding debt.
    function withdrawCollateral() external nonReentrant {
        Position storage pos = s_positions[msg.sender];
        if (pos.tokenId == 0) revert HomeChainSpoke__NoCollateral();

        // Check no outstanding debt across all assets
        _accrueInterest(msg.sender);
        if (_totalDebt(msg.sender) > 0) revert HomeChainSpoke__HasOutstandingDebt();

        uint256 tokenId = pos.tokenId;
        pos.tokenId = 0;

        i_propertyNft.unlock(tokenId);
        i_propertyNft.transferFrom(address(this), msg.sender, tokenId);

        emit CollateralWithdrawn(msg.sender, tokenId);
    }

    /// @notice Borrow an asset against deposited collateral.
    function borrow(uint256 amount, address asset) external nonReentrant {
        if (amount == 0) revert HomeChainSpoke__ZeroAmount();
        if (!s_supportedAssets[asset]) revert HomeChainSpoke__UnsupportedAsset(asset);

        Position storage pos = s_positions[msg.sender];
        if (pos.tokenId == 0) revert HomeChainSpoke__NoCollateral();

        // Check oracle deviation flag
        if (i_oracle.s_deviationFlagged(pos.tokenId)) revert HomeChainSpoke__OracleDeviationFlagged(pos.tokenId);

        // Accrue interest before changing debt
        _accrueInterest(msg.sender);

        // Check that new borrow won't exceed LTV
        uint256 newDebt = _totalDebtUSD(msg.sender) + _toUSD(asset, amount);
        uint256 maxBorrow = _maxBorrowUSD(msg.sender);
        if (newDebt > maxBorrow) revert HomeChainSpoke__BorrowExceedsLTV();

        // Check pool has enough liquidity
        if (amount > s_poolBalance[asset]) revert HomeChainSpoke__InsufficientLiquidity();

        // Update state
        pos.debt[asset] += amount;
        s_totalBorrowed[asset] += amount;
        s_poolBalance[asset] -= amount;

        // Transfer
        IERC20(asset).safeTransfer(msg.sender, amount);

        emit Borrowed(msg.sender, asset, amount);
    }

    /// @notice Repay debt. Partial or full.
    function repay(uint256 amount, address asset) external nonReentrant {
        if (amount == 0) revert HomeChainSpoke__ZeroAmount();
        if (!s_supportedAssets[asset]) revert HomeChainSpoke__UnsupportedAsset(asset);

        Position storage pos = s_positions[msg.sender];

        // Accrue interest first
        _accrueInterest(msg.sender);

        uint256 owed = pos.debt[asset];
        uint256 repayAmount = amount > owed ? owed : amount;

        // Transfer from borrower
        IERC20(asset).safeTransferFrom(msg.sender, address(this), repayAmount);

        // Update state
        pos.debt[asset] -= repayAmount;
        s_totalBorrowed[asset] -= repayAmount;
        s_poolBalance[asset] += repayAmount;

        emit Repaid(msg.sender, asset, repayAmount);
    }

    /// @notice Liquidate a borrower whose health factor is below 1.0.
    ///         Anyone can call. NFT is sent to the liquidation auction contract.
    function liquidate(address borrower) external nonReentrant {
        if (s_liquidationAuction == address(0)) revert HomeChainSpoke__NoLiquidationAuction();

        Position storage pos = s_positions[borrower];
        if (pos.tokenId == 0) revert HomeChainSpoke__NoCollateral();

        _accrueInterest(borrower);

        uint256 hf = _healthFactor(borrower);
        if (hf >= LIQUIDATION_THRESHOLD) revert HomeChainSpoke__PositionHealthy();

        uint256 tokenId = pos.tokenId;

        // Clear all debt (simplified liquidation — full debt wipe)
        for (uint256 i; i < s_assetList.length; i++) {
            address asset = s_assetList[i];
            uint256 debt = pos.debt[asset];
            if (debt > 0) {
                s_totalBorrowed[asset] -= debt;
                pos.debt[asset] = 0;
            }
        }

        pos.tokenId = 0;

        // Unlock and transfer NFT to auction
        i_propertyNft.unlock(tokenId);
        i_propertyNft.transferFrom(address(this), s_liquidationAuction, tokenId);

        emit Liquidated(borrower, msg.sender, tokenId);
    }

    // ── View functions ──

    /// @notice Get health factor for a borrower. Returns 1e18 precision.
    ///         type(uint256).max if no debt.
    function healthFactor(address borrower) external view returns (uint256) {
        return _healthFactor(borrower);
    }

    /// @notice Get total debt for a borrower across all assets (in asset units, not USD).
    function getDebt(address borrower, address asset) external view returns (uint256) {
        return s_positions[borrower].debt[asset];
    }

    /// @notice Get the current borrow rate for an asset + risk tier.
    function getBorrowRate(address asset, uint8 riskTier) external view returns (uint256) {
        uint256 utilBps = _utilizationBps(asset);
        return i_irController.getRate(utilBps, riskTier);
    }

    /// @notice Get utilization for an asset in bps.
    function utilization(address asset) external view returns (uint256) {
        return _utilizationBps(asset);
    }

    // ── Internal ──

    function _healthFactor(address borrower) internal view returns (uint256) {
        Position storage pos = s_positions[borrower];
        if (pos.tokenId == 0) return type(uint256).max;

        uint256 totalDebtUSD = _totalDebtUSD(borrower);
        if (totalDebtUSD == 0) return type(uint256).max;

        // collateralValue * liquidationThreshold / totalDebt
        // For simplicity, liquidation threshold = LTV (in production these differ)
        (int256 price,) = i_oracle.getPriceUnsafe(pos.tokenId);
        (, uint256 ltv,,,) = i_propertyNft.s_properties(pos.tokenId);

        uint256 collateralUSD = uint256(price) * ltv / BPS;
        return collateralUSD * HEALTH_FACTOR_PRECISION / totalDebtUSD;
    }

    function _totalDebt(address borrower) internal view returns (uint256 total) {
        Position storage pos = s_positions[borrower];
        for (uint256 i; i < s_assetList.length; i++) {
            total += pos.debt[s_assetList[i]];
        }
    }

    function _totalDebtUSD(address borrower) internal view returns (uint256 total) {
        Position storage pos = s_positions[borrower];
        for (uint256 i; i < s_assetList.length; i++) {
            address asset = s_assetList[i];
            uint256 debt = pos.debt[asset];
            if (debt > 0) {
                total += _toUSD(asset, debt);
            }
        }
    }

    /// @notice Convert asset amount to USD (8 decimals).
    ///         For stablecoins, 1 token = $1. Assumes 18 or 6 decimal tokens.
    function _toUSD(address asset, uint256 amount) internal view returns (uint256) {
        uint8 dec = _assetDecimals(asset);
        // 1 unit of stablecoin = 1e8 USD (Chainlink format)
        return amount * 1e8 / (10 ** dec);
    }

    function _assetDecimals(address asset) internal view returns (uint8) {
        // Use ERC20 decimals() — all our supported assets implement it
        (bool ok, bytes memory data) = asset.staticcall(abi.encodeWithSignature("decimals()"));
        if (ok && data.length >= 32) {
            return uint8(abi.decode(data, (uint256)));
        }
        return 18;
    }

    function _maxBorrowUSD(address borrower) internal view returns (uint256) {
        Position storage pos = s_positions[borrower];
        (int256 price,) = i_oracle.getPriceUnsafe(pos.tokenId);
        (, uint256 ltv,,,) = i_propertyNft.s_properties(pos.tokenId);
        return uint256(price) * ltv / BPS;
    }

    function _utilizationBps(address asset) internal view returns (uint256) {
        uint256 total = s_poolBalance[asset] + s_totalBorrowed[asset];
        if (total == 0) return 0;
        return s_totalBorrowed[asset] * BPS / total;
    }

    /// @notice Accrue simple interest on all debts for a borrower.
    function _accrueInterest(address borrower) internal {
        Position storage pos = s_positions[borrower];
        if (pos.lastAccrual == block.timestamp) return;
        if (pos.tokenId == 0) return;

        uint256 elapsed = block.timestamp - pos.lastAccrual;
        pos.lastAccrual = block.timestamp;

        (,, uint8 riskTier,,) = i_propertyNft.s_properties(pos.tokenId);

        for (uint256 i; i < s_assetList.length; i++) {
            address asset = s_assetList[i];
            uint256 debt = pos.debt[asset];
            if (debt == 0) continue;

            uint256 utilBps = _utilizationBps(asset);
            uint256 rate = i_irController.getRate(utilBps, riskTier);

            // Simple interest: debt * rate * elapsed / (RAY * SECONDS_PER_YEAR)
            uint256 interest = debt * rate * elapsed / (1e27 * SECONDS_PER_YEAR);
            if (interest > 0) {
                pos.debt[asset] += interest;
                s_totalBorrowed[asset] += interest;
            }
        }
    }

    /// @dev Allow this contract to receive ERC721 tokens
    function onERC721Received(address, address, uint256, bytes calldata) external pure returns (bytes4) {
        return this.onERC721Received.selector;
    }
}
