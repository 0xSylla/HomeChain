export const PROPERTY_REGISTRY_ABI = [
  {
    type: "function",
    name: "mintProperty",
    inputs: [
      { name: "to", type: "address" },
      { name: "tokenId", type: "uint256" },
      { name: "appraisedValue", type: "uint256" },
      { name: "ltv", type: "uint256" },
      { name: "riskTier", type: "uint8" },
    ],
    outputs: [],
    stateMutability: "nonpayable",
  },
  {
    type: "function",
    name: "setAllowlist",
    inputs: [
      { name: "user", type: "address" },
      { name: "allowed", type: "bool" },
    ],
    outputs: [],
    stateMutability: "nonpayable",
  },
  {
    type: "function",
    name: "allowlisted",
    inputs: [{ name: "user", type: "address" }],
    outputs: [{ name: "", type: "bool" }],
    stateMutability: "view",
  },
] as const;
