// SPDX-License-Identifier: LicenseRef-BUSL
pragma solidity 0.8.28;

import {Ownable2StepUpgradeable} from 'src/dependencies/openzeppelin-upgradeable/Ownable2StepUpgradeable.sol';
import {PermissionedActionsMap} from 'src/gate/libraries/PermissionedActionsMap.sol';
import {SpokeCalldataDecoder} from 'src/gate/libraries/SpokeCalldataDecoder.sol';
import {IPermissionGate, PermissionedActions} from 'src/gate/interfaces/IPermissionGate.sol';
import {BaseGate} from 'src/gate/BaseGate.sol';

/// @title PermissionGate
/// @author Aave Labs
/// @notice Gate restricting permissioned Spoke actions to owner-approved accounts, both the caller and the
/// account the call acts on behalf of.
/// @dev Contract must be set as the gate of a Spoke via `updateGate`, and may serve several Spokes.
/// @dev Position managers acting on behalf of users are seen as the caller, hence they must be approved themselves
/// for permissioned actions, and approving one means trusting its own access control.
/// @dev `LiquidationCall` and `SetUserPositionManager` only check the caller: a user who is not approved remains
/// liquidatable, and the position manager being set is only checked once it acts as a caller.
contract PermissionGate is IPermissionGate, BaseGate, Ownable2StepUpgradeable {
  using PermissionedActionsMap for PermissionedActions;
  using SpokeCalldataDecoder for bytes;

  /// @notice The revision of the gate, used for upgrades.
  uint64 public constant GATE_REVISION = 1;

  /// @dev Bitmap of permissioned actions.
  PermissionedActions internal _permissionedActions;

  /// @dev Map of accounts to their approval status for permissioned actions.
  mapping(address account => bool approved) internal _approvedAccounts;

  /// @dev Reserved storage space to allow for future layout updates.
  uint256[50] private __gap;

  /// @dev Constructor.
  constructor() {
    _disableInitializers();
  }

  /// @notice Initializer.
  /// @param initialOwner The address of the initial owner.
  function initialize(address initialOwner) external reinitializer(GATE_REVISION) {
    __Ownable_init(initialOwner);
    __Ownable2Step_init();
  }

  /// @inheritdoc IPermissionGate
  function setPermissionedAction(Action action, bool permissioned) external onlyOwner {
    _permissionedActions = _permissionedActions.setPermissioned(action, permissioned);
    emit SetPermissionedAction(action, permissioned);
  }

  /// @inheritdoc IPermissionGate
  function setApprovedAccount(address account, bool approved) external onlyOwner {
    _approvedAccounts[account] = approved;
    emit SetApprovedAccount(account, approved);
  }

  /// @inheritdoc IPermissionGate
  function isActionPermissioned(Action action) external view returns (bool) {
    return _permissionedActions.isPermissioned(action);
  }

  /// @inheritdoc IPermissionGate
  function isApprovedAccount(address account) external view returns (bool) {
    return _approvedAccounts[account];
  }

  /// @dev Checks that `caller`, and the account the call acts on behalf of, are approved if `action` is permissioned.
  function _checkAction(address caller, Action action, bytes calldata data) internal view override {
    if (!_permissionedActions.isPermissioned(action)) {
      return;
    }
    require(_approvedAccounts[caller], AccountNotApproved(caller));
    address onBehalfOf = data.decodeOnBehalfOf({action: action, caller: caller});
    require(onBehalfOf == caller || _approvedAccounts[onBehalfOf], AccountNotApproved(onBehalfOf));
  }
}
