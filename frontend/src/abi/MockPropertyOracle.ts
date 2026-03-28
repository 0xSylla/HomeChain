export const MOCK_PROPERTY_ORACLE_ABI = [
  {
    type: "function",
    name: "setPrice",
    inputs: [
      { name: "tokenId", type: "uint256" },
      { name: "price", type: "int256" },
    ],
    outputs: [],
    stateMutability: "nonpayable",
  },
  {
    type: "function",
    name: "getPriceUnsafe",
    inputs: [{ name: "tokenId", type: "uint256" }],
    outputs: [
      { name: "price", type: "int256" },
      { name: "updatedAt", type: "uint256" },
    ],
    stateMutability: "view",
  },
] as const;
