# Multi-Outcome Positions Token

A Solidity implementation of a multi-outcome prediction market system with position tokens.

## Overview

This system allows users to trade on prediction markets with multiple possible outcomes, where exactly one outcome will win. Users can split collateral (USDC) into YES/NO position tokens for individual outcomes or bundles of YES tokens across all outcomes.

## Architecture

### Core Contracts

- **`MultiOutcomeMarketManager`**: Singleton factory managing all markets and position token operations
- **`MultiOutcomeMarketRouter`**: EOA-friendly helper contract implementing Uniswap V2-style callbacks
- **`MultiOutcomeMarketResultTokenERC20`**: Cloneable ERC-20 position tokens (18 decimals)
- **`MockUSDC`**: Test collateral token (6 decimals, like real USDC)

## Operations

### Split Operations
- **Single Split**: Split USDC → YES + NO tokens for one outcome
- **Bundle Split**: Split USDC → YES tokens for all outcomes

### Merge Operations  
- **Single Merge**: Merge YES + NO tokens → USDC for one outcome
- **Bundle Merge**: Merge YES tokens from all outcomes → USDC

### Resolution & Redemption
- **Resolution**: Oracle marks outcomes as false (losers) or true (winner)
- **Redemption**: Exchange resolved tokens for USDC (1:1 ratio)

## Token Naming Convention

- **Name**: `Market-0x{first8hex}-O{outcomeIndex}-{YES/NO}`
- **Symbol**: `{outcomeIndex}{YES/NO}`
- **Example**: Name=`Market-0x61dddf1c-O1-YES`, Symbol=`1YES`

## Design Decisions

### Eager Token Deployment
All position tokens are deployed when the market is created, not lazily. This costs ~800k gas upfront for a 3-outcome market, but makes trading cheaper and addresses predictable. The alternative would save gas initially but add costs later to the first traders of that position token.

### EIP-1167 Minimal Proxies  
Position tokens use OpenZeppelin's Clones library instead of deploying full contracts. This saves ~2M gas per token deployment. Each clone is just 45 bytes of bytecode that delegates to a shared implementation. They also allow us to precalculate the addresses which makes integration and testing much easier.

## Edge Case Handling

### Bundle Operation Gating
Bundle splits/merges require ALL outcomes to be unresolved. If even one outcome is resolved, the bundle operation reverts. This prevents weird states where you're splitting into a mix of resolved and unresolved tokens. Alternatively I could see a design where the bundle functions continue to work, by omitting any outcome pairs that have been resolved; this seems equally valid to me, but adds complexity and surface area for attacks.

### Double Resolution Prevention
Once an outcome is marked as won/lost, it cannot be re-resolved. The oracle can mark multiple outcomes as false, but once one is marked true, the market is finalized and no further resolutions are allowed.

## Build & Test

### Prerequisites

```bash
# Install Foundry
curl -L https://foundry.paradigm.xyz | bash
foundryup

# Install dependencies
forge install
```

### Run Build & Test

```bash
# Compile contracts
forge build

# Run tests
forge test

# Run specific test file
forge test --match-path test/MultiOutcomeMarketTest.t.sol

# Gas report
forge test --gas-report
```



## Deployment

### Using the Deployment Script

The project includes a deployment script that handles all contract deployment and configuration:

```bash
# Test deployment (uses built-in test private key)
forge script script/Deploy.s.sol

# Deploy to testnet/mainnet
PRIVATE_KEY=your_private_key forge script script/Deploy.s.sol --rpc-url $RPC_URL --broadcast

# Deploy with verification (example for Sepolia)
PRIVATE_KEY=your_private_key forge script script/Deploy.s.sol \
  --rpc-url https://rpc.sepolia.org \
  --broadcast \
  --verify \
  --etherscan-api-key $ETHERSCAN_API_KEY
```

### Configuration

Edit `script/Deploy.s.sol` to configure deployment:

```solidity
// Set to false for mainnet/testnet with existing USDC
bool public constant DEPLOY_MOCK_USDC = true;

// Update for your target network's USDC address  
address public constant REAL_USDC = 0xa0b86a33E6441d0a71e09a1c5b0F79A9b3a60B18;
```

### What Gets Deployed

1. **Collateral Token**: MockUSDC (testing) or uses existing USDC address
2. **MultiOutcomeMarketManager**: Core functionality contract
3. **MultiOutcomeMarketRouter**: EOA helper contract
4. **Position Token Implementation**: EIP-1167 clone template
5. **Test Market**: Demonstration market with 3 outcomes

## License

MIT