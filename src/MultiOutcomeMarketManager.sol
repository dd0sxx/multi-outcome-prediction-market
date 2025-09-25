// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "./MultiOutcomeMarketResultTokenERC20.sol";
import "./interfaces/IMultiOutcomeMarketCallback.sol";
import {Clones} from "@openzeppelin/contracts/proxy/Clones.sol";
import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import "./Errors.sol";
import "./Constants.sol";

/// @title MultiOutcomeMarketManager
/// @author dd0sxx
/// @notice Core contract managing multi-outcome prediction markets
/// @dev Factory for position tokens and core market operations
contract MultiOutcomeMarketManager is ReentrancyGuard, Constants {
  using SafeERC20 for IERC20;

  /// @notice Outcome state constants
  uint8 internal constant UNRESOLVED = 0;
  uint8 internal constant LOST = 1;
  uint8 internal constant WON = 2;

  /// @notice Market configuration and state
  struct Market {
    address oracle; // Who can resolve outcomes
    uint256 collateral; // Total collateral locked in this market
    uint8 outcomeCount; // Number of outcomes in market
    uint8 winningOutcome; // Index of winning outcome (0 = unresolved, 1-255 = winner)
    mapping(uint8 => uint8) state; // Per-outcome state (UNRESOLVED/LOST/WON)
    mapping(uint8 => mapping(bool => address)) positionTokens; // [outcome][YES/NO] => token address
  }

  /// @notice The collateral token (e.g., USDC)
  IERC20 public immutable collateral;

  /// @notice Position token implementation for cloning
  address public immutable tokenImplementation;

  /// @notice Market data by marketId
  mapping(bytes32 => Market) public markets;

  /// @notice Emitted when a new market is created
  event MarketCreated(bytes32 indexed marketId, uint8 outcomeCount, address oracle);

  /// @notice Emitted when collateral is split into single outcome position tokens
  event SplitSingle(bytes32 indexed marketId, uint8 indexed outcomeIndex, uint256 amount, address to);

  /// @notice Emitted when single outcome position tokens are merged back to collateral
  event MergeSingle(bytes32 indexed marketId, uint8 indexed outcomeIndex, uint256 amount, address to);

  /// @notice Emitted when collateral is split into a bundle of YES tokens
  event SplitBundle(bytes32 indexed marketId, uint256 amount, address to);

  /// @notice Emitted when a bundle of YES tokens is merged back to collateral
  event MergeBundle(bytes32 indexed marketId, uint256 amount, address to);

  /// @notice Emitted when an outcome is resolved
  event OutcomeResolved(bytes32 indexed marketId, uint8 indexed outcomeIndex, bool result);

  /// @notice Emitted when position tokens are redeemed for collateral
  event Redeemed(bytes32 indexed marketId, uint8 indexed outcomeIndex, bool result, uint256 amount, address to);

  /// @notice Deploys the manager with collateral token and position token implementation
  /// @param collateral_ The ERC-20 collateral token (e.g., USDC)
  constructor(address collateral_) {
    if (collateral_ == address(0)) revert InvalidRecipient();
    collateral = IERC20(collateral_);

    // Deploy and initialize the position token implementation for cloning
    MultiOutcomeMarketResultTokenERC20 implementation = new MultiOutcomeMarketResultTokenERC20();
    tokenImplementation = address(implementation);
    implementation.initialize("IMPLEMENTATION_DO_NOT_USE", "IMPL", address(this));
  }

  /// @notice Creates a new prediction market
  /// @dev Eagerly deploys all position tokens (2 per outcome)
  /// @param marketId Unique identifier for the market
  /// @param outcomeCount Number of possible outcomes (2-255)
  /// @param oracle Address that can resolve outcomes
  function createMarket(bytes32 marketId, uint8 outcomeCount, address oracle) external {
    if (markets[marketId].outcomeCount != 0) revert MarketAlreadyExists();
    if (outcomeCount == 0) revert InvalidOutcomeCount();
    if (oracle == address(0)) revert InvalidOracle();

    Market storage market = markets[marketId];
    market.oracle = oracle;
    market.outcomeCount = outcomeCount;

    // Eager deployment: Create all position tokens upfront
    // Tradeoff: Higher gas cost now vs. predictable addresses and cheaper first trades
    for (uint8 i = 0; i < outcomeCount; i++) {
      uint8 outcomeIndex = i + 1; // Convert to 1-based
      // Deploy YES token
      address yesToken = Clones.clone(tokenImplementation);
      MultiOutcomeMarketResultTokenERC20(yesToken).initialize(
        _generateTokenName(marketId, outcomeIndex, true), _generateTokenSymbol(outcomeIndex, true), address(this)
      );
      market.positionTokens[outcomeIndex][true] = yesToken;

      // Deploy NO token
      address noToken = Clones.clone(tokenImplementation);
      MultiOutcomeMarketResultTokenERC20(noToken).initialize(
        _generateTokenName(marketId, outcomeIndex, false), _generateTokenSymbol(outcomeIndex, false), address(this)
      );
      market.positionTokens[outcomeIndex][false] = noToken;
    }

    emit MarketCreated(marketId, outcomeCount, oracle);
  }

  /// @notice Splits collateral into YES and NO tokens for a single outcome
  /// @dev Requires outcome to be unresolved
  /// @param marketId The market identifier
  /// @param outcomeIndex The outcome to split for (1-based)
  /// @param amount Amount of collateral to split
  /// @param to Address to receive the minted tokens
  function splitCollateralSingle(bytes32 marketId, uint8 outcomeIndex, uint256 amount, address to)
    external
    nonReentrant
  {
    _requireMarketExists(marketId);
    _requireValidOutcome(marketId, outcomeIndex);
    if (amount == 0) revert ZeroAmount();
    if (to == address(0)) revert InvalidRecipient();

    Market storage market = markets[marketId];

    if (market.state[outcomeIndex] != UNRESOLVED) revert OutcomeAlreadyResolved();

    address yesToken = market.positionTokens[outcomeIndex][true];
    address noToken = market.positionTokens[outcomeIndex][false];

    // 1. Mint YES and NO tokens to recipient (convert USDC amount to 18-decimal token amount)
    uint256 tokenAmount = _usdcToTokenAmount(amount);
    MultiOutcomeMarketResultTokenERC20(yesToken).mint(to, tokenAmount);
    MultiOutcomeMarketResultTokenERC20(noToken).mint(to, tokenAmount);

    // 2. Record pre-balance and invoke callback
    uint256 balanceBefore = collateral.balanceOf(address(this));

    bytes memory data = abi.encode(SPLIT_SINGLE_HASH, marketId, outcomeIndex);
    IMultiOutcomeMarketCallback(msg.sender).multiOutcomeMarketCall(msg.sender, amount, data);

    // 3. Verify exact balance delta
    if (collateral.balanceOf(address(this)) != balanceBefore + amount) revert InsufficientBalanceReceived();

    // 4. Update accounting
    market.collateral += amount;

    emit SplitSingle(marketId, outcomeIndex, amount, to);
  }

  /// @notice Merges YES and NO tokens back into collateral for a single outcome
  /// @dev Requires outcome to be unresolved
  /// @param marketId The market identifier
  /// @param outcomeIndex The outcome to merge for (1-based)
  /// @param amount Amount of YES and NO tokens to merge
  /// @param to Address to receive the collateral
  function mergeCollateralSingle(bytes32 marketId, uint8 outcomeIndex, uint256 amount, address to)
    external
    nonReentrant
  {
    _requireMarketExists(marketId);
    _requireValidOutcome(marketId, outcomeIndex);
    if (amount == 0) revert ZeroAmount();
    if (to == address(0)) revert InvalidRecipient();

    Market storage market = markets[marketId];

    if (market.state[outcomeIndex] != UNRESOLVED) revert OutcomeAlreadyResolved();

    address yesToken = market.positionTokens[outcomeIndex][true];
    address noToken = market.positionTokens[outcomeIndex][false];

    // 1. Transfer collateral to recipient
    collateral.safeTransfer(to, amount);

    // 2. Record pre-balances for YES and NO tokens (in 18-decimal terms)
    uint256 tokenAmount = _usdcToTokenAmount(amount);
    uint256 yesBalanceBefore = IERC20(yesToken).balanceOf(address(this));
    uint256 noBalanceBefore = IERC20(noToken).balanceOf(address(this));

    // 3. Invoke callback
    bytes memory data = abi.encode(MERGE_SINGLE_HASH, marketId, outcomeIndex, yesToken, noToken);
    IMultiOutcomeMarketCallback(msg.sender).multiOutcomeMarketCall(msg.sender, amount, data);

    // 4. Verify exact balance deltas (in token amounts)
    if (IERC20(yesToken).balanceOf(address(this)) != yesBalanceBefore + tokenAmount) {
      revert InsufficientBalanceReceived();
    }
    if (IERC20(noToken).balanceOf(address(this)) != noBalanceBefore + tokenAmount) revert InsufficientBalanceReceived();

    // 5. Burn tokens and update accounting
    MultiOutcomeMarketResultTokenERC20(yesToken).burn(address(this), tokenAmount);
    MultiOutcomeMarketResultTokenERC20(noToken).burn(address(this), tokenAmount);
    market.collateral -= amount;

    emit MergeSingle(marketId, outcomeIndex, amount, to);
  }

  /// @notice Splits collateral into YES tokens for all outcomes (bundle)
  /// @dev Requires ALL outcomes to be unresolved
  /// @param marketId The market identifier
  /// @param amount Amount of collateral to split
  /// @param to Address to receive the minted YES tokens
  function splitCollateralBundle(bytes32 marketId, uint256 amount, address to) external nonReentrant {
    _requireMarketExists(marketId);
    if (amount == 0) revert ZeroAmount();
    if (to == address(0)) revert InvalidRecipient();

    Market storage market = markets[marketId];

    for (uint8 i = 0; i < market.outcomeCount; i++) {
      uint8 outcomeIndex = i + 1; // Convert to 1-based
      if (market.state[outcomeIndex] != UNRESOLVED) revert OutcomeAlreadyResolved();
    }

    // 1. Mint YES token for each outcome (convert USDC amount to 18-decimal token amount)
    uint256 tokenAmount = _usdcToTokenAmount(amount);
    for (uint8 i = 0; i < market.outcomeCount; i++) {
      uint8 outcomeIndex = i + 1; // Convert to 1-based
      address yesToken = market.positionTokens[outcomeIndex][true];
      MultiOutcomeMarketResultTokenERC20(yesToken).mint(to, tokenAmount);
    }

    // 2. Record pre-balance and invoke callback
    uint256 balanceBefore = collateral.balanceOf(address(this));

    bytes memory data = abi.encode(SPLIT_BUNDLE_HASH, marketId);
    IMultiOutcomeMarketCallback(msg.sender).multiOutcomeMarketCall(msg.sender, amount, data);

    // 3. Verify exact balance delta
    if (collateral.balanceOf(address(this)) != balanceBefore + amount) revert InsufficientBalanceReceived();

    // 4. Update accounting
    market.collateral += amount;

    emit SplitBundle(marketId, amount, to);
  }

  /// @notice Merges YES tokens from all outcomes back into collateral (bundle)
  /// @dev Requires ALL outcomes to be unresolved
  /// @param marketId The market identifier
  /// @param amount Amount of YES tokens to merge from each outcome
  /// @param to Address to receive the collateral
  function mergeCollateralBundle(bytes32 marketId, uint256 amount, address to) external nonReentrant {
    _requireMarketExists(marketId);
    if (amount == 0) revert ZeroAmount();
    if (to == address(0)) revert InvalidRecipient();

    Market storage market = markets[marketId];

    for (uint8 i = 0; i < market.outcomeCount; i++) {
      uint8 outcomeIndex = i + 1; // Convert to 1-based
      if (market.state[outcomeIndex] != UNRESOLVED) revert OutcomeAlreadyResolved();
    }

    // 1. Transfer collateral to recipient
    collateral.safeTransfer(to, amount);

    // 2. Record pre-balances for all YES tokens (in 18-decimal terms)
    uint256 tokenAmount = _usdcToTokenAmount(amount);
    uint256[] memory balancesBefore = new uint256[](market.outcomeCount);
    address[] memory yesTokens = new address[](market.outcomeCount);
    for (uint8 i = 0; i < market.outcomeCount; i++) {
      uint8 outcomeIndex = i + 1; // Convert to 1-based
      yesTokens[i] = market.positionTokens[outcomeIndex][true];
      balancesBefore[i] = IERC20(yesTokens[i]).balanceOf(address(this));
    }

    // 3. Invoke callback
    bytes memory data = abi.encode(MERGE_BUNDLE_HASH, marketId, yesTokens);
    IMultiOutcomeMarketCallback(msg.sender).multiOutcomeMarketCall(msg.sender, amount, data);

    // 4. Verify exact balance deltas for each YES token (in token amounts)
    for (uint8 i = 0; i < market.outcomeCount; i++) {
      if (IERC20(yesTokens[i]).balanceOf(address(this)) != balancesBefore[i] + tokenAmount) {
        revert InsufficientBalanceReceived();
      }
      MultiOutcomeMarketResultTokenERC20(yesTokens[i]).burn(address(this), tokenAmount);
    }

    // 5. Update accounting
    market.collateral -= amount;

    emit MergeBundle(marketId, amount, to);
  }

  /// @notice Resolves an outcome as either lost (false) or won (true)
  /// @dev Only the oracle can call this. Can mark multiple outcomes as false before marking one as true
  /// @param marketId The market identifier
  /// @param outcomeIndex The outcome to resolve
  /// @param result True if outcome wins, false if outcome loses
  function resolveOutcome(bytes32 marketId, uint8 outcomeIndex, bool result) external {
    _requireMarketExists(marketId);
    _requireValidOutcome(marketId, outcomeIndex);
    _requireOnlyOracle(marketId);
    Market storage market = markets[marketId];

    if (market.winningOutcome != 0) revert MarketAlreadyResolved();

    if (market.state[outcomeIndex] != UNRESOLVED) revert OutcomeAlreadyResolved();

    if (!result) {
      // Mark as loser - other outcomes may continue trading
      market.state[outcomeIndex] = LOST;
      emit OutcomeResolved(marketId, outcomeIndex, false);
    } else {
      // Mark as winner - finalize the market
      market.state[outcomeIndex] = WON;
      market.winningOutcome = outcomeIndex;

      // Explicitly mark all other outcomes as LOST
      for (uint8 i = 0; i < market.outcomeCount; i++) {
        uint8 currentOutcomeIndex = i + 1; // Convert to 1-based
        if (currentOutcomeIndex != outcomeIndex && market.state[currentOutcomeIndex] == UNRESOLVED) {
          market.state[currentOutcomeIndex] = LOST;
        }
      }

      emit OutcomeResolved(marketId, outcomeIndex, true);
    }
  }

  /// @notice Redeems resolved position tokens for collateral
  /// @dev Token must match the resolved state (YES for winner, NO for losers)
  /// @param marketId The market identifier
  /// @param outcomeIndex The outcome that was resolved
  /// @param result The result token to redeem (true for YES, false for NO)
  /// @param amount Amount of tokens to redeem
  /// @param to Address to receive the collateral
  function redeem(bytes32 marketId, uint8 outcomeIndex, bool result, uint256 amount, address to) external nonReentrant {
    _requireMarketExists(marketId);
    _requireValidOutcome(marketId, outcomeIndex);
    if (amount == 0) revert ZeroAmount();
    if (to == address(0)) revert InvalidRecipient();

    uint8 state = markets[marketId].state[outcomeIndex];

    if (state == UNRESOLVED) revert Unresolved();
    if (result && state != WON || !result && state != LOST) revert WrongResultToken();

    address token = markets[marketId].positionTokens[outcomeIndex][result];

    uint256 usdcAmount = _tokenToUsdcAmount(amount);

    // 1. Transfer collateral to recipient
    collateral.safeTransfer(to, usdcAmount);

    // 2. Record pre-balance (in token amounts)
    uint256 balanceBefore = IERC20(token).balanceOf(address(this));

    // 3. Invoke callback (pass USDC amount to callback)
    bytes memory data = abi.encode(REDEEM_HASH, marketId, outcomeIndex, result, token);
    IMultiOutcomeMarketCallback(msg.sender).multiOutcomeMarketCall(msg.sender, usdcAmount, data);

    // 4. Verify exact balance delta
    if (IERC20(token).balanceOf(address(this)) != balanceBefore + amount) revert InsufficientBalanceReceived();

    // 5. Burn tokens and update accounting
    MultiOutcomeMarketResultTokenERC20(token).burn(address(this), amount);
    markets[marketId].collateral -= usdcAmount;

    emit Redeemed(marketId, outcomeIndex, result, usdcAmount, to);
  }

  /// @notice Returns the position token address for a specific outcome and result
  /// @param marketId The market identifier
  /// @param outcomeIndex The outcome index
  /// @param result True for YES token, false for NO token
  /// @return token The position token address (address(0) if invalid)
  function getPositionTokenAddress(bytes32 marketId, uint8 outcomeIndex, bool result)
    external
    view
    returns (address token)
  {
    Market storage market = markets[marketId];
    if (market.outcomeCount == 0) return address(0);
    if (outcomeIndex == 0 || outcomeIndex > market.outcomeCount) return address(0);
    return market.positionTokens[outcomeIndex][result];
  }

  /// @notice Returns the total collateral locked in a market
  /// @param marketId The market identifier
  /// @return collateral The amount of collateral locked in the market
  function marketCollateral(bytes32 marketId) external view returns (uint256) {
    return markets[marketId].collateral;
  }

  /// @dev Validates that a market exists
  function _requireMarketExists(bytes32 marketId) internal view {
    if (markets[marketId].outcomeCount == 0) revert MarketDoesNotExist();
  }

  /// @dev Validates that an outcome index is within bounds
  function _requireValidOutcome(bytes32 marketId, uint8 outcomeIndex) internal view {
    if (outcomeIndex == 0 || outcomeIndex > markets[marketId].outcomeCount) revert InvalidOutcomeIndex();
  }

  /// @dev Validates that only the oracle can resolve outcomes
  function _requireOnlyOracle(bytes32 marketId) internal view {
    if (msg.sender != markets[marketId].oracle) revert OnlyOracle();
  }

  /// @dev Generates token name following format: Market-{hex8}-O{idx}-{YES/NO}
  function _generateTokenName(bytes32 marketId, uint8 outcomeIndex, bool result) internal pure returns (string memory) {
    return string(
      abi.encodePacked(
        "Market-",
        Strings.toHexString(uint256(marketId) >> 224, 4), // First 8 hex chars
        "-O",
        Strings.toString(outcomeIndex),
        "-",
        result ? "YES" : "NO"
      )
    );
  }

  /// @dev Generates token symbol following format: {idx}{YES/NO}
  function _generateTokenSymbol(uint8 outcomeIndex, bool result) internal pure returns (string memory) {
    return string(abi.encodePacked(Strings.toString(outcomeIndex), result ? "YES" : "NO"));
  }

  /// @dev Converts USDC amount (6 decimals) to position token amount (18 decimals)
  function _usdcToTokenAmount(uint256 usdcAmount) internal pure returns (uint256) {
    return Math.mulDiv(usdcAmount, 1e18, 1e6);
  }

  /// @dev Converts position token amount (18 decimals) to USDC amount (6 decimals)
  function _tokenToUsdcAmount(uint256 tokenAmount) internal pure returns (uint256) {
    return Math.mulDiv(tokenAmount, 1e6, 1e18);
  }
}
