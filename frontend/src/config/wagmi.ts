import { getDefaultConfig } from "@rainbow-me/rainbowkit";
import { http } from "wagmi";
import { sepolia, polygonZkEvmCardona } from "wagmi/chains";

// Local Anvil chain for development
const anvil = {
  id: 31337,
  name: "Anvil",
  nativeCurrency: { name: "Ether", symbol: "ETH", decimals: 18 },
  rpcUrls: {
    default: { http: ["http://127.0.0.1:8545"] },
  },
} as const;

export const config = getDefaultConfig({
  appName: "HomeChain",
  projectId: process.env.NEXT_PUBLIC_WC_PROJECT_ID || "demo-project-id",
  chains: [anvil, sepolia, polygonZkEvmCardona],
  transports: {
    [anvil.id]: http(),
    [sepolia.id]: http(),
    [polygonZkEvmCardona.id]: http(),
  },
});

// Contract addresses — update after deployment
export const CONTRACTS = {
  propertyNFT: (process.env.NEXT_PUBLIC_PROPERTY_NFT || "0x0000000000000000000000000000000000000000") as `0x${string}`,
  propertyRegistry: (process.env.NEXT_PUBLIC_PROPERTY_REGISTRY || "0x0000000000000000000000000000000000000000") as `0x${string}`,
  homeChainSpoke: (process.env.NEXT_PUBLIC_HOME_CHAIN_SPOKE || "0x0000000000000000000000000000000000000000") as `0x${string}`,
  oracle: (process.env.NEXT_PUBLIC_ORACLE || "0x0000000000000000000000000000000000000000") as `0x${string}`,
  gho: (process.env.NEXT_PUBLIC_GHO || "0x0000000000000000000000000000000000000000") as `0x${string}`,
  usdc: (process.env.NEXT_PUBLIC_USDC || "0x0000000000000000000000000000000000000000") as `0x${string}`,
} as const;
