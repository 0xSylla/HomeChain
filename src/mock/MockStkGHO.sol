// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

/// @title MockStkGHO
/// @notice Simplified staking contract for GHO. Tracks deposits per user
///         and accrues a fixed yield rate (for demo purposes).
contract MockStkGHO {
    using SafeERC20 for IERC20;

    IERC20 public immutable i_gho;

    uint256 public constant YIELD_RATE_BPS = 300; // 3% annualized
    uint256 public constant BPS = 10_000;
    uint256 public constant SECONDS_PER_YEAR = 365 days;

    struct Stake {
        uint256 amount;
        uint256 lastUpdate;
        uint256 accruedYield;
    }

    mapping(address => Stake) public s_stakes;
    uint256 public s_totalStaked;

    event Staked(address indexed user, uint256 amount);
    event Unstaked(address indexed user, uint256 amount, uint256 yield);

    error MockStkGHO__ZeroAmount();
    error MockStkGHO__InsufficientStake();

    constructor(address _gho) {
        i_gho = IERC20(_gho);
    }

    function stake(uint256 amount) external {
        if (amount == 0) revert MockStkGHO__ZeroAmount();

        Stake storage s = s_stakes[msg.sender];
        _accrueYield(s);

        i_gho.safeTransferFrom(msg.sender, address(this), amount);
        s.amount += amount;
        s_totalStaked += amount;

        emit Staked(msg.sender, amount);
    }

    function unstake(uint256 amount) external {
        if (amount == 0) revert MockStkGHO__ZeroAmount();

        Stake storage s = s_stakes[msg.sender];
        if (amount > s.amount) revert MockStkGHO__InsufficientStake();

        _accrueYield(s);

        s.amount -= amount;
        s_totalStaked -= amount;

        uint256 yield = s.accruedYield;
        s.accruedYield = 0;

        // Transfer staked amount back (yield is tracked but not minted in this mock)
        i_gho.safeTransfer(msg.sender, amount);

        emit Unstaked(msg.sender, amount, yield);
    }

    function pendingYield(address user) external view returns (uint256) {
        Stake memory s = s_stakes[user];
        uint256 elapsed = block.timestamp - s.lastUpdate;
        uint256 newYield = s.amount * YIELD_RATE_BPS * elapsed / (BPS * SECONDS_PER_YEAR);
        return s.accruedYield + newYield;
    }

    function _accrueYield(Stake storage s) internal {
        if (s.lastUpdate > 0 && s.amount > 0) {
            uint256 elapsed = block.timestamp - s.lastUpdate;
            s.accruedYield += s.amount * YIELD_RATE_BPS * elapsed / (BPS * SECONDS_PER_YEAR);
        }
        s.lastUpdate = block.timestamp;
    }
}
