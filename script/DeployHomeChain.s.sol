// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console2} from "forge-std/Script.sol";
import {HelperConfig} from "./HelperConfig.s.sol";
import {SeedLiquidity, AllowlistDeployer} from "./Interactions.s.sol";

import {PropertyNFT} from "../src/nft/PropertyNFT.sol";
import {PropertyRegistry} from "../src/nft/PropertyRegistry.sol";
import {MockPropertyOracle} from "../src/oracle/MockPropertyOracle.sol";
import {FuzzyIRController} from "../src/ir/FuzzyIRController.sol";
import {HomeChainSpoke} from "../src/core/HomeChainSpoke.sol";
import {MockERC20} from "../src/mock/MockERC20.sol";
import {MockLiquidationAuction} from "../src/mock/MockLiquidationAuction.sol";
import {HomeLoanFacilitator} from "../src/gho/HomeLoanFacilitator.sol";

contract DeployHomeChain is Script {
    struct DeployedContracts {
        PropertyNFT nft;
        PropertyRegistry registry;
        MockPropertyOracle oracle;
        FuzzyIRController irController;
        HomeChainSpoke spoke;
        MockERC20 gho;
        MockERC20 usdc;
        MockLiquidationAuction auction;
        HomeLoanFacilitator facilitator;
    }

    function run() external returns (DeployedContracts memory, HelperConfig) {
        return deployHomeChain();
    }

    function deployHomeChain() public returns (DeployedContracts memory contracts, HelperConfig helperConfig) {
        helperConfig = new HelperConfig();
        HelperConfig.NetworkConfig memory config = helperConfig.getConfig();

        vm.startBroadcast(config.account);

        // 1. Deploy core infrastructure
        contracts.nft = new PropertyNFT();
        contracts.oracle = new MockPropertyOracle();
        contracts.irController = new FuzzyIRController();
        contracts.registry = new PropertyRegistry(address(contracts.nft), address(contracts.oracle));

        // 2. Deploy spoke
        contracts.spoke = new HomeChainSpoke(
            address(contracts.nft),
            address(contracts.oracle),
            address(contracts.irController)
        );

        // 3. Deploy tokens (mock if no address provided)
        if (config.usdc == address(0)) {
            contracts.usdc = new MockERC20("USD Coin", "USDC", 6);
        } else {
            contracts.usdc = MockERC20(config.usdc);
        }
        contracts.gho = new MockERC20("GHO Stablecoin", "GHO", 18);

        // 4. Deploy auction
        contracts.auction = new MockLiquidationAuction();

        // 5. Wire up permissions
        contracts.nft.setRegistry(address(contracts.registry));
        contracts.nft.setSpoke(address(contracts.spoke));
        contracts.oracle.transferOwnership(address(contracts.registry));

        contracts.spoke.addSupportedAsset(address(contracts.gho));
        contracts.spoke.addSupportedAsset(address(contracts.usdc));
        contracts.spoke.setLiquidationAuction(address(contracts.auction));

        // 6. Deploy GHO facilitator
        MockERC20 stkGHO = new MockERC20("Staked GHO", "stkGHO", 18);
        contracts.facilitator = new HomeLoanFacilitator(
            address(contracts.gho),
            address(stkGHO),
            500,  // 5% auto-stake
            50    // 0.5% flash mint fee
        );

        vm.stopBroadcast();

        // 7. Post-deploy interactions
        SeedLiquidity seedLiquidity = new SeedLiquidity();
        seedLiquidity.seedLiquidity(address(contracts.spoke), address(contracts.usdc), config.account);

        AllowlistDeployer allowlist = new AllowlistDeployer();
        allowlist.allowlistDeployer(address(contracts.registry), config.account);

        // Log addresses
        console2.log("=== DEPLOYED ADDRESSES ===");
        console2.log("NEXT_PUBLIC_PROPERTY_NFT=%s", address(contracts.nft));
        console2.log("NEXT_PUBLIC_PROPERTY_REGISTRY=%s", address(contracts.registry));
        console2.log("NEXT_PUBLIC_HOME_CHAIN_SPOKE=%s", address(contracts.spoke));
        console2.log("NEXT_PUBLIC_ORACLE=%s", address(contracts.oracle));
        console2.log("NEXT_PUBLIC_GHO=%s", address(contracts.gho));
        console2.log("NEXT_PUBLIC_USDC=%s", address(contracts.usdc));
        console2.log("NEXT_PUBLIC_FACILITATOR=%s", address(contracts.facilitator));
        console2.log("NEXT_PUBLIC_AUCTION=%s", address(contracts.auction));
    }
}
