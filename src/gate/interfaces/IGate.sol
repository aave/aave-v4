// SPDX-License-Identifier: LicenseRef-BUSL
pragma solidity ^0.8.0;

/// @title IGate
/// @author Aave Labs
/// @notice Minimal interface for a Gate checking user actions on a Spoke.
interface IGate {
  /// @notice Checks whether `caller` is allowed to perform the call encoded in `data` on `spoke`.
  /// @dev It reverts if the call is not allowed.
  /// @param spoke The address of the Spoke.
  /// @param caller The address of the caller of the Spoke.
  /// @param data The full calldata of the Spoke call, including the function selector and parameters.
  function gateCheck(address spoke, address caller, bytes calldata data) external view;

  /// @notice Returns whether `caller` is allowed to perform the call encoded in `data` on `spoke`.
  /// @param spoke The address of the Spoke.
  /// @param caller The address of the caller of the Spoke.
  /// @param data The full calldata of the Spoke call, including the function selector and parameters.
  /// @return True if the call is allowed.
  function isAllowed(
    address spoke,
    address caller,
    bytes calldata data
  ) external view returns (bool);
}
