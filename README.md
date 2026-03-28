# HomeChain — Borrow Against Your Home (On-Chain)

A full-stack DeFi lending protocol where users tokenize real estate as NFTs and borrow GHO or USDC against them — built on the Aave V4 Hub & Spoke architecture with cross-chain liquidity via Chainlink CCIP.

**125 tests | 15 contracts | Fuzzy logic interest rates | Cross-chain CCIP | On-chain SVG NFTs | Next.js frontend**

---

## Architecture

```
┌──────────────────────────────────────────────────────────────┐
│                        USER                                  │
│  Connect Wallet → Mint Property NFT → Deposit → Borrow      │
└──────────────────────┬───────────────────────────────────────┘
                       │
┌──────────────────────▼───────────────────────────────────────┐
│              POLYGON zkEVM (Spoke Chain)                      │
│                                                              │
│  ┌─────────────┐  ┌──────────────┐  ┌────────────────────┐  │
│  │ PropertyNFT │  │ PropertyReg. │  │ MockPropertyOracle │  │
│  │ ERC-721 +   │  │ KYC Gate +   │  │ Chainlink-style    │  │
│  │ On-chain SVG│  │ Allowlist    │  │ Staleness + Deviat.│  │
│  └──────┬──────┘  └──────┬───────┘  └─────────┬──────────┘  │
│         │                │                     │             │
│  ┌──────▼────────────────▼─────────────────────▼──────────┐  │
│  │                 HomeChainSpoke                          │  │
│  │  depositCollateral → borrow → repay → liquidate        │  │
│  │  Health Factor tracking · Interest accrual              │  │
│  └───────────┬──────────────────────┬─────────────────────┘  │
│              │                      │                        │
│  ┌───────────▼──────────┐ ┌────────▼───────────────────┐    │
│  │  HomeLoanFacilitator │ │      USDCRouter            │    │
│  │  GHO mint/burn       │ │  Local pool → CCIP fallback│    │
│  │  Flash mint (ERC3156)│ │  Pending borrow queue      │    │
│  │  Auto-stake stkGHO   │ └────────┬───────────────────┘    │
│  └──────────────────────┘          │                        │
└────────────────────────────────────┼────────────────────────┘
                                     │ CCIP Message
┌────────────────────────────────────▼────────────────────────┐
│              ETHEREUM MAINNET (Hub Chain)                     │
│                                                              │
│  ┌─────────────────┐    ┌──────────────────────────┐        │
│  │ CCIPLiquidity   │◄──►│     MockAaveHub          │        │
│  │ Relay           │    │  (Aave V4 Hub stand-in)  │        │
│  │ Send/Receive    │    │  USDC reserves + routing  │        │
│  └─────────────────┘    └──────────────────────────┘        │
└─────────────────────────────────────────────────────────────┘
```

---

## Key Features

### On-Chain SVG Property NFTs
Each property is minted as an ERC-721 with fully on-chain SVG art showing appraised value, LTV ratio, and risk tier. Viewable on OpenSea — no IPFS dependency.

### Dual Borrow Paths
- **GHO** — Protocol-minted stablecoin via Facilitator pattern (bucket cap, flash mint, auto-staking into stkGHO)
- **USDC** — Real liquidity from pool, with cross-chain CCIP fallback when local pool is insufficient

### Fuzzy Logic Interest Rates
The `FuzzyIRController` uses membership functions across four utilization zones (LOW/MEDIUM/HIGH/CRITICAL) combined with three risk tiers (Prime/Standard/Distressed) to produce smooth, non-linear interest rates — not just a kinked linear curve.

### Cross-Chain Liquidity (CCIP)
Full round-trip implementation: Spoke requests USDC → CCIP message to Hub → Hub sends USDC back via CCIP → Spoke releases to borrower. Demonstrates the Aave V4 Cross-Chain Liquidity Layer pattern.

### Oracle Security
Chainlink `AggregatorV3Interface`-compatible oracle with:
- **Staleness check** — refuses borrows if price data is >24h old
- **Deviation circuit breaker** — flags positions when price drops >20% in a single update

### Live Health Factor Demo
The frontend includes a "Simulate Price Drop" button that calls the oracle admin function to crash the property value — watch the health factor gauge degrade from green to red in real time.

---

## Test Suite — 125 Tests, 0 Failures

```
╭─────────────────────────┬────────┬────────┬─────────╮
│ Test Suite              │ Passed │ Failed │ Skipped │
╞═════════════════════════╪════════╪════════╪═════════╡
│ PropertyNFTTest         │ 18     │ 0      │ 0       │
│ MockPropertyOracleTest  │ 15     │ 0      │ 0       │
│ HomeChainSpokeTest      │ 29     │ 0      │ 0       │
│ FuzzyIRControllerTest   │ 13     │ 0      │ 0       │
│ HomeLoanFacilitatorTest │ 18     │ 0      │ 0       │
│ USDCRouterTest          │ 7      │ 0      │ 0       │
│ CCIPLiquidityRelayTest  │ 8      │ 0      │ 0       │
│ HealthFactorFuzz        │ 3      │ 0      │ 0       │
│ IRControllerFuzz        │ 6      │ 0      │ 0       │
│ NFTLockFuzz             │ 4      │ 0      │ 0       │
│ SpokeInvariant          │ 4      │ 0      │ 0       │
╰─────────────────────────┴────────┴────────┴─────────╯
```

### Invariant Tests (51,200 calls, 0 reverts)
| Invariant | What It Proves |
|-----------|---------------|
| `invariant_debtNeverExceedsLTV` | No borrower's debt exceeds 110% of collateral x LTV |
| `invariant_lockedNFTsStayLocked` | Locked NFTs are always held by the spoke contract |
| `invariant_poolAccountingBalances` | Spoke USDC balance always matches tracked pool balance |
| `invariant_totalBorrowedConsistency` | Aggregate debt tracking stays consistent across operations |

### Fuzz Tests (1,000 runs each)
- **Health Factor monotonicity** — more debt always produces a lower HF
- **IR Controller bounds** — rate is always within `[1%, 50%]` for any input
- **IR Controller monotonicity** — rate never decreases as utilization increases
- **Risk tier ordering** — Distressed >= Standard >= Prime, always
- **Rate continuity** — no wild jumps between adjacent utilization points
- **NFT lock enforcement** — locked NFTs block `transferFrom` and `safeTransferFrom` for any caller/recipient combination

---

## Project Structure

```
homechain/
├── src/
│   ├── nft/
│   │   ├── PropertyNFT.sol            # ERC-721 with on-chain SVG + property data
│   │   └── PropertyRegistry.sol       # KYC gate + mint orchestrator
│   ├── core/
│   │   └── HomeChainSpoke.sol         # Core lending: deposit, borrow, repay, liquidate
│   ├── oracle/
│   │   └── MockPropertyOracle.sol     # Chainlink-compatible with staleness + deviation
│   ├── ir/
│   │   └── FuzzyIRController.sol      # Fuzzy logic interest rate model
│   ├── gho/
│   │   └── HomeLoanFacilitator.sol    # GHO Facilitator + flash mint + stkGHO staking
│   ├── usdc/
│   │   └── USDCRouter.sol             # Local pool + CCIP cross-chain fallback
│   ├── bridge/
│   │   ├── CCIPLiquidityRelay.sol     # CCIP send/receive for cross-chain liquidity
│   │   └── ICCIPRouter.sol            # Minimal CCIP types and interfaces
│   └── mock/                          # MockAaveHub, MockCCIPRouter, MockGHO, MockStkGHO,
│                                      # MockERC20, MockLiquidationAuction
├── test/
│   ├── unit/                          # 108 unit tests across 7 test contracts
│   ├── fuzz/                          # 13 fuzz tests (1,000 runs each)
│   └── invariant/                     # 4 invariant tests (51,200 stateful calls)
├── script/
│   ├── HelperConfig.s.sol             # Multi-chain config (Anvil / Sepolia / Cardona)
│   ├── DeployHomeChain.s.sol          # Deploy orchestrator using HelperConfig
│   └── Interactions.s.sol             # Post-deploy: SeedLiquidity, Allowlist, MintDemo
├── frontend/                          # Next.js 14 + Wagmi + RainbowKit
│   └── src/app/
│       ├── onboard/                   # Mint PropertyNFT with oracle valuation
│       ├── dashboard/                 # NFT card + health factor gauge + debt overview
│       ├── borrow/                    # GHO/USDC toggle + slider + live HF preview
│       └── manage/                    # Repay + simulate price drop
├── Makefile
├── .github/workflows/test.yml         # CI: fmt check → build → unit → fuzz → invariant
└── .env.example
```

---

## Quick Start

### Prerequisites
- [Foundry](https://book.getfoundry.sh/getting-started/installation)
- [Node.js](https://nodejs.org/) >= 18

### Run Tests
```bash
git clone <repo-url> && cd homechain
forge install
forge test
```

### Local Demo (Full Stack)
```bash
# Terminal 1 — Start local chain
make anvil

# Terminal 2 — Deploy contracts
make deploy-anvil

# Terminal 3 — Start frontend
cd frontend && npm install && npm run dev
```

Open http://localhost:3000, connect MetaMask to `localhost:8545` (chain ID 31337), import Anvil default account:
```
Private Key: 0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80
```

### Makefile Commands
| Command | Description |
|---------|-------------|
| `make build` | Compile contracts |
| `make test` | Run all 125 tests |
| `make test-unit` | Unit tests only |
| `make test-fuzz` | Fuzz tests (1,000 runs) |
| `make test-invariant` | Invariant tests (51,200 calls) |
| `make deploy-anvil` | Deploy to local Anvil |
| `make deploy-sepolia` | Deploy to Sepolia testnet |
| `make frontend-dev` | Start Next.js dev server |

---

## Technical Deep Dives

### Fuzzy Logic Interest Rate Model

Unlike traditional DeFi kinked-linear curves, the `FuzzyIRController` uses overlapping fuzzy membership functions:

```
Utilization:  0%────20%────30%────60%────70%────85%────90%────100%
                LOW          MEDIUM         HIGH        CRITICAL
              ████████
                   ░░░░██████████░░░░
                                  ░░░░██████████░░░░
                                                ░░░░██████
```

Each zone overlaps with its neighbors. The final rate is a weighted average (defuzzification) across all active zones, producing a smooth curve. Risk tier shifts base rates:

| Zone | Prime | Standard | Distressed |
|------|-------|----------|------------|
| LOW | 2% | 3% | 5% |
| MEDIUM | 5% | 8% | 12% |
| HIGH | 12% | 18% | 25% |
| CRITICAL | 25% | 35% | 50% |

### Cross-Chain Liquidity Flow

```
1. User calls borrow(50k USDC) on Spoke
2. USDCRouter checks local pool → insufficient
3. USDCRouter encodes LiquidityRequest → sends via CCIPLiquidityRelay
4. CCIP delivers message to Hub chain
5. MockAaveHub receives request → sends USDC back via CCIP
6. Spoke relay receives USDC → fulfills pending borrow
7. User receives 50k USDC
```

### Health Factor

```
HF = (collateralValue x LTV) / totalDebt

HF > 1.0  →  Safe
HF = 1.0  →  At max LTV, any price drop triggers liquidation
HF < 1.0  →  Liquidatable — anyone can call liquidate()
```

Proven monotonic via fuzz testing: more debt always produces a strictly lower HF.

---

## Naming Conventions

| Type | Convention | Example |
|------|-----------|---------|
| Storage variables | `s_` prefix | `s_poolBalance` |
| Immutables | `i_` prefix | `i_propertyNft` |
| Constants | UPPER_SNAKE | `HEALTH_FACTOR_PRECISION` |
| Custom errors | `Contract__Error` | `HomeChainSpoke__BorrowExceedsLTV` |
| Events | PascalCase | `CollateralDeposited` |

---

## Tech Stack

| Layer | Technology |
|-------|-----------|
| Smart Contracts | Solidity 0.8.24, Foundry |
| Token Standards | ERC-721 (PropertyNFT), ERC-20 (GHO, USDC) |
| Oracle | Chainlink AggregatorV3Interface (mock) |
| Cross-Chain | Chainlink CCIP (mock router, production-compatible interface) |
| Interest Rates | Custom fuzzy logic controller |
| Frontend | Next.js 14, TypeScript, Tailwind CSS |
| Web3 | Wagmi v2, Viem, RainbowKit |
| Testing | Foundry (unit + fuzz + invariant) |
| CI/CD | GitHub Actions |

---

## What This Demonstrates

- **Aave V4 Spoke Architecture** — modular lending market that plugs into a central Hub
- **Cross-Chain Liquidity Layer** — full CCIP round-trip between L2 spoke and L1 hub
- **GHO Facilitator Pattern** — minting Aave's native stablecoin with bucket caps and flash loans
- **Fuzzy Logic Rate Model** — non-linear interest rates beyond standard DeFi curves
- **Oracle Security** — staleness checks, deviation circuit breakers, manipulation resistance
- **On-Chain SVG NFTs** — fully rendered metadata with no external dependencies
- **Professional Testing** — invariant testing with handler-based state exploration, property-based fuzz testing
- **Production-Grade Structure** — HelperConfig pattern, modular deploy scripts, CI/CD pipeline

---

## License

MIT
