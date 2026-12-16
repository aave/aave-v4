// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {Test} from 'forge-std/Test.sol';
import {ISpokeGate} from 'src/gate/interfaces/ISpokeGate.sol';
import {PermissionedActions} from 'src/gate/interfaces/IPermissionGate.sol';
import {PermissionedActionsMapWrapper} from 'tests/helpers/mocks/PermissionedActionsMapWrapper.sol';

contract PermissionedActionsMapTest is Test {
  uint256 internal constant ACTION_COUNT = uint256(type(ISpokeGate.Action).max) + 1;

  PermissionedActionsMapWrapper internal w;

  function setUp() public {
    w = new PermissionedActionsMapWrapper();
  }

  function test_action_bits() public view {
    assertEq(ACTION_COUNT, 12);
    for (uint256 i; i < ACTION_COUNT; ++i) {
      PermissionedActions actions = w.setPermissioned(
        PermissionedActions.wrap(0),
        ISpokeGate.Action(i),
        true
      );
      assertEq(PermissionedActions.unwrap(actions), 1 << i);
    }
  }

  function test_setPermissioned_fuzz(
    uint16 rawActions,
    uint256 actionIndex,
    bool permissioned
  ) public view {
    actionIndex = bound(actionIndex, 0, ACTION_COUNT - 1);
    uint16 mask = uint16(1 << actionIndex);

    PermissionedActions updated = w.setPermissioned(
      PermissionedActions.wrap(rawActions),
      ISpokeGate.Action(actionIndex),
      permissioned
    );

    uint16 expected = permissioned ? rawActions | mask : rawActions & ~mask;
    assertEq(PermissionedActions.unwrap(updated), expected);
  }

  function test_isPermissioned_fuzz(uint16 rawActions, uint256 actionIndex) public view {
    actionIndex = bound(actionIndex, 0, ACTION_COUNT - 1);

    assertEq(
      w.isPermissioned(PermissionedActions.wrap(rawActions), ISpokeGate.Action(actionIndex)),
      (rawActions >> actionIndex) & 1 == 1
    );
  }
}
