// SPDX-License-Identifier: LicenseRef-BUSL
pragma solidity ^0.8.0;

import {ISpokeGate} from 'src/gate/interfaces/ISpokeGate.sol';

type PermissionedActions is uint16;

/// @title IPermissionGate
/// @author Aave Labs
/// @notice Interface for the gate restricting permissioned Spoke actions to approved accounts.
interface IPermissionGate is ISpokeGate {
  /// @notice Emitted when the permissioned status of an action is updated.
  /// @param action The action.
  /// @param permissioned True if the action is permissioned.
  event SetPermissionedAction(Action indexed action, bool permissioned);

  /// @notice Emitted when the approval status of an account is updated.
  /// @param account The address of the account.
  /// @param approved True if the account is approved for permissioned actions.
  event SetApprovedAccount(address indexed account, bool approved);

  /// @notice Emitted when the authorization status of a position manager on a Spoke is updated.
  /// @param spoke The address of the Spoke.
  /// @param positionManager The address of the position manager.
  /// @param authorized True if the position manager can act on behalf of accounts that are not approved on `spoke`.
  event SetAuthorizedPositionManager(
    address indexed spoke,
    address indexed positionManager,
    bool authorized
  );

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

  /// @notice Sets the authorization status of a position manager to act on behalf of accounts that are not approved,
  /// on a Spoke.
  /// @dev The position manager must also be an approved account to perform permissioned actions.
  /// @param spoke The address of the Spoke.
  /// @param positionManager The address of the position manager.
  /// @param authorized True to authorize the position manager, false to revoke authorization.
  function setAuthorizedPositionManager(
    address spoke,
    address positionManager,
    bool authorized
  ) external;

  /// @notice Returns whether the action is permissioned.
  /// @param action The action.
  /// @return True if the action is restricted to approved accounts.
  function isActionPermissioned(Action action) external view returns (bool);

  /// @notice Returns whether the account is approved for permissioned actions.
  /// @param account The address of the account.
  /// @return True if the account is approved.
  function isApprovedAccount(address account) external view returns (bool);

  /// @notice Returns whether the position manager can act on behalf of accounts that are not approved, on a Spoke.
  /// @param spoke The address of the Spoke.
  /// @param positionManager The address of the position manager.
  /// @return True if the position manager is authorized on `spoke`.
  function isAuthorizedPositionManager(
    address spoke,
    address positionManager
  ) external view returns (bool);
}
