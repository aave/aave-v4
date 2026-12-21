// SPDX-License-Identifier: LicenseRef-BUSL
pragma solidity 0.8.28;

import {Ownable2StepUpgradeable} from 'src/dependencies/openzeppelin-upgradeable/Ownable2StepUpgradeable.sol';
import {PermissionedActionsMap} from 'src/gate/libraries/PermissionedActionsMap.sol';
import {SpokeCalldataDecoder} from 'src/gate/libraries/SpokeCalldataDecoder.sol';
import {IPermissionGate, PermissionedActions} from 'src/gate/interfaces/IPermissionGate.sol';
import {BaseSpokeGate} from 'src/gate/BaseSpokeGate.sol';

/// @title PermissionGate
/// @author Aave Labs
/// @notice Gate restricting permissioned Spoke actions to owner-approved accounts, both the caller and the
/// account the call acts on behalf of.
/// @dev Contract must be set as the gate of a Spoke via `updateGate`, and may serve several Spokes.
/// @dev Position managers acting on behalf of users are seen as the caller, hence they must be approved themselves
/// for permissioned actions, and approving one means trusting its own access control.
/// @dev An approved position manager that is also authorized by the owner on a Spoke can act on behalf of accounts
/// that are not approved on that Spoke, such as accounts whose approval was revoked.
/// @dev `LiquidationCall` and `SetUserPositionManager` only check the caller: a user who is not approved remains
/// liquidatable, and the position manager being set is only checked once it acts as a caller.
/// @dev A `LiquidationCall` receiving shares supplies them to the caller, hence it is also permissioned when
/// `Supply` is.
contract PermissionGate is IPermissionGate, BaseSpokeGate, Ownable2StepUpgradeable {
  using PermissionedActionsMap for PermissionedActions;
  using SpokeCalldataDecoder for bytes;

  /// @notice The revision of the gate, used for upgrades.
  uint64 public constant GATE_REVISION = 1;

  /// @dev Bitmap of permissioned actions.
  PermissionedActions internal _permissionedActions;

  /// @dev Map of accounts to their approval status for permissioned actions.
  mapping(address account => bool approved) internal _approvedAccounts;

  /// @dev Map of Spokes to position managers to their authorization status to act on behalf of accounts that are
  /// not approved.
  mapping(address spoke => mapping(address positionManager => bool authorized))
    internal _authorizedPositionManagers;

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
  function setAuthorizedPositionManager(
    address spoke,
    address positionManager,
    bool authorized
  ) external onlyOwner {
    _authorizedPositionManagers[spoke][positionManager] = authorized;
    emit SetAuthorizedPositionManager(spoke, positionManager, authorized);
  }

  /// @inheritdoc IPermissionGate
  function isActionPermissioned(Action action) external view returns (bool) {
    return _permissionedActions.isPermissioned(action);
  }

  /// @inheritdoc IPermissionGate
  function isApprovedAccount(address account) external view returns (bool) {
    return _approvedAccounts[account];
  }

  /// @inheritdoc IPermissionGate
  function isAuthorizedPositionManager(
    address spoke,
    address positionManager
  ) external view returns (bool) {
    return _authorizedPositionManagers[spoke][positionManager];
  }

  /// @dev Checks that `caller`, and the account the call acts on behalf of, are approved if `action` is permissioned.
  function _checkAction(
    address spoke,
    address caller,
    Action action,
    bytes calldata data
  ) internal view override {
    bool permissioned = _permissionedActions.isPermissioned(action);
    if (!permissioned && action == Action.LiquidationCall) {
      (, , , , bool receiveShares) = data.decodeLiquidationCall();
      permissioned = receiveShares && _permissionedActions.isPermissioned(Action.Supply);
    }
    if (!permissioned) {
      return;
    }
    require(_approvedAccounts[caller], AccountNotApproved(caller));
    address onBehalfOf = data.decodeOnBehalfOf({action: action, caller: caller});
    require(
      onBehalfOf == caller ||
        _approvedAccounts[onBehalfOf] ||
        _authorizedPositionManagers[spoke][caller],
      AccountNotApproved(onBehalfOf)
    );
  }
}
