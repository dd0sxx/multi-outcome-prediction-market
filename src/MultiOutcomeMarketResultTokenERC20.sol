// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import "./Errors.sol";

/// @title MultiOutcomeMarketResultTokenERC20
/// @author dd0sxx
/// @notice ERC-20 position token for multi-outcome prediction markets
/// @dev Cloneable implementation with proper metadata support using OpenZeppelin
contract MultiOutcomeMarketResultTokenERC20 is ERC20 {
  uint8 constant DECIMALS = 18;

  address public manager;

  bool private _initialized;
  string private _tokenName;
  string private _tokenSymbol;

  /// @dev Restricts access to only the manager contract
  modifier onlyManager() {
    if (msg.sender != manager) revert OnlyManager();
    _;
  }

  /// @notice Constructor for the implementation contract
  /// @dev Implementation is deployed once, then cloned
  constructor() ERC20("", "") {}

  /// @notice Initializes a cloned token instance
  /// @param name_ Token name following format: Market-0x{hex8}-O{idx}-{YES/NO}
  /// @param symbol_ Token symbol following format: {idx}{YES/NO}
  /// @param manager_ The manager contract address
  function initialize(string memory name_, string memory symbol_, address manager_) external {
    if (_initialized) revert AlreadyInitialized();
    if (manager_ == address(0)) revert InvalidRecipient();

    _tokenName = name_;
    _tokenSymbol = symbol_;
    manager = manager_;
    _initialized = true;
  }

  /// @inheritdoc ERC20
  function name() public view override returns (string memory) {
    return _tokenName;
  }

  /// @inheritdoc ERC20
  function symbol() public view override returns (string memory) {
    return _tokenSymbol;
  }

  /// @inheritdoc ERC20
  function decimals() public view override returns (uint8) {
    return DECIMALS;
  }

  /// @notice Mints tokens to the specified address
  /// @param to Address to mint tokens to
  /// @param amount Amount of tokens to mint
  function mint(address to, uint256 amount) external onlyManager {
    if (to == address(0)) revert InvalidRecipient();
    if (amount == 0) revert ZeroAmount();
    _mint(to, amount);
  }

  /// @notice Burns tokens from the specified address
  /// @param from Address to burn tokens from
  /// @param amount Amount of tokens to burn
  function burn(address from, uint256 amount) external onlyManager {
    if (from == address(0)) revert InvalidRecipient();
    if (amount == 0) revert ZeroAmount();
    _burn(from, amount);
  }
}
