// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console2} from "forge-std/Script.sol";
import {PropertyNFT} from "../src/nft/PropertyNFT.sol";
import {PropertyRegistry} from "../src/nft/PropertyRegistry.sol";
import {MockPropertyOracle} from "../src/oracle/MockPropertyOracle.sol";
import {FuzzyIRController} from "../src/ir/FuzzyIRController.sol";
import {HomeChainSpoke} from "../src/core/HomeChainSpoke.sol";
import {MockERC20} from "../src/mock/MockERC20.sol";
import {MockLiquidationAuction} from "../src/mock/MockLiquidationAuction.sol";
import {HomeLoanFacilitator} from "../src/gho/HomeLoanFacilitator.sol";

contract Deploy is Script {
    function run() external {
        uint256 deployerKey =
            vm.envOr("PRIVATE_KEY", uint256(0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80));
        address deployer = vm.addr(deployerKey);

        vm.startBroadcast(deployerKey);

        // 1. Deploy core infrastructure
        PropertyNFT nft = new PropertyNFT();
        MockPropertyOracle oracle = new MockPropertyOracle();
        FuzzyIRController irController = new FuzzyIRController();
        PropertyRegistry registry = new PropertyRegistry(address(nft), address(oracle));

        // 2. Deploy spoke
        HomeChainSpoke spoke = new HomeChainSpoke(address(nft), address(oracle), address(irController));

        // 3. Deploy mock tokens
        MockERC20 gho = new MockERC20("GHO Stablecoin", "GHO", 18);
        MockERC20 usdc = new MockERC20("USD Coin", "USDC", 6);

        // 4. Deploy auction
        MockLiquidationAuction auction = new MockLiquidationAuction();

        // 5. Wire up permissions
        nft.setRegistry(address(registry));
        nft.setSpoke(address(spoke));
        oracle.transferOwnership(address(registry));

        spoke.addSupportedAsset(address(gho));
        spoke.addSupportedAsset(address(usdc));
        spoke.setLiquidationAuction(address(auction));

        // 6. Deploy GHO facilitator
        MockERC20 stkGHO = new MockERC20("Staked GHO", "stkGHO", 18);
        HomeLoanFacilitator facilitator = new HomeLoanFacilitator(
            address(gho),
            address(stkGHO),
            500, // 5% auto-stake
            50 // 0.5% flash mint fee
        );

        // 7. Seed liquidity — mint USDC to spoke pool
        usdc.mint(deployer, 10_000_000e6);
        usdc.approve(address(spoke), 10_000_000e6);
        spoke.depositLiquidity(address(usdc), 10_000_000e6);

        // 8. Allowlist the deployer for demo
        registry.setAllowlist(deployer, true);

        vm.stopBroadcast();

        // Log addresses for frontend .env
        console2.log("=== DEPLOYED ADDRESSES ===");
        console2.log("NEXT_PUBLIC_PROPERTY_NFT=%s", address(nft));
        console2.log("NEXT_PUBLIC_PROPERTY_REGISTRY=%s", address(registry));
        console2.log("NEXT_PUBLIC_HOME_CHAIN_SPOKE=%s", address(spoke));
        console2.log("NEXT_PUBLIC_ORACLE=%s", address(oracle));
        console2.log("NEXT_PUBLIC_GHO=%s", address(gho));
        console2.log("NEXT_PUBLIC_USDC=%s", address(usdc));
        console2.log("NEXT_PUBLIC_FACILITATOR=%s", address(facilitator));
        console2.log("NEXT_PUBLIC_AUCTION=%s", address(auction));
    }
}
