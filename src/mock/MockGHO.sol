// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";

/// @title MockGHO
/// @notice Mock GHO token with facilitator-based mint/burn access control.
///         Each facilitator has a bucket (max mintable cap) and tracked minted amount.
contract MockGHO is ERC20, Ownable {
    struct Facilitator {
        uint256 bucketCapacity; // max GHO this facilitator can have minted
        uint256 bucketLevel;    // current amount minted by this facilitator
        bool isActive;
    }

    mapping(address => Facilitator) public s_facilitators;

    event FacilitatorAdded(address indexed facilitator, uint256 bucketCapacity);
    event FacilitatorRemoved(address indexed facilitator);
    event BucketCapacityUpdated(address indexed facilitator, uint256 newCapacity);

    error MockGHO__NotFacilitator(address caller);
    error MockGHO__BucketCapacityExceeded(uint256 requested, uint256 available);
    error MockGHO__BurnExceedsBucketLevel(uint256 amount, uint256 level);

    constructor() ERC20("GHO Stablecoin", "GHO") Ownable(msg.sender) {}

    function addFacilitator(address facilitator, uint256 bucketCapacity) external onlyOwner {
        s_facilitators[facilitator] = Facilitator({
            bucketCapacity: bucketCapacity,
            bucketLevel: 0,
            isActive: true
        });
        emit FacilitatorAdded(facilitator, bucketCapacity);
    }

    function removeFacilitator(address facilitator) external onlyOwner {
        s_facilitators[facilitator].isActive = false;
        emit FacilitatorRemoved(facilitator);
    }

    function updateBucketCapacity(address facilitator, uint256 newCapacity) external onlyOwner {
        s_facilitators[facilitator].bucketCapacity = newCapacity;
        emit BucketCapacityUpdated(facilitator, newCapacity);
    }

    /// @notice Mint GHO. Only callable by active facilitators within their bucket.
    function mint(address to, uint256 amount) external {
        Facilitator storage f = s_facilitators[msg.sender];
        if (!f.isActive) revert MockGHO__NotFacilitator(msg.sender);
        if (f.bucketLevel + amount > f.bucketCapacity) {
            revert MockGHO__BucketCapacityExceeded(amount, f.bucketCapacity - f.bucketLevel);
        }
        f.bucketLevel += amount;
        _mint(to, amount);
    }

    /// @notice Burn GHO. Only callable by active facilitators.
    function burn(uint256 amount) external {
        Facilitator storage f = s_facilitators[msg.sender];
        if (!f.isActive) revert MockGHO__NotFacilitator(msg.sender);
        if (amount > f.bucketLevel) revert MockGHO__BurnExceedsBucketLevel(amount, f.bucketLevel);
        f.bucketLevel -= amount;
        _burn(msg.sender, amount);
    }
}
