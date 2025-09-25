// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

/// @title IMultiOutcomeMarketCallback
/// @notice Uniswap V2–style callback invoked by the Manager during split/merge/bundle/redeem
///         to pull collateral and/or position tokens from the caller’s context.
/// @dev The implementer (e.g., Router) MUST transfer the required assets to `msg.sender` (the Manager)
///      within this call; otherwise the Manager will revert after verifying balance deltas.
interface IMultiOutcomeMarketCallback {
  /// @notice Callback from Manager to pull funds/tokens for an operation.
  /// @dev    Implementer MUST transfer the required assets to `msg.sender` (Manager) before returning. The specific
  /// assets and any per-token amounts are encoded in `data`. The Manager will verify post-call balances and revert if
  /// insufficient.
  /// @param sender The original initiator of the Manager call (typically the Router address).
  /// @param amount The primary amount owed; additional per-token amounts, if any, are in `data`.
  /// @param data ABI-encoded operation metadata (e.g., op code, marketId, outcomeIndex, token address(es), optional
  /// per-token amounts).
  function multiOutcomeMarketCall(address sender, uint256 amount, bytes calldata data) external;
}
