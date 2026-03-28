// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {CCIPLiquidityRelay} from "../../src/bridge/CCIPLiquidityRelay.sol";
import {MockCCIPRouter} from "../../src/mock/MockCCIPRouter.sol";
import {MockERC20} from "../../src/mock/MockERC20.sol";
import {MockAaveHub} from "../../src/mock/MockAaveHub.sol";
import {USDCRouter} from "../../src/usdc/USDCRouter.sol";
import {CCIPTypes} from "../../src/bridge/ICCIPRouter.sol";

/// @title Full CCIP round-trip test: Spoke → Hub → Spoke
contract CCIPLiquidityRelayTest is Test {
    // Spoke-side contracts
    CCIPLiquidityRelay spokeRelay;
    USDCRouter usdcRouter;

    // Hub-side contracts
    CCIPLiquidityRelay hubRelay;
    MockAaveHub hub;

    // Shared infra (in real life these would be on different chains)
    MockCCIPRouter ccipRouter;
    MockERC20 usdc;

    address owner = address(this);
    address spokeAddr = makeAddr("spoke");
    address alice = makeAddr("alice");

    uint64 constant HUB_CHAIN = 1;
    uint64 constant SPOKE_CHAIN = 2;

    function setUp() public {
        usdc = new MockERC20("USDC", "USDC", 6);
        ccipRouter = new MockCCIPRouter();

        // ── Deploy Spoke-side ──
        spokeRelay = new CCIPLiquidityRelay(address(ccipRouter), address(usdc));
        usdcRouter = new USDCRouter(address(usdc), address(spokeRelay));

        // ── Deploy Hub-side ──
        hubRelay = new CCIPLiquidityRelay(address(ccipRouter), address(usdc));
        hub = new MockAaveHub(address(usdc));

        // ── Configure Spoke relay ──
        spokeRelay.setHubChainSelector(HUB_CHAIN);
        spokeRelay.setSpokeChainSelector(SPOKE_CHAIN);
        spokeRelay.setHubRelay(address(hubRelay));
        spokeRelay.setSpokeRelay(address(spokeRelay));
        spokeRelay.setUSDCRouter(address(usdcRouter));

        // ── Configure Hub relay ──
        hubRelay.setHubChainSelector(HUB_CHAIN);
        hubRelay.setSpokeChainSelector(SPOKE_CHAIN);
        hubRelay.setSpokeRelay(address(spokeRelay));
        hubRelay.setHubRelay(address(hubRelay));
        hubRelay.setUSDCRouter(address(usdcRouter)); // not used on hub side, but set for completeness

        // ── Configure USDC Router ──
        usdcRouter.setSpoke(spokeAddr);

        // ── Fund Hub with USDC ──
        usdc.mint(owner, 5_000_000e6);
        usdc.approve(address(hub), 5_000_000e6);
        hub.deposit(5_000_000e6);

        // Fund hub relay with USDC (simulates hub funding the relay)
        hub.setRelay(address(hubRelay));
        hub.fundRelay(2_000_000e6);

        // Fund relays with ETH for CCIP fees
        vm.deal(address(spokeRelay), 10 ether);
        vm.deal(address(hubRelay), 10 ether);
    }

    // ══════════════════════════════════════════
    // Full round-trip: Spoke requests → Hub fulfills → Spoke receives
    // ══════════════════════════════════════════

    function test_fullCCIPRoundTrip() public {
        uint256 borrowAmount = 200_000e6;

        // Step 1: Spoke requests liquidity (no local USDC)
        vm.prank(spokeAddr);
        (bool fulfilled, bytes32 requestId) = usdcRouter.routeBorrow(alice, borrowAmount);
        assertFalse(fulfilled);
        assertEq(ccipRouter.pendingCount(), 1);

        // Step 2: Deliver the request to Hub relay (simulates CCIP cross-chain delivery)
        ccipRouter.deliverMessage(0, SPOKE_CHAIN);

        // Hub relay should have sent USDC back via CCIP
        assertEq(ccipRouter.pendingCount(), 2); // original request + hub's response

        // Step 3: Deliver the USDC fulfillment back to Spoke relay
        ccipRouter.deliverMessage(1, HUB_CHAIN);

        // Step 4: Fulfill the pending borrow on the USDC Router
        usdcRouter.fulfillPendingBorrow(requestId);

        // ── Verify ──
        assertEq(usdc.balanceOf(alice), borrowAmount);

        (address borrower, uint256 amount, bool isFulfilled) = usdcRouter.s_pendingBorrows(requestId);
        assertEq(borrower, alice);
        assertEq(amount, borrowAmount);
        assertTrue(isFulfilled);
    }

    function test_hubRelayHasUSDC() public view {
        assertEq(usdc.balanceOf(address(hubRelay)), 2_000_000e6);
    }

    function test_hubReserves() public view {
        assertEq(hub.reserves(), 3_000_000e6); // 5M deposited - 2M funded to relay
    }

    // ══════════════════════════════════════════
    // Access control
    // ══════════════════════════════════════════

    function test_revert_ccipReceive_notRouter() public {
        CCIPTypes.Any2EVMMessage memory fakeMsg;
        fakeMsg.sender = abi.encode(address(spokeRelay));

        vm.prank(alice);
        vm.expectRevert(CCIPLiquidityRelay.CCIPLiquidityRelay__OnlyRouter.selector);
        hubRelay.ccipReceive(fakeMsg);
    }

    function test_revert_requestLiquidity_notUSDCRouter() public {
        vm.prank(alice);
        vm.expectRevert(CCIPLiquidityRelay.CCIPLiquidityRelay__OnlyUSDCRouter.selector);
        spokeRelay.requestLiquidity(100e6, alice);
    }

    // ══════════════════════════════════════════
    // Fund relay
    // ══════════════════════════════════════════

    function test_fundRelay() public {
        usdc.mint(alice, 100_000e6);
        vm.startPrank(alice);
        usdc.approve(address(hubRelay), 100_000e6);
        hubRelay.fundRelay(100_000e6);
        vm.stopPrank();

        assertEq(usdc.balanceOf(address(hubRelay)), 2_100_000e6);
    }

    // ══════════════════════════════════════════
    // Multiple requests
    // ══════════════════════════════════════════

    function test_multipleRequests() public {
        address bob = makeAddr("bob");

        // Request 1: Alice
        vm.prank(spokeAddr);
        (bool f1, bytes32 r1) = usdcRouter.routeBorrow(alice, 100_000e6);
        assertFalse(f1);

        // Request 2: Bob
        vm.prank(spokeAddr);
        (bool f2, bytes32 r2) = usdcRouter.routeBorrow(bob, 150_000e6);
        assertFalse(f2);

        assertTrue(r1 != r2); // unique request IDs
        assertEq(ccipRouter.pendingCount(), 2);
        assertEq(usdcRouter.pendingCount(), 2);
    }

    // ══════════════════════════════════════════
    // Hub insufficient balance
    // ══════════════════════════════════════════

    function test_revert_hubInsufficientBalance() public {
        // Request more than hub relay has
        vm.prank(spokeAddr);
        usdcRouter.routeBorrow(alice, 3_000_000e6); // hub relay only has 2M

        // Delivery should revert when hub tries to fulfill
        vm.expectRevert(CCIPLiquidityRelay.CCIPLiquidityRelay__InsufficientBalance.selector);
        ccipRouter.deliverMessage(0, SPOKE_CHAIN);
    }
}
