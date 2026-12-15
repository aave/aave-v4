// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {PermissionedActionsMap} from 'src/gate/libraries/PermissionedActionsMap.sol';
import {IBaseGate} from 'src/gate/interfaces/IBaseGate.sol';
import {PermissionedActions} from 'src/gate/interfaces/IPermissionGate.sol';

contract PermissionedActionsMapWrapper {
  using PermissionedActionsMap for PermissionedActions;

  function setPermissioned(
    PermissionedActions self,
    IBaseGate.Action action,
    bool permissioned
  ) external pure returns (PermissionedActions) {
    return self.setPermissioned(action, permissioned);
  }

  function isPermissioned(
    PermissionedActions self,
    IBaseGate.Action action
  ) external pure returns (bool) {
    return self.isPermissioned(action);
  }
}
