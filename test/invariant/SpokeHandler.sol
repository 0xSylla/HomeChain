// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {HomeChainSpoke} from "../../src/core/HomeChainSpoke.sol";
import {PropertyNFT} from "../../src/nft/PropertyNFT.sol";
import {PropertyRegistry} from "../../src/nft/PropertyRegistry.sol";
import {MockPropertyOracle} from "../../src/oracle/MockPropertyOracle.sol";
import {MockERC20} from "../../src/mock/MockERC20.sol";

/// @title SpokeHandler
/// @notice Guides the fuzzer toward meaningful action sequences on the Spoke.
contract SpokeHandler is Test {
    HomeChainSpoke public spoke;
    PropertyNFT public nft;
    PropertyRegistry public registry;
    MockPropertyOracle public oracle;
    MockERC20 public usdc;

    address[] public actors;
    mapping(address => uint256) public actorTokenIds;
    uint256 private _nextTokenId = 100;

    // Ghost variables for tracking invariants
    uint256 public ghost_totalBorrowed;
    uint256 public ghost_totalRepaid;
    uint256 public ghost_depositsCount;
    uint256 public ghost_borrowCount;

    constructor(
        address _spoke,
        address _nft,
        address _registry,
        address _oracle,
        address _usdc
    ) {
        spoke = HomeChainSpoke(_spoke);
        nft = PropertyNFT(_nft);
        registry = PropertyRegistry(_registry);
        oracle = MockPropertyOracle(_oracle);
        usdc = MockERC20(_usdc);

        // Pre-create actors
        for (uint256 i; i < 5; i++) {
            address actor = address(uint160(0x1000 + i));
            actors.push(actor);
        }
    }

    // ── Actions ──

    function depositCollateral(uint256 actorSeed) external {
        address actor = _getActor(actorSeed);
        if (actorTokenIds[actor] != 0) return; // already has collateral

        uint256 tokenId = _nextTokenId++;
        uint256 value = 500_000e8; // $500k
        uint256 ltv = 6000; // 60%

        // Mint property to actor (called as owner)
        registry.setAllowlist(actor, true);
        registry.mintProperty(actor, tokenId, value, ltv, 1);

        // Actor deposits collateral
        vm.startPrank(actor);
        nft.approve(address(spoke), tokenId);
        spoke.depositCollateral(tokenId);
        vm.stopPrank();

        actorTokenIds[actor] = tokenId;
        ghost_depositsCount++;
    }

    function borrow(uint256 actorSeed, uint256 amount) external {
        address actor = _getActor(actorSeed);
        if (actorTokenIds[actor] == 0) return; // no collateral

        // Bound amount to max borrow ($300k USDC)
        amount = bound(amount, 1e6, 300_000e6);

        // Check if borrow would exceed LTV
        (uint256 tokenId,) = spoke.s_positions(actor);
        if (tokenId == 0) return;

        vm.prank(actor);
        try spoke.borrow(amount, address(usdc)) {
            ghost_totalBorrowed += amount;
            ghost_borrowCount++;
        } catch {}
    }

    function repay(uint256 actorSeed, uint256 amount) external {
        address actor = _getActor(actorSeed);
        uint256 debt = spoke.getDebt(actor, address(usdc));
        if (debt == 0) return;

        amount = bound(amount, 1, debt);

        // Mint USDC to actor for repayment
        usdc.mint(actor, amount);

        vm.startPrank(actor);
        usdc.approve(address(spoke), amount);
        spoke.repay(amount, address(usdc));
        vm.stopPrank();

        ghost_totalRepaid += amount;
    }

    function warpTime(uint256 seconds_) external {
        seconds_ = bound(seconds_, 1, 30 days);
        vm.warp(block.timestamp + seconds_);
    }

    // ── Helpers ──

    function _getActor(uint256 seed) internal view returns (address) {
        return actors[seed % actors.length];
    }

    function actorCount() external view returns (uint256) {
        return actors.length;
    }
}
