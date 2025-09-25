// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import "forge-std/Test.sol";
import "../src/MultiOutcomeMarketRouter.sol";
import "../src/MultiOutcomeMarketManager.sol";
import "../src/mocks/MockUSDC.sol";
import "../src/Errors.sol";

/// @notice Comprehensive test suite for MultiOutcomeMarketRouter
contract MultiOutcomeMarketRouterTest is Test {
  MultiOutcomeMarketRouter public router;
  MultiOutcomeMarketManager public manager;
  MockUSDC public usdc;

  // Test constants
  bytes32 constant MARKET_ID = keccak256("test-market");
  uint8 constant OUTCOME_COUNT = 3;
  uint8 constant OUTCOME_1 = 1;
  uint8 constant OUTCOME_2 = 2;
  uint8 constant OUTCOME_3 = 3;
  uint256 constant AMOUNT = 100e6; // 100 USDC (6 decimals)
  uint256 constant TOKEN_AMOUNT = 100e18; // 100 tokens (18 decimals)

  address public oracle = makeAddr("oracle");
  address public user = makeAddr("user");
  address public attacker = makeAddr("attacker");

  function setUp() public {
    // Deploy contracts
    usdc = new MockUSDC();
    manager = new MultiOutcomeMarketManager(address(usdc));
    router = new MultiOutcomeMarketRouter(address(manager));

    // Setup market
    vm.prank(oracle);
    manager.createMarket(MARKET_ID, OUTCOME_COUNT, oracle);

    // Mint USDC to test addresses
    usdc.mint(address(this), 1_000_000e6);
    usdc.mint(user, 1_000_000e6);

    // Approve router to spend USDC
    usdc.approve(address(router), type(uint256).max);
    vm.prank(user);
    usdc.approve(address(router), type(uint256).max);
  }

  // =============================================================================
  // CONSTRUCTOR TESTS
  // =============================================================================

  function test_constructor_setsStorage() public view {
    assertEq(address(router.manager()), address(manager));
    assertEq(address(router.collateral()), address(usdc));
  }

  function test_constructor_revertsOnZeroManager() public {
    vm.expectRevert(InvalidRecipient.selector);
    new MultiOutcomeMarketRouter(address(0));
  }

  // =============================================================================
  // SPLIT COLLATERAL SINGLE TESTS
  // =============================================================================

  function test_splitCollateralSingle_success() public {
    uint256 balanceBefore = usdc.balanceOf(address(this));

    router.splitCollateralSingle(MARKET_ID, OUTCOME_1, AMOUNT);

    // Check USDC was transferred from msg.sender
    assertEq(usdc.balanceOf(address(this)), balanceBefore - AMOUNT);

    // Check tokens were received by msg.sender
    address yesToken = router.getPositionTokenAddress(MARKET_ID, OUTCOME_1, true);
    address noToken = router.getPositionTokenAddress(MARKET_ID, OUTCOME_1, false);

    assertEq(IERC20(yesToken).balanceOf(address(this)), TOKEN_AMOUNT);
    assertEq(IERC20(noToken).balanceOf(address(this)), TOKEN_AMOUNT);
  }

  function test_splitCollateralSingle_revertsOnInsufficientBalance() public {
    // Try with more than balance
    uint256 balance = usdc.balanceOf(address(this));

    vm.expectRevert();
    router.splitCollateralSingle(MARKET_ID, OUTCOME_1, balance + 1);
  }

  function test_splitCollateralSingle_revertsOnInsufficientApproval() public {
    // Reset approval
    usdc.approve(address(router), 0);

    vm.expectRevert();
    router.splitCollateralSingle(MARKET_ID, OUTCOME_1, AMOUNT);
  }

  // =============================================================================
  // MERGE COLLATERAL SINGLE TESTS
  // =============================================================================

  function test_mergeCollateralSingle_success() public {
    // First split to get tokens
    router.splitCollateralSingle(MARKET_ID, OUTCOME_1, AMOUNT);

    address yesToken = router.getPositionTokenAddress(MARKET_ID, OUTCOME_1, true);
    address noToken = router.getPositionTokenAddress(MARKET_ID, OUTCOME_1, false);

    // Approve router to spend tokens
    IERC20(yesToken).approve(address(router), type(uint256).max);
    IERC20(noToken).approve(address(router), type(uint256).max);

    uint256 balanceBefore = usdc.balanceOf(address(this));
    uint256 yesBalanceBefore = IERC20(yesToken).balanceOf(address(this));
    uint256 noBalanceBefore = IERC20(noToken).balanceOf(address(this));

    router.mergeCollateralSingle(MARKET_ID, OUTCOME_1, AMOUNT);

    // Check USDC was received
    assertEq(usdc.balanceOf(address(this)), balanceBefore + AMOUNT);

    // Check tokens were transferred
    assertEq(IERC20(yesToken).balanceOf(address(this)), yesBalanceBefore - TOKEN_AMOUNT);
    assertEq(IERC20(noToken).balanceOf(address(this)), noBalanceBefore - TOKEN_AMOUNT);
  }

  function test_mergeCollateralSingle_revertsOnInsufficientTokens() public {
    // Try to merge without having tokens
    vm.expectRevert();
    router.mergeCollateralSingle(MARKET_ID, OUTCOME_1, AMOUNT);
  }

  // =============================================================================
  // SPLIT COLLATERAL BUNDLE TESTS
  // =============================================================================

  function test_splitCollateralBundle_success() public {
    uint256 balanceBefore = usdc.balanceOf(address(this));

    router.splitCollateralBundle(MARKET_ID, AMOUNT);

    // Check USDC was transferred from msg.sender
    assertEq(usdc.balanceOf(address(this)), balanceBefore - AMOUNT);

    // Check YES tokens were received for all outcomes
    for (uint8 i = 1; i <= OUTCOME_COUNT; i++) {
      address yesToken = router.getPositionTokenAddress(MARKET_ID, i, true);
      assertEq(IERC20(yesToken).balanceOf(address(this)), TOKEN_AMOUNT);
    }
  }

  // =============================================================================
  // MERGE COLLATERAL BUNDLE TESTS
  // =============================================================================

  function test_mergeCollateralBundle_success() public {
    // First split to get YES tokens
    router.splitCollateralBundle(MARKET_ID, AMOUNT);

    // Approve router to spend all YES tokens
    for (uint8 i = 1; i <= OUTCOME_COUNT; i++) {
      address yesToken = router.getPositionTokenAddress(MARKET_ID, i, true);
      IERC20(yesToken).approve(address(router), type(uint256).max);
    }

    uint256 balanceBefore = usdc.balanceOf(address(this));

    router.mergeCollateralBundle(MARKET_ID, AMOUNT);

    // Check USDC was received
    assertEq(usdc.balanceOf(address(this)), balanceBefore + AMOUNT);

    // Check YES tokens were transferred
    for (uint8 i = 1; i <= OUTCOME_COUNT; i++) {
      address yesToken = router.getPositionTokenAddress(MARKET_ID, i, true);
      assertEq(IERC20(yesToken).balanceOf(address(this)), 0);
    }
  }

  // =============================================================================
  // REDEEM TESTS
  // =============================================================================

  function test_redeem_winningPosition() public {
    // Split to get tokens
    router.splitCollateralSingle(MARKET_ID, OUTCOME_1, AMOUNT);

    // Resolve outcome 1 as winner
    vm.prank(oracle);
    manager.resolveOutcome(MARKET_ID, OUTCOME_1, true);

    address yesToken = router.getPositionTokenAddress(MARKET_ID, OUTCOME_1, true);
    IERC20(yesToken).approve(address(router), type(uint256).max);

    uint256 balanceBefore = usdc.balanceOf(address(this));
    uint256 tokenBalanceBefore = IERC20(yesToken).balanceOf(address(this));

    router.redeem(MARKET_ID, OUTCOME_1, true, TOKEN_AMOUNT);

    // Check USDC was received
    assertEq(usdc.balanceOf(address(this)), balanceBefore + AMOUNT);

    // Check tokens were transferred
    assertEq(IERC20(yesToken).balanceOf(address(this)), tokenBalanceBefore - TOKEN_AMOUNT);
  }

  function test_redeem_losingPosition() public {
    // Split to get tokens
    router.splitCollateralSingle(MARKET_ID, OUTCOME_1, AMOUNT);

    // Resolve outcome 1 as loser
    vm.prank(oracle);
    manager.resolveOutcome(MARKET_ID, OUTCOME_1, false);

    address noToken = router.getPositionTokenAddress(MARKET_ID, OUTCOME_1, false);
    IERC20(noToken).approve(address(router), type(uint256).max);

    uint256 balanceBefore = usdc.balanceOf(address(this));

    router.redeem(MARKET_ID, OUTCOME_1, false, TOKEN_AMOUNT);

    // Check USDC was received
    assertEq(usdc.balanceOf(address(this)), balanceBefore + AMOUNT);
  }

  // =============================================================================
  // CALLBACK TESTS
  // =============================================================================

  function test_multiOutcomeMarketCall_onlyManager() public {
    bytes memory data = abi.encode(bytes32(0), bytes32(0));

    vm.expectRevert(InvalidCallbackSender.selector);
    router.multiOutcomeMarketCall(address(this), AMOUNT, data);
  }

  function test_multiOutcomeMarketCall_requiresPayer() public {
    bytes memory data = abi.encode(bytes32(0), bytes32(0));

    // Call from manager but no payer set
    vm.prank(address(manager));
    vm.expectRevert(InvalidCallbackSender.selector);
    router.multiOutcomeMarketCall(address(router), AMOUNT, data);
  }

  // =============================================================================
  // VIEW FUNCTION TESTS
  // =============================================================================

  function test_getPositionTokenAddress() public view {
    address yesToken = router.getPositionTokenAddress(MARKET_ID, OUTCOME_1, true);
    address noToken = router.getPositionTokenAddress(MARKET_ID, OUTCOME_1, false);

    assertNotEq(yesToken, address(0));
    assertNotEq(noToken, address(0));
    assertNotEq(yesToken, noToken);
  }

  function test_getMarketCollateral() public {
    assertEq(router.getMarketCollateral(MARKET_ID), 0);

    router.splitCollateralSingle(MARKET_ID, OUTCOME_1, AMOUNT);

    assertEq(router.getMarketCollateral(MARKET_ID), AMOUNT);
  }

  // =============================================================================
  // INTEGRATION TESTS
  // =============================================================================

  function test_fullCycle_singleOutcome() public {
    uint256 startBalance = usdc.balanceOf(address(this));

    // 1. Split collateral into YES/NO tokens
    router.splitCollateralSingle(MARKET_ID, OUTCOME_1, AMOUNT);

    address yesToken = router.getPositionTokenAddress(MARKET_ID, OUTCOME_1, true);
    address noToken = router.getPositionTokenAddress(MARKET_ID, OUTCOME_1, false);

    // Approve for merge
    IERC20(yesToken).approve(address(router), type(uint256).max);
    IERC20(noToken).approve(address(router), type(uint256).max);

    // 2. Merge back to collateral
    router.mergeCollateralSingle(MARKET_ID, OUTCOME_1, AMOUNT);

    // Should be back to starting balance
    assertEq(usdc.balanceOf(address(this)), startBalance);
    assertEq(IERC20(yesToken).balanceOf(address(this)), 0);
    assertEq(IERC20(noToken).balanceOf(address(this)), 0);
  }

  function test_fullCycle_bundle() public {
    uint256 startBalance = usdc.balanceOf(address(this));

    // 1. Split collateral into YES bundle
    router.splitCollateralBundle(MARKET_ID, AMOUNT);

    // Approve all YES tokens for merge
    for (uint8 i = 1; i <= OUTCOME_COUNT; i++) {
      address yesToken = router.getPositionTokenAddress(MARKET_ID, i, true);
      IERC20(yesToken).approve(address(router), type(uint256).max);
    }

    // 2. Merge bundle back to collateral
    router.mergeCollateralBundle(MARKET_ID, AMOUNT);

    // Should be back to starting balance
    assertEq(usdc.balanceOf(address(this)), startBalance);

    // All YES tokens should be gone
    for (uint8 i = 1; i <= OUTCOME_COUNT; i++) {
      address yesToken = router.getPositionTokenAddress(MARKET_ID, i, true);
      assertEq(IERC20(yesToken).balanceOf(address(this)), 0);
    }
  }

  function test_clearPayerAndRevert_redeem() public {
    // Test _clearPayerAndRevert in redeem path
    router.splitCollateralSingle(MARKET_ID, OUTCOME_1, AMOUNT);

    // Resolve as winner
    vm.prank(oracle);
    manager.resolveOutcome(MARKET_ID, OUTCOME_1, true);

    // Don't approve token, causing redeem to fail and trigger _clearPayerAndRevert
    vm.expectRevert();
    router.redeem(MARKET_ID, OUTCOME_1, true, TOKEN_AMOUNT);
  }
}
