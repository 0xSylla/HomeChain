// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {PropertyNFT} from "../../src/nft/PropertyNFT.sol";
import {PropertyRegistry} from "../../src/nft/PropertyRegistry.sol";
import {MockPropertyOracle} from "../../src/oracle/MockPropertyOracle.sol";

contract PropertyNFTTest is Test {
    PropertyNFT nft;
    PropertyRegistry registry;
    MockPropertyOracle oracle;

    address owner = address(this);
    address alice = makeAddr("alice");
    address bob = makeAddr("bob");
    address spokeAddr = makeAddr("spoke");

    uint256 constant TOKEN_ID = 1;
    uint256 constant APPRAISED_VALUE = 500_000e8; // $500k
    uint256 constant LTV = 6000; // 60%
    uint8 constant RISK_TIER = 1; // Prime

    function setUp() public {
        nft = new PropertyNFT();
        oracle = new MockPropertyOracle();
        registry = new PropertyRegistry(address(nft), address(oracle));

        // Wire up permissions
        nft.setRegistry(address(registry));
        nft.setSpoke(spokeAddr);
        oracle.transferOwnership(address(registry));

        // Allowlist alice
        registry.setAllowlist(alice, true);
    }

    // ===================== Minting =====================

    function test_mintProperty() public {
        registry.mintProperty(alice, TOKEN_ID, APPRAISED_VALUE, LTV, RISK_TIER);

        assertEq(nft.ownerOf(TOKEN_ID), alice);
        (uint256 val, uint256 ltv, uint8 tier, uint40 updated, bool locked) = nft.s_properties(TOKEN_ID);
        assertEq(val, APPRAISED_VALUE);
        assertEq(ltv, LTV);
        assertEq(tier, RISK_TIER);
        assertGt(updated, 0);
        assertFalse(locked);
    }

    function test_mintProperty_setsOraclePrice() public {
        registry.mintProperty(alice, TOKEN_ID, APPRAISED_VALUE, LTV, RISK_TIER);

        // Oracle should now have a price for this tokenId
        // We need to call through the oracle — ownership was transferred to registry
        // but getPrice is view so anyone can call it
        (int256 price,) = oracle.getPrice(TOKEN_ID);
        assertEq(price, int256(APPRAISED_VALUE));
    }

    function test_revert_mintNotAllowlisted() public {
        vm.expectRevert(abi.encodeWithSelector(PropertyRegistry.PropertyRegistry__NotAllowlisted.selector, bob));
        registry.mintProperty(bob, TOKEN_ID, APPRAISED_VALUE, LTV, RISK_TIER);
    }

    function test_revert_mintInvalidLTV_zero() public {
        vm.expectRevert(PropertyRegistry.PropertyRegistry__InvalidLTV.selector);
        registry.mintProperty(alice, TOKEN_ID, APPRAISED_VALUE, 0, RISK_TIER);
    }

    function test_revert_mintInvalidLTV_tooHigh() public {
        vm.expectRevert(PropertyRegistry.PropertyRegistry__InvalidLTV.selector);
        registry.mintProperty(alice, TOKEN_ID, APPRAISED_VALUE, 10_001, RISK_TIER);
    }

    function test_revert_mintInvalidRiskTier() public {
        vm.expectRevert(PropertyRegistry.PropertyRegistry__InvalidRiskTier.selector);
        registry.mintProperty(alice, TOKEN_ID, APPRAISED_VALUE, LTV, 0);
    }

    function test_revert_mintDuplicate() public {
        registry.mintProperty(alice, TOKEN_ID, APPRAISED_VALUE, LTV, RISK_TIER);
        vm.expectRevert(abi.encodeWithSelector(PropertyNFT.PropertyNFT__AlreadyMinted.selector, TOKEN_ID));
        registry.mintProperty(alice, TOKEN_ID, APPRAISED_VALUE, LTV, RISK_TIER);
    }

    function test_revert_mintNotRegistry() public {
        vm.prank(alice);
        vm.expectRevert(PropertyNFT.PropertyNFT__OnlyRegistry.selector);
        nft.mint(alice, TOKEN_ID, APPRAISED_VALUE, LTV, RISK_TIER);
    }

    // ===================== Locking =====================

    function test_lockAndUnlock() public {
        registry.mintProperty(alice, TOKEN_ID, APPRAISED_VALUE, LTV, RISK_TIER);

        vm.prank(spokeAddr);
        nft.lock(TOKEN_ID);
        (,,,, bool locked) = nft.s_properties(TOKEN_ID);
        assertTrue(locked);

        vm.prank(spokeAddr);
        nft.unlock(TOKEN_ID);
        (,,,, bool locked2) = nft.s_properties(TOKEN_ID);
        assertFalse(locked2);
    }

    function test_revert_lockNotSpoke() public {
        registry.mintProperty(alice, TOKEN_ID, APPRAISED_VALUE, LTV, RISK_TIER);
        vm.expectRevert(PropertyNFT.PropertyNFT__OnlySpoke.selector);
        nft.lock(TOKEN_ID);
    }

    function test_revert_lockAlreadyLocked() public {
        registry.mintProperty(alice, TOKEN_ID, APPRAISED_VALUE, LTV, RISK_TIER);
        vm.prank(spokeAddr);
        nft.lock(TOKEN_ID);

        vm.prank(spokeAddr);
        vm.expectRevert(abi.encodeWithSelector(PropertyNFT.PropertyNFT__PropertyIsLocked.selector, TOKEN_ID));
        nft.lock(TOKEN_ID);
    }

    function test_revert_unlockNotLocked() public {
        registry.mintProperty(alice, TOKEN_ID, APPRAISED_VALUE, LTV, RISK_TIER);

        vm.prank(spokeAddr);
        vm.expectRevert(abi.encodeWithSelector(PropertyNFT.PropertyNFT__PropertyNotLocked.selector, TOKEN_ID));
        nft.unlock(TOKEN_ID);
    }

    // ===================== Transfer restrictions =====================

    function test_revert_transferWhenLocked() public {
        registry.mintProperty(alice, TOKEN_ID, APPRAISED_VALUE, LTV, RISK_TIER);

        vm.prank(spokeAddr);
        nft.lock(TOKEN_ID);

        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(PropertyNFT.PropertyNFT__PropertyIsLocked.selector, TOKEN_ID));
        nft.transferFrom(alice, bob, TOKEN_ID);
    }

    function test_transferWhenUnlocked() public {
        registry.mintProperty(alice, TOKEN_ID, APPRAISED_VALUE, LTV, RISK_TIER);

        vm.prank(alice);
        nft.transferFrom(alice, bob, TOKEN_ID);
        assertEq(nft.ownerOf(TOKEN_ID), bob);
    }

    // ===================== Token URI =====================

    function test_tokenURI_returnsValidBase64() public {
        registry.mintProperty(alice, TOKEN_ID, APPRAISED_VALUE, LTV, RISK_TIER);

        string memory uri = nft.tokenURI(TOKEN_ID);
        // Should start with data:application/json;base64,
        assertTrue(bytes(uri).length > 35);
        // Check prefix
        bytes memory prefix = bytes("data:application/json;base64,");
        for (uint256 i; i < prefix.length; i++) {
            assertEq(bytes(uri)[i], prefix[i]);
        }
    }

    function test_revert_tokenURI_nonexistent() public {
        vm.expectRevert();
        nft.tokenURI(999);
    }

    // ===================== Update appraisal =====================

    function test_updateAppraisal() public {
        registry.mintProperty(alice, TOKEN_ID, APPRAISED_VALUE, LTV, RISK_TIER);

        uint256 newValue = 600_000e8;
        // Must call through registry (the authorized caller)
        vm.prank(address(registry));
        nft.updateAppraisal(TOKEN_ID, newValue);

        (uint256 val,,,,) = nft.s_properties(TOKEN_ID);
        assertEq(val, newValue);
    }

    function test_revert_updateAppraisalNotRegistry() public {
        registry.mintProperty(alice, TOKEN_ID, APPRAISED_VALUE, LTV, RISK_TIER);

        vm.prank(alice);
        vm.expectRevert(PropertyNFT.PropertyNFT__OnlyRegistry.selector);
        nft.updateAppraisal(TOKEN_ID, 600_000e8);
    }
}
