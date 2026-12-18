// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {PermissionedActionsMap} from 'src/gate/libraries/PermissionedActionsMap.sol';
import {ISpokeGate} from 'src/gate/interfaces/ISpokeGate.sol';
import {PermissionedActions} from 'src/gate/interfaces/IPermissionGate.sol';

contract PermissionedActionsMapWrapper {
  using PermissionedActionsMap for PermissionedActions;

  function setPermissioned(
    PermissionedActions self,
    ISpokeGate.Action action,
    bool permissioned
  ) external pure returns (PermissionedActions) {
    return self.setPermissioned(action, permissioned);
  }

  function isPermissioned(
    PermissionedActions self,
    ISpokeGate.Action action
  ) external pure returns (bool) {
    return self.isPermissioned(action);
  }
}
