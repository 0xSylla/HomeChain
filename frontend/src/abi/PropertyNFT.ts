export const PROPERTY_NFT_ABI = [
  {
    type: "function",
    name: "properties",
    inputs: [{ name: "tokenId", type: "uint256" }],
    outputs: [
      { name: "appraisedValue", type: "uint256" },
      { name: "ltv", type: "uint256" },
      { name: "riskTier", type: "uint8" },
      { name: "lastUpdated", type: "uint40" },
      { name: "isLocked", type: "bool" },
    ],
    stateMutability: "view",
  },
  {
    type: "function",
    name: "ownerOf",
    inputs: [{ name: "tokenId", type: "uint256" }],
    outputs: [{ name: "", type: "address" }],
    stateMutability: "view",
  },
  {
    type: "function",
    name: "tokenURI",
    inputs: [{ name: "tokenId", type: "uint256" }],
    outputs: [{ name: "", type: "string" }],
    stateMutability: "view",
  },
  {
    type: "function",
    name: "approve",
    inputs: [
      { name: "to", type: "address" },
      { name: "tokenId", type: "uint256" },
    ],
    outputs: [],
    stateMutability: "nonpayable",
  },
] as const;
