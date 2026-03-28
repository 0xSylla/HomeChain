// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {HomeLoanFacilitator, IFlashBorrower} from "../../src/gho/HomeLoanFacilitator.sol";
import {MockGHO} from "../../src/mock/MockGHO.sol";
import {MockStkGHO} from "../../src/mock/MockStkGHO.sol";

contract HomeLoanFacilitatorTest is Test {
    HomeLoanFacilitator facilitator;
    MockGHO gho;
    MockStkGHO stkGho;

    address owner = address(this);
    address spokeAddr = makeAddr("spoke");
    address alice = makeAddr("alice");

    uint256 constant BUCKET_CAP = 10_000_000e18; // 10M GHO
    uint256 constant AUTO_STAKE_BPS = 2000; // 20%
    uint256 constant FLASH_FEE_BPS = 9; // 0.09%

    function setUp() public {
        gho = new MockGHO();
        stkGho = new MockStkGHO(address(gho));
        facilitator = new HomeLoanFacilitator(address(gho), address(stkGho), AUTO_STAKE_BPS, FLASH_FEE_BPS);

        // Register facilitator in GHO token
        gho.addFacilitator(address(facilitator), BUCKET_CAP);

        // Set spoke
        facilitator.setSpoke(spokeAddr);
    }

    // ══════════════════════════════════════════
    // Mint GHO
    // ══════════════════════════════════════════

    function test_mintGHO() public {
        uint256 amount = 100_000e18;

        vm.prank(spokeAddr);
        uint256 net = facilitator.mintGHO(alice, amount);

        // 20% staked, 80% to borrower
        uint256 expectedStake = amount * AUTO_STAKE_BPS / 10_000;
        uint256 expectedNet = amount - expectedStake;

        assertEq(net, expectedNet);
        assertEq(gho.balanceOf(alice), expectedNet);
        assertEq(facilitator.s_totalMinted(), amount);

        // Check stkGHO received the stake
        (uint256 staked,,) = stkGho.s_stakes(address(facilitator));
        assertEq(staked, expectedStake);
    }

    function test_mintGHO_zeroAutoStake() public {
        facilitator.setAutoStakeBps(0);

        vm.prank(spokeAddr);
        uint256 net = facilitator.mintGHO(alice, 50_000e18);

        assertEq(net, 50_000e18);
        assertEq(gho.balanceOf(alice), 50_000e18);
    }

    function test_revert_mintGHO_notSpoke() public {
        vm.prank(alice);
        vm.expectRevert(HomeLoanFacilitator.HomeLoanFacilitator__OnlySpoke.selector);
        facilitator.mintGHO(alice, 100e18);
    }

    function test_revert_mintGHO_zeroAmount() public {
        vm.prank(spokeAddr);
        vm.expectRevert(HomeLoanFacilitator.HomeLoanFacilitator__ZeroAmount.selector);
        facilitator.mintGHO(alice, 0);
    }

    function test_revert_mintGHO_exceedsBucket() public {
        vm.prank(spokeAddr);
        vm.expectRevert();
        facilitator.mintGHO(alice, BUCKET_CAP + 1);
    }

    // ══════════════════════════════════════════
    // Burn GHO
    // ══════════════════════════════════════════

    function test_burnGHO() public {
        // Mint first
        vm.prank(spokeAddr);
        facilitator.mintGHO(alice, 100_000e18);

        // Alice sends GHO to facilitator (simulating repay flow)
        uint256 burnAmount = 50_000e18;
        vm.prank(alice);
        IERC20(address(gho)).transfer(address(facilitator), burnAmount);

        // Spoke calls burn
        vm.prank(spokeAddr);
        facilitator.burnGHO(burnAmount);

        assertEq(facilitator.s_totalMinted(), 50_000e18);
    }

    function test_revert_burnGHO_notSpoke() public {
        vm.prank(alice);
        vm.expectRevert(HomeLoanFacilitator.HomeLoanFacilitator__OnlySpoke.selector);
        facilitator.burnGHO(100e18);
    }

    function test_revert_burnGHO_zeroAmount() public {
        vm.prank(spokeAddr);
        vm.expectRevert(HomeLoanFacilitator.HomeLoanFacilitator__ZeroAmount.selector);
        facilitator.burnGHO(0);
    }

    // ══════════════════════════════════════════
    // Flash Mint
    // ══════════════════════════════════════════

    function test_flashMint() public {
        uint256 amount = 1_000_000e18;
        uint256 fee = amount * FLASH_FEE_BPS / 10_000; // 900 GHO

        // Deploy a mock flash borrower
        MockFlashBorrower borrower = new MockFlashBorrower(address(gho));

        // Mint fee amount to borrower so they can repay principal + fee
        gho.addFacilitator(address(this), type(uint256).max);
        gho.mint(address(borrower), fee);

        facilitator.flashMint(address(borrower), amount, "");

        // Borrower should have 0 GHO (returned principal + fee)
        assertEq(gho.balanceOf(address(borrower)), 0);
        // Fee should be in the facilitator
        assertEq(gho.balanceOf(address(facilitator)), fee);
        // Bucket level should be net zero (minted then burned)
        (,uint256 level,) = gho.s_facilitators(address(facilitator));
        assertEq(level, 0);
    }

    function test_flashFee() public view {
        uint256 fee = facilitator.flashFee(1_000_000e18);
        assertEq(fee, 900e18); // 0.09% of 1M
    }

    function test_maxFlashLoan() public view {
        assertEq(facilitator.maxFlashLoan(), BUCKET_CAP);
    }

    function test_maxFlashLoan_afterMint() public {
        vm.prank(spokeAddr);
        facilitator.mintGHO(alice, 1_000_000e18);

        assertEq(facilitator.maxFlashLoan(), BUCKET_CAP - 1_000_000e18);
    }

    function test_revert_flashMint_callbackFailed() public {
        BadFlashBorrower borrower = new BadFlashBorrower();

        vm.expectRevert(HomeLoanFacilitator.HomeLoanFacilitator__FlashMintCallbackFailed.selector);
        facilitator.flashMint(address(borrower), 100e18, "");
    }

    function test_revert_flashMint_zeroAmount() public {
        vm.expectRevert(HomeLoanFacilitator.HomeLoanFacilitator__ZeroAmount.selector);
        facilitator.flashMint(alice, 0, "");
    }

    // ══════════════════════════════════════════
    // Admin
    // ══════════════════════════════════════════

    function test_setAutoStakeBps() public {
        facilitator.setAutoStakeBps(5000); // 50%
        assertEq(facilitator.s_autoStakeBps(), 5000);
    }

    function test_revert_setAutoStakeBps_invalid() public {
        vm.expectRevert(HomeLoanFacilitator.HomeLoanFacilitator__InvalidBps.selector);
        facilitator.setAutoStakeBps(10_001);
    }

    function test_setFlashMintFeeBps() public {
        facilitator.setFlashMintFeeBps(50);
        assertEq(facilitator.s_flashMintFeeBps(), 50);
    }

    // ══════════════════════════════════════════
    // stkGHO yield
    // ══════════════════════════════════════════

    function test_stkGHO_yieldAccrues() public {
        vm.prank(spokeAddr);
        facilitator.mintGHO(alice, 1_000_000e18);

        // 20% staked = 200k GHO
        uint256 stakeAmount = 200_000e18;
        (uint256 staked,,) = stkGho.s_stakes(address(facilitator));
        assertEq(staked, stakeAmount);

        // Warp 1 year
        vm.warp(block.timestamp + 365 days);

        // 3% yield on 200k = 6k GHO
        uint256 yield = stkGho.pendingYield(address(facilitator));
        assertApproxEqAbs(yield, 6_000e18, 1e18); // ~6000 GHO, allowing 1 GHO rounding
    }
}

/// @dev Mock flash borrower that correctly returns principal + fee
contract MockFlashBorrower is IFlashBorrower {
    IERC20 public gho;

    constructor(address _gho) {
        gho = IERC20(_gho);
    }

    function onFlashLoan(address, address token, uint256 amount, uint256 fee, bytes calldata)
        external
        override
        returns (bytes32)
    {
        // Approve facilitator to pull back principal + fee
        IERC20(token).approve(msg.sender, amount + fee);
        return keccak256("ERC3156FlashBorrower.onFlashLoan");
    }
}

/// @dev Mock flash borrower that returns wrong callback value
contract BadFlashBorrower is IFlashBorrower {
    function onFlashLoan(address, address, uint256, uint256, bytes calldata)
        external
        pure
        override
        returns (bytes32)
    {
        return bytes32(0);
    }
}
