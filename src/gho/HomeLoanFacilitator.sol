// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";

import {MockGHO} from "../mock/MockGHO.sol";
import {MockStkGHO} from "../mock/MockStkGHO.sol";

/// @title HomeLoanFacilitator
/// @notice GHO Facilitator for the HomeChain protocol. Mints GHO when users borrow,
///         burns GHO on repay, supports flash minting, and auto-stakes a configurable
///         portion into stkGHO to earn yield that offsets borrower interest.
contract HomeLoanFacilitator is ReentrancyGuard, Ownable {
    using SafeERC20 for IERC20;

    MockGHO public immutable i_ghoToken;
    MockStkGHO public immutable i_stkGho;

    // Authorized caller (the HomeChainSpoke)
    address public s_spoke;

    // Auto-stake percentage of minted GHO (in bps, e.g., 2000 = 20%)
    uint256 public s_autoStakeBps;
    uint256 public constant BPS = 10_000;

    // Flash mint fee in bps (e.g., 9 = 0.09%)
    uint256 public s_flashMintFeeBps;

    // Track total minted through this facilitator
    uint256 public s_totalMinted;

    // Flash mint callback interface
    bytes32 public constant CALLBACK_SUCCESS = keccak256("ERC3156FlashBorrower.onFlashLoan");

    // ── Events ──

    event GHOMinted(address indexed borrower, uint256 amount, uint256 staked);
    event GHOBurned(address indexed repayer, uint256 amount);
    event FlashMint(address indexed borrower, uint256 amount, uint256 fee);
    event AutoStakeBpsUpdated(uint256 newBps);
    event FlashMintFeeBpsUpdated(uint256 newBps);
    event SpokeUpdated(address indexed newSpoke);

    // ── Errors ──

    error HomeLoanFacilitator__OnlySpoke();
    error HomeLoanFacilitator__ZeroAmount();
    error HomeLoanFacilitator__FlashMintCallbackFailed();
    error HomeLoanFacilitator__FlashMintRepayFailed();
    error HomeLoanFacilitator__InvalidBps();

    modifier onlySpoke() {
        if (msg.sender != s_spoke) revert HomeLoanFacilitator__OnlySpoke();
        _;
    }

    constructor(
        address _gho,
        address _stkGho,
        uint256 _autoStakeBps,
        uint256 _flashMintFeeBps
    ) Ownable(msg.sender) {
        i_ghoToken = MockGHO(_gho);
        i_stkGho = MockStkGHO(_stkGho);
        s_autoStakeBps = _autoStakeBps;
        s_flashMintFeeBps = _flashMintFeeBps;
    }

    // ── Admin ──

    function setSpoke(address _spoke) external onlyOwner {
        s_spoke = _spoke;
        emit SpokeUpdated(_spoke);
    }

    function setAutoStakeBps(uint256 _bps) external onlyOwner {
        if (_bps > BPS) revert HomeLoanFacilitator__InvalidBps();
        s_autoStakeBps = _bps;
        emit AutoStakeBpsUpdated(_bps);
    }

    function setFlashMintFeeBps(uint256 _bps) external onlyOwner {
        if (_bps > BPS) revert HomeLoanFacilitator__InvalidBps();
        s_flashMintFeeBps = _bps;
        emit FlashMintFeeBpsUpdated(_bps);
    }

    // ── Core ──

    /// @notice Mint GHO to a borrower. Called by the Spoke during a borrow.
    ///         Auto-stakes a portion into stkGHO.
    /// @return netAmount The amount actually sent to the borrower (after auto-stake).
    function mintGHO(address borrower, uint256 amount) external onlySpoke nonReentrant returns (uint256 netAmount) {
        if (amount == 0) revert HomeLoanFacilitator__ZeroAmount();

        // Mint full amount to this contract first
        i_ghoToken.mint(address(this), amount);
        s_totalMinted += amount;

        // Auto-stake portion
        uint256 stakeAmount = amount * s_autoStakeBps / BPS;
        if (stakeAmount > 0) {
            IERC20(address(i_ghoToken)).approve(address(i_stkGho), stakeAmount);
            i_stkGho.stake(stakeAmount);
        }

        // Send remainder to borrower
        netAmount = amount - stakeAmount;
        if (netAmount > 0) {
            IERC20(address(i_ghoToken)).safeTransfer(borrower, netAmount);
        }

        emit GHOMinted(borrower, amount, stakeAmount);
    }

    /// @notice Burn GHO on repay. Caller must have transferred GHO to this contract first.
    function burnGHO(uint256 amount) external onlySpoke nonReentrant {
        if (amount == 0) revert HomeLoanFacilitator__ZeroAmount();

        // Burn from this contract's balance
        i_ghoToken.burn(amount);
        if (s_totalMinted >= amount) {
            s_totalMinted -= amount;
        } else {
            s_totalMinted = 0;
        }

        emit GHOBurned(msg.sender, amount);
    }

    /// @notice Flash mint GHO. Borrower receives `amount`, must return `amount + fee`
    ///         within the same transaction via the callback.
    /// @param borrower  The contract receiving the flash-minted GHO (must implement callback)
    /// @param amount    Amount of GHO to flash mint
    /// @param data      Arbitrary data passed to the callback
    function flashMint(address borrower, uint256 amount, bytes calldata data) external nonReentrant {
        if (amount == 0) revert HomeLoanFacilitator__ZeroAmount();

        uint256 fee = amount * s_flashMintFeeBps / BPS;

        // Mint GHO to borrower
        i_ghoToken.mint(borrower, amount);

        // Call borrower's callback
        bytes32 result = IFlashBorrower(borrower).onFlashLoan(msg.sender, address(i_ghoToken), amount, fee, data);
        if (result != CALLBACK_SUCCESS) revert HomeLoanFacilitator__FlashMintCallbackFailed();

        // Pull back amount + fee from borrower
        uint256 repayAmount = amount + fee;
        IERC20(address(i_ghoToken)).safeTransferFrom(borrower, address(this), repayAmount);

        // Burn the principal
        i_ghoToken.burn(amount);

        // Fee stays in this contract (protocol revenue)
        emit FlashMint(borrower, amount, fee);
    }

    /// @notice Get the flash mint fee for a given amount.
    function flashFee(uint256 amount) external view returns (uint256) {
        return amount * s_flashMintFeeBps / BPS;
    }

    /// @notice Max flash mintable = remaining bucket capacity.
    function maxFlashLoan() external view returns (uint256) {
        (uint256 capacity, uint256 level,) = i_ghoToken.s_facilitators(address(this));
        return capacity > level ? capacity - level : 0;
    }
}

interface IFlashBorrower {
    function onFlashLoan(
        address initiator,
        address token,
        uint256 amount,
        uint256 fee,
        bytes calldata data
    ) external returns (bytes32);
}
