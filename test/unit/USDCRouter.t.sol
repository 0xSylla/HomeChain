// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {USDCRouter} from "../../src/usdc/USDCRouter.sol";
import {CCIPLiquidityRelay} from "../../src/bridge/CCIPLiquidityRelay.sol";
import {MockCCIPRouter} from "../../src/mock/MockCCIPRouter.sol";
import {MockERC20} from "../../src/mock/MockERC20.sol";

contract USDCRouterTest is Test {
    USDCRouter router;
    CCIPLiquidityRelay spokeRelay;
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

        spokeRelay = new CCIPLiquidityRelay(address(ccipRouter), address(usdc));
        router = new USDCRouter(address(usdc), address(spokeRelay));

        // Configure relay
        spokeRelay.setHubChainSelector(HUB_CHAIN);
        spokeRelay.setSpokeChainSelector(SPOKE_CHAIN);
        spokeRelay.setUSDCRouter(address(router));

        // Configure router
        router.setSpoke(spokeAddr);

        // Fund relay with ETH for CCIP fees
        vm.deal(address(spokeRelay), 10 ether);
    }

    // ══════════════════════════════════════════
    // Local fulfillment
    // ══════════════════════════════════════════

    function test_localFulfillment() public {
        // Fund router with local USDC
        usdc.mint(owner, 500_000e6);
        usdc.approve(address(router), 500_000e6);
        router.depositLiquidity(500_000e6);

        vm.prank(spokeAddr);
        (bool fulfilled, bytes32 requestId) = router.routeBorrow(alice, 100_000e6);

        assertTrue(fulfilled);
        assertEq(requestId, bytes32(0));
        assertEq(usdc.balanceOf(alice), 100_000e6);
    }

    function test_revert_routeBorrow_notSpoke() public {
        vm.prank(alice);
        vm.expectRevert(USDCRouter.USDCRouter__OnlySpoke.selector);
        router.routeBorrow(alice, 100e6);
    }

    function test_revert_routeBorrow_zeroAmount() public {
        vm.prank(spokeAddr);
        vm.expectRevert(USDCRouter.USDCRouter__ZeroAmount.selector);
        router.routeBorrow(alice, 0);
    }

    // ══════════════════════════════════════════
    // Cross-chain request
    // ══════════════════════════════════════════

    function test_crossChainRequest() public {
        // No local liquidity → should fire CCIP request
        address hubRelayAddr = makeAddr("hubRelay");
        spokeRelay.setHubRelay(hubRelayAddr);

        vm.prank(spokeAddr);
        (bool fulfilled, bytes32 requestId) = router.routeBorrow(alice, 200_000e6);

        assertFalse(fulfilled);
        assertTrue(requestId != bytes32(0));

        // Check pending borrow stored
        (address borrower, uint256 amount, bool isFulfilled) = router.s_pendingBorrows(requestId);
        assertEq(borrower, alice);
        assertEq(amount, 200_000e6);
        assertFalse(isFulfilled);

        // Check CCIP message was sent
        assertEq(ccipRouter.pendingCount(), 1);
    }

    // ══════════════════════════════════════════
    // Fulfill pending borrow
    // ══════════════════════════════════════════

    function test_fulfillPendingBorrow() public {
        address hubRelayAddr = makeAddr("hubRelay");
        spokeRelay.setHubRelay(hubRelayAddr);

        vm.prank(spokeAddr);
        (, bytes32 requestId) = router.routeBorrow(alice, 200_000e6);

        // Simulate USDC arriving at the router (from relay fulfillment)
        usdc.mint(address(router), 200_000e6);

        // Anyone can call fulfillPendingBorrow
        router.fulfillPendingBorrow(requestId);

        assertEq(usdc.balanceOf(alice), 200_000e6);
        (,, bool isFulfilled) = router.s_pendingBorrows(requestId);
        assertTrue(isFulfilled);
    }

    function test_revert_fulfillPendingBorrow_notExist() public {
        vm.expectRevert(abi.encodeWithSelector(USDCRouter.USDCRouter__NoPendingBorrow.selector, bytes32(uint256(999))));
        router.fulfillPendingBorrow(bytes32(uint256(999)));
    }

    function test_revert_fulfillPendingBorrow_alreadyFulfilled() public {
        address hubRelayAddr = makeAddr("hubRelay");
        spokeRelay.setHubRelay(hubRelayAddr);

        vm.prank(spokeAddr);
        (, bytes32 requestId) = router.routeBorrow(alice, 100_000e6);

        usdc.mint(address(router), 100_000e6);
        router.fulfillPendingBorrow(requestId);

        vm.expectRevert(abi.encodeWithSelector(USDCRouter.USDCRouter__AlreadyFulfilled.selector, requestId));
        router.fulfillPendingBorrow(requestId);
    }
}
