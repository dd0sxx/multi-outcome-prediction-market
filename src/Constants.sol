// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

/// @title Constants
/// @author dd0sxx
/// @notice Shared constants for MultiOutcomeMarket contracts
abstract contract Constants {
  /// @notice Pre-computed keccak256 hashes for callback operation types
  bytes32 internal constant SPLIT_SINGLE_HASH = 0x176a537e64c42e06bca715fa7ae19b245805e85aca6b09ed0818ad581357f7b8; // keccak256("SPLIT_SINGLE")
  bytes32 internal constant MERGE_SINGLE_HASH = 0xdf17ebc0ac2a1a674ead92939e3d0a99e969233d47320eebe5c1b2f31e595455; // keccak256("MERGE_SINGLE")
  bytes32 internal constant SPLIT_BUNDLE_HASH = 0x0fdf99c4af84cab4f57618e6d27e03bfb5386da6010819050f351c89fc31772e; // keccak256("SPLIT_BUNDLE")
  bytes32 internal constant MERGE_BUNDLE_HASH = 0x098a9d5ae529d39c5542b42e41a6507e1df62452b52f7401a44800f5ccde36e2; // keccak256("MERGE_BUNDLE")
  bytes32 internal constant REDEEM_HASH = 0xeba135a74248c737f901cbd8d0f53e729a3f212e734748c2e0d8d39096125e5c; // keccak256("REDEEM")
}
