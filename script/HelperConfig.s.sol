// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script} from "forge-std/Script.sol";

abstract contract CodeConstants {
    uint256 public constant ETH_MAINNET_CHAIN_ID = 1;
    uint256 public constant ETH_SEPOLIA_CHAIN_ID = 11155111;
    uint256 public constant POLYGON_ZKEVM_CARDONA_CHAIN_ID = 2442;
    uint256 public constant LOCAL_CHAIN_ID = 31337;

    // Anvil default deployer
    address public constant DEFAULT_ANVIL_ACCOUNT = 0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266;
    uint256 public constant DEFAULT_ANVIL_KEY = 0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80;

    // Spoke liquidity seeding
    uint256 public constant INITIAL_USDC_LIQUIDITY = 10_000_000e6;
    uint256 public constant GHO_BUCKET_CAP = 10_000_000e18;
    uint256 public constant AUTO_STAKE_BPS = 500;
    uint256 public constant FLASH_MINT_FEE_BPS = 50;
}

contract HelperConfig is CodeConstants, Script {
    struct NetworkConfig {
        address account;          // deployer account
        address usdc;             // USDC token address (address(0) = deploy mock)
        address ccipRouter;       // CCIP Router (address(0) = deploy mock)
        uint64 hubChainSelector;  // CCIP chain selector for the hub chain
        uint64 spokeChainSelector; // CCIP chain selector for the spoke chain
    }

    mapping(uint256 chainId => NetworkConfig) private s_networkConfigs;

    constructor() {
        s_networkConfigs[ETH_SEPOLIA_CHAIN_ID] = getSepoliaConfig();
        s_networkConfigs[POLYGON_ZKEVM_CARDONA_CHAIN_ID] = getCardonaConfig();
    }

    function getConfig() public returns (NetworkConfig memory) {
        return getConfigByChainId(block.chainid);
    }

    function getConfigByChainId(uint256 chainId) public returns (NetworkConfig memory) {
        if (chainId == LOCAL_CHAIN_ID) {
            return getOrCreateAnvilConfig();
        } else {
            return s_networkConfigs[chainId];
        }
    }

    function getSepoliaConfig() public pure returns (NetworkConfig memory) {
        return NetworkConfig({
            account: address(0), // set via --account flag
            usdc: 0x1c7D4B196Cb0C7B01d743Fbc6116a902379C7238, // Circle USDC on Sepolia
            ccipRouter: 0x0BF3dE8c5D3e8A2B34D2BEeB17ABfCeBaf363A59, // Chainlink CCIP Router Sepolia
            hubChainSelector: 16015286601757825753, // Sepolia selector
            spokeChainSelector: 2442 // Placeholder — Cardona not yet on CCIP
        });
    }

    function getCardonaConfig() public pure returns (NetworkConfig memory) {
        return NetworkConfig({
            account: address(0),
            usdc: address(0), // deploy mock on testnet
            ccipRouter: address(0), // deploy mock on testnet
            hubChainSelector: 16015286601757825753,
            spokeChainSelector: 2442
        });
    }

    function getOrCreateAnvilConfig() public returns (NetworkConfig memory) {
        // Return config with zero addresses — Deploy script will deploy mocks
        return NetworkConfig({
            account: DEFAULT_ANVIL_ACCOUNT,
            usdc: address(0),
            ccipRouter: address(0),
            hubChainSelector: 1,
            spokeChainSelector: 2
        });
    }

    function setConfig(uint256 chainId, NetworkConfig memory config) public {
        s_networkConfigs[chainId] = config;
    }
}
