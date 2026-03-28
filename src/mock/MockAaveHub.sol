// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";

/// @title MockAaveHub
/// @notice Mock Aave V4 Hub on L1 (Ethereum Sepolia). Holds USDC reserves
///         and funds the CCIPLiquidityRelay for cross-chain top-ups.
contract MockAaveHub is Ownable {
    using SafeERC20 for IERC20;

    IERC20 public immutable i_usdc;
    address public s_relay;

    uint256 public s_totalDeposited;
    uint256 public s_totalWithdrawn;

    event Deposited(address indexed depositor, uint256 amount);
    event RelayFunded(uint256 amount);

    error MockAaveHub__InsufficientReserves();

    constructor(address _usdc) Ownable(msg.sender) {
        i_usdc = IERC20(_usdc);
    }

    function setRelay(address _relay) external onlyOwner {
        s_relay = _relay;
    }

    /// @notice Deposit USDC reserves into the Hub.
    function deposit(uint256 amount) external {
        i_usdc.safeTransferFrom(msg.sender, address(this), amount);
        s_totalDeposited += amount;
        emit Deposited(msg.sender, amount);
    }

    /// @notice Fund the relay with USDC for cross-chain fulfillment.
    function fundRelay(uint256 amount) external onlyOwner {
        uint256 balance = i_usdc.balanceOf(address(this));
        if (balance < amount) revert MockAaveHub__InsufficientReserves();

        i_usdc.approve(s_relay, amount);
        // The relay will pull funds via transferFrom
        i_usdc.safeTransfer(s_relay, amount);
        s_totalWithdrawn += amount;

        emit RelayFunded(amount);
    }

    function reserves() external view returns (uint256) {
        return i_usdc.balanceOf(address(this));
    }
}
