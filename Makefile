-include .env

.PHONY: all clean build test snapshot format anvil deploy

DEFAULT_ANVIL_KEY := 0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80

# Build & compile
all: clean build test
build:; forge build
clean:; forge clean
test:; forge test
test-v:; forge test -vvv
test-summary:; forge test --summary
snapshot:; forge snapshot
format:; forge fmt

# Local node
anvil:; anvil -m 'test test test test test test test test test test test junk' --steps-tracing --block-time 1

# Deploy — Anvil (local)
deploy-anvil:
	@forge script script/DeployHomeChain.s.sol:DeployHomeChain --rpc-url http://localhost:8545 --private-key $(DEFAULT_ANVIL_KEY) --broadcast

# Deploy — Sepolia
deploy-sepolia:
	@forge script script/DeployHomeChain.s.sol:DeployHomeChain --rpc-url $(SEPOLIA_RPC_URL) --account defaultKey --broadcast --verify --etherscan-api-key $(ETHERSCAN_API_KEY) -vvvv

# Interactions
seed-liquidity:
	@forge script script/Interactions.s.sol:SeedLiquidity --rpc-url $(RPC_URL) --private-key $(PRIVATE_KEY) --broadcast

allowlist:
	@forge script script/Interactions.s.sol:AllowlistDeployer --rpc-url $(RPC_URL) --private-key $(PRIVATE_KEY) --broadcast

mint-demo:
	@forge script script/Interactions.s.sol:MintDemoProperty --rpc-url $(RPC_URL) --private-key $(PRIVATE_KEY) --broadcast

# Testing suites
test-unit:; forge test --match-path "test/unit/*" -vvv
test-fuzz:; forge test --match-path "test/fuzz/*" -vvv
test-invariant:; forge test --match-path "test/invariant/*" -vvv

# Frontend
frontend-dev:
	cd frontend && npm run dev

frontend-build:
	cd frontend && npm run build

# Install dependencies
install:
	forge install OpenZeppelin/openzeppelin-contracts --no-commit
