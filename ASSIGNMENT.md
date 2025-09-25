### Overview

You will implement a Solidity “Positions Token” system for a multi-outcome prediction market. Each market has one winning outcome; all other outcomes lose. For each (market, outcome, result) triple you must deploy an ERC-20 token via a factory and support these operations:

- **Split** a collateral token (e.g. USDC) into equal YES/NO position tokens for a single outcome.
- **Merge** YES + NO back into collateral.
- **Split** into a yes-bundle: one YES token for _each_ outcome in the market.
- **Merge** a full yes-bundle back into USDC.
- **Resolve** a market: the oracle marks an outcome as `result` (true for YES, false for NO), with NOs resolved early to be marked before the eventual YES.
- **Redeem** resolved tokens for USDC.

All inbound transfers must use a Uniswap V2–style callback pattern, where the contract invokes a callback on the sender to receive tokens and then verifies the balance change before proceeding.

### Contracts

1. **Collateral Token**
   A pre-deployed ERC-20 (e.g. USDC) that you’ll use for collateral.

2. **MultiOutcomeMarketManager (singleton)**
   A single contract that performs all factory and market functions:

   - Deploys new ERC-20 result tokens (`MultiOutcomeMarketResultTokenERC20`) as needed.
   - Keeps track of each market’s configuration (`marketId`, `outcomeCount`, `oracle`, outcome states).
   - Implements a view function:

     ```solidity
     function getPositionTokenAddress(
       bytes32 marketId,
       uint8 outcomeIndex,
       bool result
     ) external view returns (address token);
     ```

   - Creates markets:

     ```solidity
     function createMarket(
       bytes32 marketId,
       uint8 outcomeCount,
       address oracle
     ) external;
     ```

     Once created, outcomes cannot be added.

3. **MultiOutcomeMarketRouter**
	Allows an EOA (or any contract without the callbacks implemented) to interact with the position tokens.  Should implement analogs of both split functions, both merge functions, and redeem.  Collateral and position tokens will always be transferred to/from the msg.sender.

### ERC-20 Position Tokens

- Name/symbol derived from `marketId`, `outcomeIndex`, and boolean `result` (YES/NO).
- Fully ERC-20 compliant.
- Minted/burned only by the Positions Manager.

### Functionality

#### 1. Splitting Collateral for a Single Outcome

```solidity
function splitCollateralSingle(
  bytes32 marketId,
  uint8 outcomeIndex,
  uint256 amount,               // collateral to split
  address to                    // recipient of YES/NO tokens
) external;
```

1. Mint `amount` YES and `amount` NO tokens for `outcomeIndex` and directly transfer them to `to`.
2. Invoke `msg.sender`’s callback to transfer `amount` collateral into the contract.

#### 2. Merging YES + NO for a Single Outcome

```solidity
function mergeCollateralSingle(
  bytes32 marketId,
  uint8 outcomeIndex,
  uint256 amount,               // amount of YES and NO to merge
  address to                    // recipient of collateral
) external;
```

1. Transfer collateral to the `to` address.
2. Invoke `msg.sender`’s callback to transfer `amount` YES and `amount` NO tokens for `outcomeIndex` into the contract.
4. Burn the position tokens.

#### 3. Splitting Collateral into a Full YES-Bundle

```solidity
function splitCollateralBundle(
  bytes32 marketId,
  uint256 amount,               // collateral to split
  address to                    // recipient of `amount` YES per outcome
) external;
```

1. Mint `amount` YES tokens for each outcome to the `to` address.
2. Invoke `msg.sender`’s callback to transfer collateral into the contract.

#### 4. Merging a Full YES-Bundle into Collateral

```solidity
function mergeCollateralBundle(
  bytes32 marketId,
  uint256 amount,               // amount of each YES to merge
  address to                    // recipient of collateral
) external;
```

1. Transfer collateral to the `to` address.
1. Invoke `msg.sender`’s callback to transfer each outcome’s YES tokens into the contract.
3. Burn the YES tokens.

#### 5. Resolving a Market

```solidity
function resolveOutcome(
  bytes32 marketId,
  uint8 outcomeIndex,
  bool result
) external onlyOracle;
```

- If `result == true`:

  1. Mark `outcomeIndex` as winning; mark all other outcomes as lost.

- If `result == false`:

  1. Mark `outcomeIndex` as lost; allow future resolutions until one outcome is marked `true`.

Exactly one outcome must be resolved as winning.

#### 6. Redeeming Resolved Position Tokens

```solidity
function redeem(
  bytes32 marketId,
  uint8 outcomeIndex,
  bool result,
  uint256 amount,
  address to
) external;
```

1. Transfer collateral to `to`.
2. Invoke `msg.sender`’s callback to transfer of the resolved position token into the contract.
4. Burn the position tokens.

### What to Submit

- **Contracts**: Solidity source for `MultiOutcomeMarketManager`, `MultiOutcomeMarketResultTokenERC20`, and `MultiOutcomeMarketRouter`.
- **README**: Instructions for deployment, testing, and rationale for design decisions or edge case handling.
- **Unit Tests**: Implement tests using Forge (Foundry) that achieve full code coverage for all functionality:

  - Splitting & merging single-outcome and bundle flows.
  - Resolution and redemption logic, including pre-resolving NO outcomes.
  - Verification of `getTokenAddress` correctness.
  - Callback and balance-verification mechanics.