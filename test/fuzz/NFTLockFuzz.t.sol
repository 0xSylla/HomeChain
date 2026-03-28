// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {PropertyNFT} from "../../src/nft/PropertyNFT.sol";
import {PropertyRegistry} from "../../src/nft/PropertyRegistry.sol";
import {MockPropertyOracle} from "../../src/oracle/MockPropertyOracle.sol";

/// @title NFTLockFuzz
/// @notice Fuzz tests proving locked NFTs cannot be transferred under any circumstances.
contract NFTLockFuzz is Test {
    PropertyNFT nft;
    PropertyRegistry registry;
    MockPropertyOracle oracle;

    address alice = makeAddr("alice");
    address bob = makeAddr("bob");
    address spokeAddr = makeAddr("spoke");

    function setUp() public {
        nft = new PropertyNFT();
        oracle = new MockPropertyOracle();
        registry = new PropertyRegistry(address(nft), address(oracle));

        nft.setRegistry(address(registry));
        nft.setSpoke(spokeAddr);
        oracle.transferOwnership(address(registry));

        registry.setAllowlist(alice, true);
    }

    /// @notice A locked NFT always reverts on transferFrom regardless of caller.
    function testFuzz_lockedNFTCannotTransfer(address caller, address to) public {
        vm.assume(caller != address(0));
        vm.assume(to != address(0));

        uint256 tokenId = 1;
        registry.mintProperty(alice, tokenId, 500_000e8, 6000, 1);

        // Lock it
        vm.prank(spokeAddr);
        nft.lock(tokenId);

        // Even if alice approves caller
        vm.prank(alice);
        nft.approve(caller, tokenId);

        // Transfer must revert
        vm.prank(caller);
        vm.expectRevert(abi.encodeWithSelector(PropertyNFT.PropertyNFT__PropertyIsLocked.selector, tokenId));
        nft.transferFrom(alice, to, tokenId);
    }

    /// @notice A locked NFT always reverts on safeTransferFrom regardless of caller.
    function testFuzz_lockedNFTCannotSafeTransfer(address caller, address to) public {
        vm.assume(caller != address(0));
        vm.assume(to != address(0));
        vm.assume(to.code.length == 0); // avoid calling code on random addresses

        uint256 tokenId = 2;
        registry.mintProperty(alice, tokenId, 500_000e8, 6000, 1);

        vm.prank(spokeAddr);
        nft.lock(tokenId);

        vm.prank(alice);
        nft.approve(caller, tokenId);

        vm.prank(caller);
        vm.expectRevert(abi.encodeWithSelector(PropertyNFT.PropertyNFT__PropertyIsLocked.selector, tokenId));
        nft.safeTransferFrom(alice, to, tokenId);
    }

    /// @notice After unlock, the NFT can be freely transferred.
    function testFuzz_unlockedNFTCanTransfer(address to) public {
        vm.assume(to != address(0));
        vm.assume(to != alice);
        vm.assume(to.code.length == 0);

        uint256 tokenId = 3;
        registry.mintProperty(alice, tokenId, 500_000e8, 6000, 1);

        // Lock then unlock
        vm.prank(spokeAddr);
        nft.lock(tokenId);
        vm.prank(spokeAddr);
        nft.unlock(tokenId);

        // Should succeed
        vm.prank(alice);
        nft.transferFrom(alice, to, tokenId);
        assertEq(nft.ownerOf(tokenId), to);
    }

    /// @notice Lock state is correctly tracked across multiple lock/unlock cycles.
    function testFuzz_lockUnlockCycles(uint8 cycles) public {
        cycles = uint8(bound(cycles, 1, 20));

        uint256 tokenId = 4;
        registry.mintProperty(alice, tokenId, 500_000e8, 6000, 1);

        for (uint8 i; i < cycles; i++) {
            // Lock
            vm.prank(spokeAddr);
            nft.lock(tokenId);
            (,,,, bool locked) = nft.s_properties(tokenId);
            assertTrue(locked);

            // Transfer should fail
            vm.prank(alice);
            vm.expectRevert();
            nft.transferFrom(alice, bob, tokenId);

            // Unlock
            vm.prank(spokeAddr);
            nft.unlock(tokenId);
            (,,,, bool unlocked) = nft.s_properties(tokenId);
            assertFalse(unlocked);
        }
    }
}
