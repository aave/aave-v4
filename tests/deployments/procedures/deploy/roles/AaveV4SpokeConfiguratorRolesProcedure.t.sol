// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import 'tests/deployments/procedures/ProceduresBase.t.sol';

import {ISpokeConfigurator} from 'src/spoke/interfaces/ISpokeConfigurator.sol';

contract AaveV4SpokeConfiguratorRolesProcedureTest is ProceduresBase {
  AaveV4SpokeConfiguratorRolesProcedureWrapper public wrapper;
  address public spokeConfigurator = makeAddr('spokeConfigurator');

  function setUp() public override {
    super.setUp();
    wrapper = new AaveV4SpokeConfiguratorRolesProcedureWrapper();
  }

  function test_grantSpokeConfiguratorRole_reverts() public {
    vm.expectRevert('invalid access manager');
    wrapper.grantSpokeConfiguratorRole({
      accessManager: address(0),
      role: Roles.SPOKE_CONFIGURATOR_DOMAIN_ADMIN_ROLE,
      admin: admin
    });

    vm.expectRevert('invalid admin');
    wrapper.grantSpokeConfiguratorRole({
      accessManager: accessManager,
      role: Roles.SPOKE_CONFIGURATOR_DOMAIN_ADMIN_ROLE,
      admin: address(0)
    });
  }

  function test_setupSpokeConfiguratorRoles_reverts() public {
    vm.expectRevert('invalid access manager');
    wrapper.setupSpokeConfiguratorRoles({
      accessManager: address(0),
      spokeConfigurator: spokeConfigurator
    });

    vm.expectRevert('invalid spoke configurator');
    wrapper.setupSpokeConfiguratorRoles({
      accessManager: accessManager,
      spokeConfigurator: address(0)
    });
  }

  function test_setupSpokeConfiguratorRole_reverts() public {
    bytes4[] memory selectors = wrapper.getSpokeConfiguratorDomainAdminRoleSelectors();

    vm.expectRevert('invalid access manager');
    wrapper.setupSpokeConfiguratorRole({
      accessManager: address(0),
      spokeConfigurator: spokeConfigurator,
      role: Roles.SPOKE_CONFIGURATOR_DOMAIN_ADMIN_ROLE,
      selectors: selectors
    });

    vm.expectRevert('invalid spoke configurator');
    wrapper.setupSpokeConfiguratorRole({
      accessManager: accessManager,
      spokeConfigurator: address(0),
      role: Roles.SPOKE_CONFIGURATOR_DOMAIN_ADMIN_ROLE,
      selectors: selectors
    });
  }

  function test_grantSpokeConfiguratorAllRoles() public {
    _grantAdminToWrapper(address(wrapper));
    wrapper.grantSpokeConfiguratorAllRoles({accessManager: accessManager, admin: admin});

    (uint64[] memory roles, ) = RoleSelectors.spokeConfiguratorRoles();
    for (uint256 i; i < roles.length; i++) {
      (bool hasRole, ) = IAccessManager(accessManager).hasRole(roles[i], admin);
      assertTrue(hasRole);
    }
  }

  function test_setupSpokeConfiguratorRoles() public {
    _grantAdminToWrapper(address(wrapper));
    wrapper.setupSpokeConfiguratorRoles({
      accessManager: accessManager,
      spokeConfigurator: spokeConfigurator
    });

    (uint64[] memory roles, bytes4[][] memory selectors) = RoleSelectors.spokeConfiguratorRoles();
    for (uint256 i; i < roles.length; i++) {
      for (uint256 j; j < selectors[i].length; j++) {
        assertEq(
          IAccessManager(accessManager).getTargetFunctionRole(spokeConfigurator, selectors[i][j]),
          roles[i]
        );
      }
    }
  }

  function test_setupSpokeConfiguratorRoles_mapsEveryFunction() public {
    _grantAdminToWrapper(address(wrapper));
    wrapper.setupSpokeConfiguratorRoles({
      accessManager: accessManager,
      spokeConfigurator: spokeConfigurator
    });

    bytes4[] memory getters = new bytes4[](3);
    getters[0] = ISpokeConfigurator.getSavedCollateralFactor.selector;
    getters[1] = ISpokeConfigurator.getFrozenByBulkLevers.selector;
    getters[2] = ISpokeConfigurator.getPausedByBulkLevers.selector;
    _assertEveryFunctionHasRole(
      'out/ISpokeConfigurator.sol/ISpokeConfigurator.json',
      spokeConfigurator,
      getters
    );
  }

  function _grantAdminToWrapper(address _wrapper) internal {
    vm.prank(accessManagerAdmin);
    IAccessManager(accessManager).grantRole(Roles.ACCESS_MANAGER_ADMIN_ROLE, _wrapper, 0);
  }

  function test_getSpokeConfiguratorDomainAdminRoleSelectors() public view {
    bytes4[] memory selectors = wrapper.getSpokeConfiguratorDomainAdminRoleSelectors();
    assertEq(selectors.length, 5);
    assertEq(selectors[0], ISpokeConfigurator.updateReservePriceSource.selector);
    assertEq(selectors[1], ISpokeConfigurator.updateReceiveSharesEnabled.selector);
    assertEq(selectors[2], ISpokeConfigurator.addLiquidationFee.selector);
    assertEq(selectors[3], ISpokeConfigurator.updateLiquidationFee.selector);
    assertEq(selectors[4], ISpokeConfigurator.updatePositionManager.selector);
  }

  function test_getSpokeConfiguratorEmergencyStewardRoleSelectors() public view {
    bytes4[] memory selectors = wrapper.getSpokeConfiguratorEmergencyStewardRoleSelectors();
    assertEq(selectors.length, 6);
    assertEq(selectors[0], ISpokeConfigurator.holdPaused.selector);
    assertEq(selectors[1], ISpokeConfigurator.releasePaused.selector);
    assertEq(selectors[2], ISpokeConfigurator.holdFrozen.selector);
    assertEq(selectors[3], ISpokeConfigurator.releaseFrozen.selector);
    assertEq(selectors[4], ISpokeConfigurator.holdZeroCollateralFactor.selector);
    assertEq(selectors[5], ISpokeConfigurator.releaseZeroCollateralFactor.selector);
  }

  function test_getSpokeConfiguratorPauseRoleSelectors() public view {
    bytes4[] memory selectors = wrapper.getSpokeConfiguratorPauseRoleSelectors();
    assertEq(selectors.length, 2);
    assertEq(selectors[0], ISpokeConfigurator.pauseReserve.selector);
    assertEq(selectors[1], ISpokeConfigurator.pauseReserveAndZeroCF.selector);
  }

  function test_getSpokeConfiguratorFreezeRoleSelectors() public view {
    bytes4[] memory selectors = wrapper.getSpokeConfiguratorFreezeRoleSelectors();
    assertEq(selectors.length, 3);
    assertEq(selectors[0], ISpokeConfigurator.freezeReserve.selector);
    assertEq(selectors[1], ISpokeConfigurator.disableBorrowing.selector);
    assertEq(selectors[2], ISpokeConfigurator.zeroCollateralFactor.selector);
  }

  function test_getSpokeConfiguratorReleaseRoleSelectors() public view {
    bytes4[] memory selectors = wrapper.getSpokeConfiguratorReleaseRoleSelectors();
    assertEq(selectors.length, 2);
    assertEq(selectors[0], ISpokeConfigurator.unfreezeReserve.selector);
    assertEq(selectors[1], ISpokeConfigurator.restoreCollateralFactor.selector);
  }

  function test_getSpokeConfiguratorCollateralRoleSelectors() public view {
    bytes4[] memory selectors = wrapper.getSpokeConfiguratorCollateralRoleSelectors();
    assertEq(selectors.length, 3);
    assertEq(selectors[0], ISpokeConfigurator.updateCollateralRisk.selector);
    assertEq(selectors[1], ISpokeConfigurator.addDynamicReserveConfig.selector);
    assertEq(selectors[2], ISpokeConfigurator.updateDynamicReserveConfig.selector);
  }

  function test_getSpokeConfiguratorLiquidationRoleSelectors() public view {
    bytes4[] memory selectors = wrapper.getSpokeConfiguratorLiquidationRoleSelectors();
    assertEq(selectors.length, 4);
    assertEq(selectors[0], ISpokeConfigurator.updateLiquidationTargetHealthFactor.selector);
    assertEq(selectors[1], ISpokeConfigurator.updateHealthFactorForMaxBonus.selector);
    assertEq(selectors[2], ISpokeConfigurator.updateLiquidationBonusFactor.selector);
    assertEq(selectors[3], ISpokeConfigurator.updateLiquidationConfig.selector);
  }

  function test_getSpokeConfiguratorListingRoleSelectors() public view {
    bytes4[] memory selectors = wrapper.getSpokeConfiguratorListingRoleSelectors();
    assertEq(selectors.length, 1);
    assertEq(selectors[0], ISpokeConfigurator.addReserve.selector);
  }

  function test_getSpokeConfiguratorPositionManagerBrakeRoleSelectors() public view {
    bytes4[] memory selectors = wrapper.getSpokeConfiguratorPositionManagerBrakeRoleSelectors();
    assertEq(selectors.length, 1);
    assertEq(selectors[0], ISpokeConfigurator.deactivatePositionManager.selector);
  }

  function test_getSpokeConfiguratorReserveSettersRoleSelectors() public view {
    bytes4[] memory selectors = wrapper.getSpokeConfiguratorReserveSettersRoleSelectors();
    assertEq(selectors.length, 4);
    assertEq(selectors[0], ISpokeConfigurator.updateFrozen.selector);
    assertEq(selectors[1], ISpokeConfigurator.updateBorrowable.selector);
    assertEq(selectors[2], ISpokeConfigurator.addMaxLiquidationBonus.selector);
    assertEq(selectors[3], ISpokeConfigurator.updateMaxLiquidationBonus.selector);
  }

  function test_getSpokeConfiguratorCollateralFactorRoleSelectors() public view {
    bytes4[] memory selectors = wrapper.getSpokeConfiguratorCollateralFactorRoleSelectors();
    assertEq(selectors.length, 2);
    assertEq(selectors[0], ISpokeConfigurator.addCollateralFactor.selector);
    assertEq(selectors[1], ISpokeConfigurator.updateCollateralFactor.selector);
  }

  function test_getSpokeConfiguratorPauseFlagRoleSelectors() public view {
    bytes4[] memory selectors = wrapper.getSpokeConfiguratorPauseFlagRoleSelectors();
    assertEq(selectors.length, 1);
    assertEq(selectors[0], ISpokeConfigurator.updatePaused.selector);
  }

  function test_canCall_spokeConfiguratorAllRoles() public {
    _grantAdminToWrapper(address(wrapper));
    wrapper.grantSpokeConfiguratorAllRoles({accessManager: accessManager, admin: admin});
    wrapper.setupSpokeConfiguratorRoles({
      accessManager: accessManager,
      spokeConfigurator: spokeConfigurator
    });

    (, bytes4[][] memory selectors) = RoleSelectors.spokeConfiguratorRoles();
    for (uint256 i; i < selectors.length; i++) {
      _assertCanCall(spokeConfigurator, selectors[i]);
    }
  }
}
