// SPDX-License-Identifier: LicenseRef-BUSL
pragma solidity ^0.8.0;

import {IBaseGate} from 'src/gate/interfaces/IBaseGate.sol';

type PermissionedActions is uint16;

/// @title IPermissionGate
/// @author Aave Labs
/// @notice Interface for the gate restricting permissioned Spoke actions to approved accounts.
interface IPermissionGate is IBaseGate {
  /// @notice Emitted when the permissioned status of an action is updated.
  /// @param action The action.
  /// @param permissioned True if the action is permissioned.
  event SetPermissionedAction(Action indexed action, bool permissioned);

  /// @notice Emitted when the approval status of an account is updated.
  /// @param account The address of the account.
  /// @param approved True if the account is approved for permissioned actions.
  event SetApprovedAccount(address indexed account, bool approved);

  /// @notice Thrown when the account is not approved to perform a permissioned action.
  /// @param account The address of the account.
  error AccountNotApproved(address account);

  /// @notice Sets the permissioned status of an action.
  /// @param action The action.
  /// @param permissioned True to restrict the action to approved accounts, false to open it to any account.
  function setPermissionedAction(Action action, bool permissioned) external;

  /// @notice Sets the approval status of an account for permissioned actions.
  /// @param account The address of the account.
  /// @param approved True to approve the account, false to revoke approval.
  function setApprovedAccount(address account, bool approved) external;

  /// @notice Returns whether the action is permissioned.
  /// @param action The action.
  /// @return True if the action is restricted to approved accounts.
  function isActionPermissioned(Action action) external view returns (bool);

  /// @notice Returns whether the account is approved for permissioned actions.
  /// @param account The address of the account.
  /// @return True if the account is approved.
  function isApprovedAccount(address account) external view returns (bool);
}
