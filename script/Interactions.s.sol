// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script} from "forge-std/Script.sol";
import {HomeChainSpoke} from "../src/core/HomeChainSpoke.sol";
import {PropertyRegistry} from "../src/nft/PropertyRegistry.sol";
import {MockERC20} from "../src/mock/MockERC20.sol";
import {HelperConfig, CodeConstants} from "./HelperConfig.s.sol";

/// @notice Seeds the spoke pool with initial USDC liquidity.
contract SeedLiquidity is Script, CodeConstants {
    function seedLiquidity(address spoke, address usdc, address account) public {
        vm.startBroadcast(account);

        MockERC20(usdc).mint(account, INITIAL_USDC_LIQUIDITY);
        MockERC20(usdc).approve(spoke, INITIAL_USDC_LIQUIDITY);
        HomeChainSpoke(spoke).depositLiquidity(usdc, INITIAL_USDC_LIQUIDITY);

        vm.stopBroadcast();
    }

    function run() external {
        HelperConfig helperConfig = new HelperConfig();
        HelperConfig.NetworkConfig memory config = helperConfig.getConfig();

        address spoke = vm.envAddress("SPOKE_ADDRESS");
        address usdc = vm.envAddress("USDC_ADDRESS");

        seedLiquidity(spoke, usdc, config.account);
    }
}

/// @notice Allowlists the deployer on the PropertyRegistry for demo minting.
contract AllowlistDeployer is Script {
    function allowlistDeployer(address registry, address account) public {
        vm.startBroadcast(account);
        PropertyRegistry(registry).setAllowlist(account, true);
        vm.stopBroadcast();
    }

    function run() external {
        HelperConfig helperConfig = new HelperConfig();
        HelperConfig.NetworkConfig memory config = helperConfig.getConfig();

        address registry = vm.envAddress("REGISTRY_ADDRESS");
        allowlistDeployer(registry, config.account);
    }
}

/// @notice Mints a demo property NFT for testing.
contract MintDemoProperty is Script {
    function run() external {
        HelperConfig helperConfig = new HelperConfig();
        HelperConfig.NetworkConfig memory config = helperConfig.getConfig();

        address registry = vm.envAddress("REGISTRY_ADDRESS");

        vm.startBroadcast(config.account);
        PropertyRegistry(registry).mintProperty(
            config.account,
            1,              // tokenId
            750_000e8,      // $750k
            6000,           // 60% LTV
            1               // Prime
        );
        vm.stopBroadcast();
    }
}
