// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import "./MultiOutcomeMarketManager.sol";
import "./interfaces/IMultiOutcomeMarketCallback.sol";
import "./Errors.sol";
import "./Constants.sol";

/// @title MultiOutcomeMarketRouter
/// @author dd0sxx
/// @notice Router for EOAs to interact with multi-outcome markets without implementing callback
contract MultiOutcomeMarketRouter is IMultiOutcomeMarketCallback, ReentrancyGuard, Constants {
  using SafeERC20 for IERC20;

  /// @notice The manager contract
  MultiOutcomeMarketManager public immutable manager;

  /// @notice The collateral token
  IERC20 public immutable collateral;

  /// @notice Current user for callback operations (transient state)
  address private _payer;

  /// @dev Restricts callback access to only the manager
  modifier onlyManager() {
    if (msg.sender != address(manager)) revert InvalidCallbackSender();
    _;
  }

  /// @dev Sets and clears _payer around a router operation
  modifier payerContext() {
    _payer = msg.sender;
    _;
    _payer = address(0);
  }

  /// @notice Deploys router for the given manager
  /// @param manager_ The MultiOutcomeMarketManager address
  constructor(address manager_) {
    if (manager_ == address(0)) revert InvalidRecipient();
    manager = MultiOutcomeMarketManager(manager_);
    collateral = manager.collateral();
  }

  /// @notice Splits collateral into YES and NO tokens for a single outcome
  /// @param marketId The market identifier
  /// @param outcomeIndex The outcome to split for
  /// @param amount Amount of collateral to split
  function splitCollateralSingle(bytes32 marketId, uint8 outcomeIndex, uint256 amount)
    external
    nonReentrant
    payerContext
  {
    try manager.splitCollateralSingle(marketId, outcomeIndex, amount, msg.sender) {
      // Success
    } catch (bytes memory reason) {
      _clearPayerAndRevert(reason);
    }
  }

  /// @notice Merges YES and NO tokens back into collateral for a single outcome
  /// @param marketId The market identifier
  /// @param outcomeIndex The outcome to merge for
  /// @param amount Amount of YES and NO tokens to merge
  function mergeCollateralSingle(bytes32 marketId, uint8 outcomeIndex, uint256 amount)
    external
    nonReentrant
    payerContext
  {
    try manager.mergeCollateralSingle(marketId, outcomeIndex, amount, msg.sender) {
      // Success
    } catch (bytes memory reason) {
      _clearPayerAndRevert(reason);
    }
  }

  /// @notice Splits collateral into YES tokens for all outcomes
  /// @param marketId The market identifier
  /// @param amount Amount of collateral to split
  function splitCollateralBundle(bytes32 marketId, uint256 amount) external nonReentrant payerContext {
    try manager.splitCollateralBundle(marketId, amount, msg.sender) {
      // Success
    } catch (bytes memory reason) {
      _clearPayerAndRevert(reason);
    }
  }

  /// @notice Merges YES tokens from all outcomes back into collateral
  /// @param marketId The market identifier
  /// @param amount Amount of YES tokens to merge from each outcome
  function mergeCollateralBundle(bytes32 marketId, uint256 amount) external nonReentrant payerContext {
    try manager.mergeCollateralBundle(marketId, amount, msg.sender) {
      // Success
    } catch (bytes memory reason) {
      _clearPayerAndRevert(reason);
    }
  }

  /// @notice Redeems resolved position tokens for collateral
  /// @param marketId The market identifier
  /// @param outcomeIndex The outcome that was resolved
  /// @param result The result token to redeem (true for YES, false for NO)
  /// @param amount Amount of tokens to redeem
  function redeem(bytes32 marketId, uint8 outcomeIndex, bool result, uint256 amount) external nonReentrant payerContext {
    try manager.redeem(marketId, outcomeIndex, result, amount, msg.sender) {
      // Success
    } catch (bytes memory reason) {
      _clearPayerAndRevert(reason);
    }
  }

  /// @notice Callback implementation for Manager operations
  /// @dev Pulls required tokens from _payer directly to Manager
  /// @param sender Original initiator (should match _payer)
  /// @param amount Primary amount for the operation
  /// @param data Encoded operation details
  function multiOutcomeMarketCall(address sender, uint256 amount, bytes calldata data) external onlyManager {
    if (_payer == address(0)) revert InvalidCallbackSender();
    if (sender != address(this)) revert InvalidCallbackSender();

    (bytes32 operationHash) = abi.decode(data, (bytes32));

    if (operationHash == SPLIT_SINGLE_HASH) {
      // Pull collateral from payer to manager
      collateral.safeTransferFrom(_payer, address(manager), amount);
    } else if (operationHash == MERGE_SINGLE_HASH) {
      // Pull YES and NO tokens from payer to manager
      (,,, address yesToken, address noToken) = abi.decode(data, (bytes32, bytes32, uint8, address, address));
      uint256 tokenAmount = _usdcToTokenAmount(amount);
      IERC20(yesToken).safeTransferFrom(_payer, address(manager), tokenAmount);
      IERC20(noToken).safeTransferFrom(_payer, address(manager), tokenAmount);
    } else if (operationHash == SPLIT_BUNDLE_HASH) {
      // Pull collateral from payer to manager
      collateral.safeTransferFrom(_payer, address(manager), amount);
    } else if (operationHash == MERGE_BUNDLE_HASH) {
      // Pull all YES tokens from payer to manager
      (,, address[] memory yesTokens) = abi.decode(data, (bytes32, bytes32, address[]));
      uint256 tokenAmount = _usdcToTokenAmount(amount);
      for (uint256 i = 0; i < yesTokens.length; i++) {
        IERC20(yesTokens[i]).safeTransferFrom(_payer, address(manager), tokenAmount);
      }
    } else if (operationHash == REDEEM_HASH) {
      // Pull resolved token from payer to manager
      // Manager passes USDC amount, but expects token amount to be transferred
      (,,,, address token) = abi.decode(data, (bytes32, bytes32, uint8, bool, address));
      uint256 tokenAmount = _usdcToTokenAmount(amount);
      IERC20(token).safeTransferFrom(_payer, address(manager), tokenAmount);
    } else {
      revert CallbackFailed("Unknown operation");
    }
  }

  /// @notice Returns the position token address for a specific outcome and result
  /// @param marketId The market identifier
  /// @param outcomeIndex The outcome index
  /// @param result True for YES token, false for NO token
  /// @return token The position token address
  function getPositionTokenAddress(bytes32 marketId, uint8 outcomeIndex, bool result)
    external
    view
    returns (address token)
  {
    return manager.getPositionTokenAddress(marketId, outcomeIndex, result);
  }

  /// @notice Returns market collateral balance
  /// @param marketId The market identifier
  /// @return balance The collateral balance for the market
  function getMarketCollateral(bytes32 marketId) external view returns (uint256 balance) {
    return manager.marketCollateral(marketId);
  }

  /// @dev Converts USDC amount (6 decimals) to position token amount (18 decimals)
  function _usdcToTokenAmount(uint256 usdcAmount) internal pure returns (uint256) {
    return Math.mulDiv(usdcAmount, 1e18, 1e6);
  }

  /// @dev Converts position token amount (18 decimals) to USDC amount (6 decimals)
  function _tokenToUsdcAmount(uint256 tokenAmount) internal pure returns (uint256) {
    return Math.mulDiv(tokenAmount, 1e6, 1e18);
  }

  /// @dev Clears _payer and reverts with the given reason
  function _clearPayerAndRevert(bytes memory reason) internal {
    _payer = address(0);
    revert CallbackFailed(reason);
  }
}
