// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";

import {CCIPLiquidityRelay} from "../bridge/CCIPLiquidityRelay.sol";

/// @title USDCRouter
/// @notice Routes USDC borrows. Checks local Spoke liquidity first;
///         if insufficient, fires a CCIP request to the L1 Hub for a top-up.
contract USDCRouter is ReentrancyGuard, Ownable {
    using SafeERC20 for IERC20;

    IERC20 public immutable i_usdc;
    CCIPLiquidityRelay public immutable i_relay;

    // Authorized caller (the HomeChainSpoke)
    address public s_spoke;

    // Pending cross-chain borrow fulfillments
    struct PendingBorrow {
        address borrower;
        uint256 amount;
        bool fulfilled;
    }

    mapping(bytes32 requestId => PendingBorrow) public s_pendingBorrows;
    bytes32[] public s_pendingBorrowIds;

    // ── Events ──

    event LocalBorrowFulfilled(address indexed borrower, uint256 amount);
    event CrossChainBorrowRequested(bytes32 indexed requestId, address indexed borrower, uint256 amount);
    event CrossChainBorrowFulfilled(bytes32 indexed requestId, address indexed borrower, uint256 amount);
    event SpokeUpdated(address indexed newSpoke);

    // ── Errors ──

    error USDCRouter__OnlySpoke();
    error USDCRouter__ZeroAmount();
    error USDCRouter__NoPendingBorrow(bytes32 requestId);
    error USDCRouter__AlreadyFulfilled(bytes32 requestId);

    modifier onlySpoke() {
        if (msg.sender != s_spoke) revert USDCRouter__OnlySpoke();
        _;
    }

    constructor(address _usdc, address _relay) Ownable(msg.sender) {
        i_usdc = IERC20(_usdc);
        i_relay = CCIPLiquidityRelay(payable(_relay));
    }

    function setSpoke(address _spoke) external onlyOwner {
        s_spoke = _spoke;
        emit SpokeUpdated(_spoke);
    }

    /// @notice Route a USDC borrow. Tries local liquidity first, then CCIP.
    /// @return fulfilled True if the borrow was fulfilled locally.
    /// @return requestId If not fulfilled locally, the CCIP request ID for tracking.
    function routeBorrow(address borrower, uint256 amount)
        external
        onlySpoke
        nonReentrant
        returns (bool fulfilled, bytes32 requestId)
    {
        if (amount == 0) revert USDCRouter__ZeroAmount();

        // Check local balance (USDC held by this router)
        uint256 localBalance = i_usdc.balanceOf(address(this));

        if (localBalance >= amount) {
            // Fulfill locally
            i_usdc.safeTransfer(borrower, amount);
            emit LocalBorrowFulfilled(borrower, amount);
            return (true, bytes32(0));
        }

        // Insufficient local liquidity — request from Hub via CCIP
        requestId = i_relay.requestLiquidity(amount, borrower);

        s_pendingBorrows[requestId] = PendingBorrow({
            borrower: borrower,
            amount: amount,
            fulfilled: false
        });
        s_pendingBorrowIds.push(requestId);

        emit CrossChainBorrowRequested(requestId, borrower, amount);
        return (false, requestId);
    }

    /// @notice Complete a pending cross-chain borrow after CCIP delivers USDC.
    ///         Called by anyone once the relay has transferred USDC to this contract.
    function fulfillPendingBorrow(bytes32 requestId) external nonReentrant {
        PendingBorrow storage pb = s_pendingBorrows[requestId];
        if (pb.borrower == address(0)) revert USDCRouter__NoPendingBorrow(requestId);
        if (pb.fulfilled) revert USDCRouter__AlreadyFulfilled(requestId);

        uint256 balance = i_usdc.balanceOf(address(this));
        require(balance >= pb.amount, "USDC not yet received");

        pb.fulfilled = true;
        i_usdc.safeTransfer(pb.borrower, pb.amount);

        emit CrossChainBorrowFulfilled(requestId, pb.borrower, pb.amount);
    }

    /// @notice Fund this router with local USDC liquidity.
    function depositLiquidity(uint256 amount) external {
        i_usdc.safeTransferFrom(msg.sender, address(this), amount);
    }

    /// @notice Get number of pending borrows.
    function pendingCount() external view returns (uint256) {
        return s_pendingBorrowIds.length;
    }
}
