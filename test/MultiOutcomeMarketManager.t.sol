// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import "forge-std/Test.sol";
import "../src/MultiOutcomeMarketManager.sol";
import "../src/MultiOutcomeMarketResultTokenERC20.sol";
import "../src/mocks/MockUSDC.sol";
import {Clones} from "@openzeppelin/contracts/proxy/Clones.sol";

/// @notice Comprehensive test suite for MultiOutcomeMarketManager
contract MultiOutcomeMarketManagerTest is Test {
  MultiOutcomeMarketManager public manager;
  MockUSDC public usdc;

  // Test constants
  bytes32 constant MARKET_ID = keccak256("test-market");
  bytes32 constant MARKET_ID_2 = keccak256("test-market-2");
  uint8 constant OUTCOME_COUNT = 3;
  uint8 constant OUTCOME_1 = 1;
  uint8 constant OUTCOME_2 = 2;
  uint8 constant OUTCOME_3 = 3;
  uint256 constant AMOUNT = 100e6; // 100 USDC (6 decimals)
  uint256 constant TOKEN_AMOUNT = 100e18; // 100 tokens (18 decimals)

  address public oracle = makeAddr("oracle");
  address public user = makeAddr("user");
  address public recipient = makeAddr("recipient");

  // Track callback calls for testing

  function setUp() public {
    usdc = new MockUSDC();
    manager = new MultiOutcomeMarketManager(address(usdc));

    // Mint USDC to test addresses
    usdc.mint(address(this), 1_000_000e6);
    usdc.mint(user, 1_000_000e6);

    // Approve manager to spend USDC
    usdc.approve(address(manager), type(uint256).max);
    vm.prank(user);
    usdc.approve(address(manager), type(uint256).max);
  }

  // =============================================================================
  // CONSTRUCTOR & CLONES TESTS
  // =============================================================================

  function test_constructor_setsCollateral() public view {
    assertEq(address(manager.collateral()), address(usdc));
  }

  function test_constructor_setsTokenImplementation() public view {
    address impl = manager.tokenImplementation();
    assertNotEq(impl, address(0));

    // Verify implementation is a valid contract
    assertTrue(impl.code.length > 0);
  }

  function test_clones_deploysMinimalProxy() public {
    manager.createMarket(MARKET_ID, OUTCOME_COUNT, oracle);

    // Get a position token address
    address yesToken = manager.getPositionTokenAddress(MARKET_ID, OUTCOME_1, true);

    // Verify it's a minimal proxy
    assertTrue(yesToken.code.length < 100, "Should be a minimal proxy");

    // Verify it can be cast to the token interface
    MultiOutcomeMarketResultTokenERC20 token = MultiOutcomeMarketResultTokenERC20(yesToken);
    assertEq(token.decimals(), 18);
  }

  function test_clones_eachTokenIsUnique() public {
    manager.createMarket(MARKET_ID, OUTCOME_COUNT, oracle);

    // Get multiple token addresses
    address yes1 = manager.getPositionTokenAddress(MARKET_ID, OUTCOME_1, true);
    address no1 = manager.getPositionTokenAddress(MARKET_ID, OUTCOME_1, false);
    address yes2 = manager.getPositionTokenAddress(MARKET_ID, OUTCOME_2, true);

    // All should be different addresses
    assertTrue(yes1 != no1);
    assertTrue(yes1 != yes2);
    assertTrue(no1 != yes2);

    // All should be valid clones
    assertTrue(yes1 != address(0));
    assertTrue(no1 != address(0));
    assertTrue(yes2 != address(0));

    // All should have small bytecode (minimal proxies)
    assertTrue(yes1.code.length < 100);
    assertTrue(no1.code.length < 100);
    assertTrue(yes2.code.length < 100);
  }

  function test_clones_eagerCreation() public {
    manager.createMarket(MARKET_ID, OUTCOME_COUNT, oracle);

    // All tokens should already exist
    for (uint8 i = 1; i <= OUTCOME_COUNT; i++) {
      address yesToken = manager.getPositionTokenAddress(MARKET_ID, i, true);
      address noToken = manager.getPositionTokenAddress(MARKET_ID, i, false);

      // Both should exist immediately
      assertTrue(yesToken != address(0));
      assertTrue(noToken != address(0));

      // Should already be initialized with correct metadata
      MultiOutcomeMarketResultTokenERC20 yes = MultiOutcomeMarketResultTokenERC20(yesToken);
      MultiOutcomeMarketResultTokenERC20 no = MultiOutcomeMarketResultTokenERC20(noToken);

      assertEq(yes.manager(), address(manager));
      assertEq(no.manager(), address(manager));
    }
  }

  // =============================================================================
  // CREATE MARKET TESTS
  // =============================================================================

  function test_createMarket_success() public {
    vm.expectEmit(true, false, false, true);
    emit MultiOutcomeMarketManager.MarketCreated(MARKET_ID, OUTCOME_COUNT, oracle);

    manager.createMarket(MARKET_ID, OUTCOME_COUNT, oracle);

    // Verify market was created
    (address storedOracle, uint256 collateral, uint8 outcomeCount, uint8 winningOutcome) = manager.markets(MARKET_ID);
    assertEq(storedOracle, oracle);
    assertEq(collateral, 0);
    assertEq(outcomeCount, OUTCOME_COUNT);
    assertEq(winningOutcome, 0);
  }

  function test_createMarket_revertsOnZeroOutcomes() public {
    vm.expectRevert(InvalidOutcomeCount.selector);
    manager.createMarket(MARKET_ID, 0, oracle);
  }

  function test_createMarket_revertsOnZeroOracle() public {
    vm.expectRevert(InvalidOracle.selector);
    manager.createMarket(MARKET_ID, OUTCOME_COUNT, address(0));
  }

  function test_createMarket_revertsOnDuplicateMarket() public {
    manager.createMarket(MARKET_ID, OUTCOME_COUNT, oracle);

    vm.expectRevert(MarketAlreadyExists.selector);
    manager.createMarket(MARKET_ID, OUTCOME_COUNT, oracle);
  }

  // =============================================================================
  // SPLIT COLLATERAL SINGLE TESTS (Error cases only - success tested via Router)
  // =============================================================================

  function test_splitCollateralSingle_revertsOnNonexistentMarket() public {
    vm.expectRevert(MarketDoesNotExist.selector);
    manager.splitCollateralSingle(MARKET_ID, OUTCOME_1, AMOUNT, recipient);
  }

  function test_splitCollateralSingle_revertsOnInvalidOutcome() public {
    manager.createMarket(MARKET_ID, OUTCOME_COUNT, oracle);

    // Test outcome 0 (invalid)
    vm.expectRevert(InvalidOutcomeIndex.selector);
    manager.splitCollateralSingle(MARKET_ID, 0, AMOUNT, recipient);

    // Test outcome beyond count
    vm.expectRevert(InvalidOutcomeIndex.selector);
    manager.splitCollateralSingle(MARKET_ID, OUTCOME_COUNT + 1, AMOUNT, recipient);
  }

  function test_splitCollateralSingle_revertsOnZeroAmount() public {
    manager.createMarket(MARKET_ID, OUTCOME_COUNT, oracle);

    vm.expectRevert(ZeroAmount.selector);
    manager.splitCollateralSingle(MARKET_ID, OUTCOME_1, 0, recipient);
  }

  function test_splitCollateralSingle_revertsOnZeroRecipient() public {
    manager.createMarket(MARKET_ID, OUTCOME_COUNT, oracle);

    vm.expectRevert(InvalidRecipient.selector);
    manager.splitCollateralSingle(MARKET_ID, OUTCOME_1, AMOUNT, address(0));
  }

  function test_splitCollateralSingle_revertsOnInsufficientBalance() public {
    manager.createMarket(MARKET_ID, OUTCOME_COUNT, oracle);

    // Create a contract without the callback to test insufficient balance
    BadCallbackContract badContract = new BadCallbackContract(address(usdc));
    usdc.mint(address(badContract), AMOUNT);

    vm.prank(address(badContract));
    vm.expectRevert(InsufficientBalanceReceived.selector);
    manager.splitCollateralSingle(MARKET_ID, OUTCOME_1, AMOUNT, recipient);
  }

  // =============================================================================
  // MERGE COLLATERAL SINGLE TESTS (Error cases only - success tested via Router)
  // =============================================================================

  function test_mergeCollateralSingle_revertsOnNonexistentMarket() public {
    vm.expectRevert(MarketDoesNotExist.selector);
    manager.mergeCollateralSingle(MARKET_ID, OUTCOME_1, AMOUNT, recipient);
  }

  function test_mergeCollateralSingle_revertsOnInvalidOutcome() public {
    manager.createMarket(MARKET_ID, OUTCOME_COUNT, oracle);

    vm.expectRevert(InvalidOutcomeIndex.selector);
    manager.mergeCollateralSingle(MARKET_ID, 0, AMOUNT, recipient);
  }

  function test_mergeCollateralSingle_revertsOnZeroAmount() public {
    manager.createMarket(MARKET_ID, OUTCOME_COUNT, oracle);

    vm.expectRevert(ZeroAmount.selector);
    manager.mergeCollateralSingle(MARKET_ID, OUTCOME_1, 0, recipient);
  }

  function test_mergeCollateralSingle_revertsOnZeroRecipient() public {
    manager.createMarket(MARKET_ID, OUTCOME_COUNT, oracle);

    vm.expectRevert(InvalidRecipient.selector);
    manager.mergeCollateralSingle(MARKET_ID, OUTCOME_1, AMOUNT, address(0));
  }

  // =============================================================================
  // SPLIT COLLATERAL BUNDLE TESTS (Error cases only - success tested via Router)
  // =============================================================================

  function test_splitCollateralBundle_revertsOnNonexistentMarket() public {
    vm.expectRevert(MarketDoesNotExist.selector);
    manager.splitCollateralBundle(MARKET_ID, AMOUNT, recipient);
  }

  function test_splitCollateralBundle_revertsOnZeroAmount() public {
    manager.createMarket(MARKET_ID, OUTCOME_COUNT, oracle);

    vm.expectRevert(ZeroAmount.selector);
    manager.splitCollateralBundle(MARKET_ID, 0, recipient);
  }

  function test_splitCollateralBundle_revertsOnZeroRecipient() public {
    manager.createMarket(MARKET_ID, OUTCOME_COUNT, oracle);

    vm.expectRevert(InvalidRecipient.selector);
    manager.splitCollateralBundle(MARKET_ID, AMOUNT, address(0));
  }

  // =============================================================================
  // RESOLVE OUTCOME TESTS
  // =============================================================================

  function test_resolveOutcome_markLoser() public {
    manager.createMarket(MARKET_ID, OUTCOME_COUNT, oracle);

    vm.expectEmit(true, true, false, true);
    emit MultiOutcomeMarketManager.OutcomeResolved(MARKET_ID, OUTCOME_1, false);

    vm.prank(oracle);
    manager.resolveOutcome(MARKET_ID, OUTCOME_1, false);

    // Verify outcome is marked as loser but market not finalized
    (,,, uint8 winningOutcome) = manager.markets(MARKET_ID);
    assertEq(winningOutcome, 0); // Still unresolved market
  }

  function test_resolveOutcome_markWinner() public {
    manager.createMarket(MARKET_ID, OUTCOME_COUNT, oracle);

    vm.expectEmit(true, true, false, true);
    emit MultiOutcomeMarketManager.OutcomeResolved(MARKET_ID, OUTCOME_2, true);

    vm.prank(oracle);
    manager.resolveOutcome(MARKET_ID, OUTCOME_2, true);

    // Verify outcome is marked as winner and market finalized
    (,,, uint8 winningOutcome) = manager.markets(MARKET_ID);
    assertEq(winningOutcome, OUTCOME_2);
  }

  function test_resolveOutcome_revertsOnNonexistentMarket() public {
    vm.prank(oracle);
    vm.expectRevert(MarketDoesNotExist.selector);
    manager.resolveOutcome(MARKET_ID, OUTCOME_1, false);
  }

  function test_resolveOutcome_revertsOnInvalidOutcome() public {
    manager.createMarket(MARKET_ID, OUTCOME_COUNT, oracle);

    vm.prank(oracle);
    vm.expectRevert(InvalidOutcomeIndex.selector);
    manager.resolveOutcome(MARKET_ID, 0, false);
  }

  function test_resolveOutcome_revertsOnNonOracle() public {
    manager.createMarket(MARKET_ID, OUTCOME_COUNT, oracle);

    vm.expectRevert(OnlyOracle.selector);
    manager.resolveOutcome(MARKET_ID, OUTCOME_1, false);
  }

  function test_resolveOutcome_revertsOnAlreadyResolved() public {
    manager.createMarket(MARKET_ID, OUTCOME_COUNT, oracle);

    vm.startPrank(oracle);
    manager.resolveOutcome(MARKET_ID, OUTCOME_1, false);

    vm.expectRevert(OutcomeAlreadyResolved.selector);
    manager.resolveOutcome(MARKET_ID, OUTCOME_1, false);
    vm.stopPrank();
  }

  function test_resolveOutcome_revertsOnMarketAlreadyResolved() public {
    manager.createMarket(MARKET_ID, OUTCOME_COUNT, oracle);

    vm.startPrank(oracle);
    // Mark winner first
    manager.resolveOutcome(MARKET_ID, OUTCOME_2, true);

    // Try to resolve any other outcome
    vm.expectRevert(MarketAlreadyResolved.selector);
    manager.resolveOutcome(MARKET_ID, OUTCOME_1, false);
    vm.stopPrank();
  }

  function test_resolveOutcome_revertsOnMultipleWinners() public {
    manager.createMarket(MARKET_ID, OUTCOME_COUNT, oracle);

    vm.startPrank(oracle);
    manager.resolveOutcome(MARKET_ID, OUTCOME_1, true);

    vm.expectRevert(MarketAlreadyResolved.selector);
    manager.resolveOutcome(MARKET_ID, OUTCOME_2, true);
    vm.stopPrank();
  }

  // =============================================================================
  // REDEEM TESTS (Error cases only - success tested via Router)
  // =============================================================================

  function test_redeem_revertsOnNonexistentMarket() public {
    vm.expectRevert(MarketDoesNotExist.selector);
    manager.redeem(MARKET_ID, OUTCOME_1, true, AMOUNT, recipient);
  }

  function test_redeem_revertsOnInvalidOutcome() public {
    manager.createMarket(MARKET_ID, OUTCOME_COUNT, oracle);

    vm.expectRevert(InvalidOutcomeIndex.selector);
    manager.redeem(MARKET_ID, 0, true, AMOUNT, recipient);
  }

  function test_redeem_revertsOnZeroAmount() public {
    manager.createMarket(MARKET_ID, OUTCOME_COUNT, oracle);

    vm.expectRevert(ZeroAmount.selector);
    manager.redeem(MARKET_ID, OUTCOME_1, true, 0, recipient);
  }

  function test_redeem_revertsOnZeroRecipient() public {
    manager.createMarket(MARKET_ID, OUTCOME_COUNT, oracle);

    vm.expectRevert(InvalidRecipient.selector);
    manager.redeem(MARKET_ID, OUTCOME_1, true, AMOUNT, address(0));
  }

  function test_redeem_revertsOnUnresolved() public {
    manager.createMarket(MARKET_ID, OUTCOME_COUNT, oracle);

    vm.expectRevert(Unresolved.selector);
    manager.redeem(MARKET_ID, OUTCOME_1, true, AMOUNT, recipient);
  }

  function test_redeem_revertsOnWrongResultToken() public {
    manager.createMarket(MARKET_ID, OUTCOME_COUNT, oracle);

    // Resolve as winner
    vm.prank(oracle);
    manager.resolveOutcome(MARKET_ID, OUTCOME_1, true);

    // Try to redeem NO token for winning outcome
    vm.expectRevert(WrongResultToken.selector);
    manager.redeem(MARKET_ID, OUTCOME_1, false, AMOUNT, recipient);
  }

  // =============================================================================
  // VIEW FUNCTION TESTS
  // =============================================================================

  function test_getPositionTokenAddress_validMarket() public {
    manager.createMarket(MARKET_ID, OUTCOME_COUNT, oracle);

    address yesToken = manager.getPositionTokenAddress(MARKET_ID, OUTCOME_1, true);
    address noToken = manager.getPositionTokenAddress(MARKET_ID, OUTCOME_1, false);

    assertNotEq(yesToken, address(0));
    assertNotEq(noToken, address(0));
    assertNotEq(yesToken, noToken);

    // Check token names/symbols are correct
    MultiOutcomeMarketResultTokenERC20 yesTokenContract = MultiOutcomeMarketResultTokenERC20(yesToken);
    MultiOutcomeMarketResultTokenERC20 noTokenContract = MultiOutcomeMarketResultTokenERC20(noToken);

    assertEq(yesTokenContract.decimals(), 18);
    assertEq(noTokenContract.decimals(), 18);

    string memory expectedYesSymbol = "1YES";
    string memory expectedNoSymbol = "1NO";
    assertEq(yesTokenContract.symbol(), expectedYesSymbol);
    assertEq(noTokenContract.symbol(), expectedNoSymbol);
  }

  function test_getPositionTokenAddress_invalidMarket() public view {
    address token = manager.getPositionTokenAddress(MARKET_ID, OUTCOME_1, true);
    assertEq(token, address(0));
  }

  function test_getPositionTokenAddress_invalidOutcome() public {
    manager.createMarket(MARKET_ID, OUTCOME_COUNT, oracle);

    // Test outcome 0
    address token1 = manager.getPositionTokenAddress(MARKET_ID, 0, true);
    assertEq(token1, address(0));

    // Test outcome beyond count
    address token2 = manager.getPositionTokenAddress(MARKET_ID, OUTCOME_COUNT + 1, true);
    assertEq(token2, address(0));
  }
}

// Helper contract for testing insufficient balance
contract BadCallbackContract is IMultiOutcomeMarketCallback {
  IERC20 public usdc;

  constructor(address _usdc) {
    usdc = IERC20(_usdc);
  }

  function multiOutcomeMarketCall(address, uint256, bytes calldata) external {
    // Intentionally don't transfer anything to cause insufficient balance
  }
}
