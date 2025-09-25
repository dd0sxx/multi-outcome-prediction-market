// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import "forge-std/Test.sol";
import "../src/MultiOutcomeMarketResultTokenERC20.sol";
import {Clones} from "@openzeppelin/contracts/proxy/Clones.sol";

/// @notice Comprehensive test suite for MultiOutcomeMarketResultTokenERC20
contract MultiOutcomeMarketResultTokenERC20Test is Test {
  MultiOutcomeMarketResultTokenERC20 public implementation;
  MultiOutcomeMarketResultTokenERC20 public token;

  address public manager = makeAddr("manager");
  address public user = makeAddr("user");
  address public recipient = makeAddr("recipient");
  address public nonManager = makeAddr("nonManager");

  string constant TOKEN_NAME = "Market-12345678-O1-YES";
  string constant TOKEN_SYMBOL = "1YES";
  uint256 constant MINT_AMOUNT = 100e18;

  function setUp() public {
    // Deploy implementation
    implementation = new MultiOutcomeMarketResultTokenERC20();

    // Create clone and initialize
    token = MultiOutcomeMarketResultTokenERC20(Clones.clone(address(implementation)));
    token.initialize(TOKEN_NAME, TOKEN_SYMBOL, manager);
  }

  // =============================================================================
  // INITIALIZATION TESTS
  // =============================================================================

  function test_initialize_success() public {
    MultiOutcomeMarketResultTokenERC20 newToken =
      MultiOutcomeMarketResultTokenERC20(Clones.clone(address(implementation)));

    newToken.initialize(TOKEN_NAME, TOKEN_SYMBOL, manager);

    assertEq(newToken.name(), TOKEN_NAME);
    assertEq(newToken.symbol(), TOKEN_SYMBOL);
    assertEq(newToken.decimals(), 18);
    assertEq(newToken.manager(), manager);
  }

  function test_initialize_revertsOnDoubleInitialization() public {
    vm.expectRevert(AlreadyInitialized.selector);
    token.initialize(TOKEN_NAME, TOKEN_SYMBOL, manager);
  }

  function test_initialize_revertsOnZeroManager() public {
    MultiOutcomeMarketResultTokenERC20 newToken =
      MultiOutcomeMarketResultTokenERC20(Clones.clone(address(implementation)));

    vm.expectRevert(InvalidRecipient.selector);
    newToken.initialize(TOKEN_NAME, TOKEN_SYMBOL, address(0));
  }

  // =============================================================================
  // VIEW FUNCTION TESTS
  // =============================================================================

  function test_name() public view {
    assertEq(token.name(), TOKEN_NAME);

    // Implementation should return empty
    assertEq(implementation.name(), "");
  }

  function test_symbol() public view {
    assertEq(token.symbol(), TOKEN_SYMBOL);

    // Implementation should return empty
    assertEq(implementation.symbol(), "");
  }

  function test_decimals() public view {
    assertEq(token.decimals(), 18);
    assertEq(implementation.decimals(), 18);
  }

  function test_manager() public view {
    assertEq(token.manager(), manager);
    assertEq(implementation.manager(), address(0));
  }

  // =============================================================================
  // MINT TESTS
  // =============================================================================

  function test_mint_success() public {
    uint256 balanceBefore = token.balanceOf(recipient);
    uint256 totalSupplyBefore = token.totalSupply();

    vm.prank(manager);
    token.mint(recipient, MINT_AMOUNT);

    assertEq(token.balanceOf(recipient), balanceBefore + MINT_AMOUNT);
    assertEq(token.totalSupply(), totalSupplyBefore + MINT_AMOUNT);
  }

  function test_mint_revertsOnNonManager() public {
    vm.prank(nonManager);
    vm.expectRevert(OnlyManager.selector);
    token.mint(recipient, MINT_AMOUNT);
  }

  function test_mint_revertsOnZeroAddress() public {
    vm.prank(manager);
    vm.expectRevert(InvalidRecipient.selector);
    token.mint(address(0), MINT_AMOUNT);
  }

  function test_mint_revertsOnZeroAmount() public {
    vm.prank(manager);
    vm.expectRevert(ZeroAmount.selector);
    token.mint(recipient, 0);
  }

  // =============================================================================
  // BURN TESTS
  // =============================================================================

  function test_burn_success() public {
    vm.prank(manager);
    token.mint(user, MINT_AMOUNT);

    uint256 balanceBefore = token.balanceOf(user);
    uint256 totalSupplyBefore = token.totalSupply();

    vm.prank(manager);
    token.burn(user, MINT_AMOUNT / 2);

    assertEq(token.balanceOf(user), balanceBefore - MINT_AMOUNT / 2);
    assertEq(token.totalSupply(), totalSupplyBefore - MINT_AMOUNT / 2);
  }

  function test_burn_revertsOnNonManager() public {
    vm.prank(manager);
    token.mint(user, MINT_AMOUNT);

    vm.prank(nonManager);
    vm.expectRevert(OnlyManager.selector);
    token.burn(user, MINT_AMOUNT);
  }

  function test_burn_revertsOnZeroAddress() public {
    vm.prank(manager);
    vm.expectRevert(InvalidRecipient.selector);
    token.burn(address(0), MINT_AMOUNT);
  }

  function test_burn_revertsOnZeroAmount() public {
    vm.prank(manager);
    vm.expectRevert(ZeroAmount.selector);
    token.burn(user, 0);
  }

  function test_burn_revertsOnInsufficientBalance() public {
    // First mint smaller amount
    vm.prank(manager);
    token.mint(user, MINT_AMOUNT / 2);

    // Try to burn more than balance
    vm.prank(manager);
    vm.expectRevert(); // ERC20 will revert with arithmetic error
    token.burn(user, MINT_AMOUNT);
  }
}
