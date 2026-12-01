// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import 'tests/deployments/procedures/ProceduresBase.t.sol';

contract AaveV4EmergencyStewardRolesProcedureTest is ProceduresBase {
  AaveV4EmergencyStewardRolesProcedureWrapper public wrapper;
  address public emergencySteward = makeAddr('emergencySteward');

  function setUp() public override {
    super.setUp();
    wrapper = new AaveV4EmergencyStewardRolesProcedureWrapper();
  }

  function test_grantEmergencyStewardRole_reverts() public {
    vm.expectRevert('invalid access manager');
    wrapper.grantEmergencyStewardRole({
      accessManager: address(0),
      role: Roles.EMERGENCY_STEWARD_DOMAIN_ADMIN_ROLE,
      admin: admin
    });

    vm.expectRevert('invalid admin');
    wrapper.grantEmergencyStewardRole({
      accessManager: accessManager,
      role: Roles.EMERGENCY_STEWARD_DOMAIN_ADMIN_ROLE,
      admin: address(0)
    });
  }

  function test_setupEmergencyStewardRoles_reverts() public {
    vm.expectRevert('invalid access manager');
    wrapper.setupEmergencyStewardRoles({
      accessManager: address(0),
      emergencySteward: emergencySteward
    });

    vm.expectRevert('invalid emergency steward');
    wrapper.setupEmergencyStewardRoles({
      accessManager: accessManager,
      emergencySteward: address(0)
    });
  }

  function test_setupEmergencyStewardRole_reverts() public {
    bytes4[] memory selectors = wrapper.getEmergencyStewardPauseRoleSelectors();

    vm.expectRevert('invalid access manager');
    wrapper.setupEmergencyStewardRole({
      accessManager: address(0),
      emergencySteward: emergencySteward,
      role: Roles.EMERGENCY_STEWARD_PAUSE_ROLE,
      selectors: selectors
    });

    vm.expectRevert('invalid emergency steward');
    wrapper.setupEmergencyStewardRole({
      accessManager: accessManager,
      emergencySteward: address(0),
      role: Roles.EMERGENCY_STEWARD_PAUSE_ROLE,
      selectors: selectors
    });
  }

  function test_grantEmergencyStewardAllRoles() public {
    _grantAdminToWrapper(address(wrapper));
    wrapper.grantEmergencyStewardAllRoles({accessManager: accessManager, admin: admin});

    (uint64[] memory roles, ) = RoleSelectors.emergencyStewardRoles();
    for (uint256 i; i < roles.length; i++) {
      (bool hasRole, ) = IAccessManager(accessManager).hasRole(roles[i], admin);
      assertTrue(hasRole);
    }
  }

  function test_setupEmergencyStewardRoles() public {
    _grantAdminToWrapper(address(wrapper));
    wrapper.setupEmergencyStewardRoles({
      accessManager: accessManager,
      emergencySteward: emergencySteward
    });

    (uint64[] memory roles, bytes4[][] memory selectors) = RoleSelectors.emergencyStewardRoles();
    for (uint256 i; i < roles.length; i++) {
      for (uint256 j; j < selectors[i].length; j++) {
        assertEq(
          IAccessManager(accessManager).getTargetFunctionRole(emergencySteward, selectors[i][j]),
          roles[i]
        );
      }
    }
  }

  function test_getEmergencyStewardPauseRoleSelectors() public view {
    bytes4[] memory selectors = wrapper.getEmergencyStewardPauseRoleSelectors();
    assertEq(selectors.length, 2);
    assertEq(selectors[0], IEmergencySteward.pauseAllReserves.selector);
    assertEq(selectors[1], IEmergencySteward.pauseAllReservesAndZeroCF.selector);
  }

  function test_getEmergencyStewardFreezeRoleSelectors() public view {
    bytes4[] memory selectors = wrapper.getEmergencyStewardFreezeRoleSelectors();
    assertEq(selectors.length, 4);
    assertEq(selectors[0], IEmergencySteward.freezeSpoke.selector);
    assertEq(selectors[1], IEmergencySteward.freezeAsset.selector);
    assertEq(selectors[2], IEmergencySteward.zeroAssetCollateralFactor.selector);
    assertEq(selectors[3], IEmergencySteward.disableAssetBorrowing.selector);
  }

  function test_getEmergencyStewardReleaseRoleSelectors() public view {
    bytes4[] memory selectors = wrapper.getEmergencyStewardReleaseRoleSelectors();
    assertEq(selectors.length, 5);
    assertEq(selectors[0], IEmergencySteward.unpauseAllReserves.selector);
    assertEq(selectors[1], IEmergencySteward.unfreezeSpoke.selector);
    assertEq(selectors[2], IEmergencySteward.restoreSpokeCollateralFactor.selector);
    assertEq(selectors[3], IEmergencySteward.unfreezeAsset.selector);
    assertEq(selectors[4], IEmergencySteward.restoreAssetCollateralFactor.selector);
  }

  function test_canCall_emergencyStewardAllRoles() public {
    _grantAdminToWrapper(address(wrapper));
    wrapper.grantEmergencyStewardAllRoles({accessManager: accessManager, admin: admin});
    wrapper.setupEmergencyStewardRoles({
      accessManager: accessManager,
      emergencySteward: emergencySteward
    });

    (, bytes4[][] memory selectors) = RoleSelectors.emergencyStewardRoles();
    for (uint256 i; i < selectors.length; i++) {
      _assertCanCall(emergencySteward, selectors[i]);
    }
  }

  function _grantAdminToWrapper(address _wrapper) internal {
    vm.prank(accessManagerAdmin);
    IAccessManager(accessManager).grantRole(Roles.ACCESS_MANAGER_ADMIN_ROLE, _wrapper, 0);
  }
}
