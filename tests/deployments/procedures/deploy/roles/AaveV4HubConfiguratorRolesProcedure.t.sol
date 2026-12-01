// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import 'tests/deployments/procedures/ProceduresBase.t.sol';

import {IHubConfigurator} from 'src/hub/interfaces/IHubConfigurator.sol';

contract AaveV4HubConfiguratorRolesProcedureTest is ProceduresBase {
  AaveV4HubConfiguratorRolesProcedureWrapper public wrapper;
  address public hubConfigurator = makeAddr('hubConfigurator');

  function setUp() public override {
    super.setUp();
    wrapper = new AaveV4HubConfiguratorRolesProcedureWrapper();
  }

  function test_grantHubConfiguratorRole_reverts() public {
    vm.expectRevert('invalid access manager');
    wrapper.grantHubConfiguratorRole({
      accessManager: address(0),
      role: Roles.HUB_CONFIGURATOR_DOMAIN_ADMIN_ROLE,
      admin: admin
    });

    vm.expectRevert('invalid admin');
    wrapper.grantHubConfiguratorRole({
      accessManager: accessManager,
      role: Roles.HUB_CONFIGURATOR_DOMAIN_ADMIN_ROLE,
      admin: address(0)
    });
  }

  function test_setupHubConfiguratorAllRoles_reverts() public {
    vm.expectRevert('invalid access manager');
    wrapper.setupHubConfiguratorAllRoles({
      accessManager: address(0),
      hubConfigurator: hubConfigurator
    });

    vm.expectRevert('invalid hub configurator');
    wrapper.setupHubConfiguratorAllRoles({
      accessManager: accessManager,
      hubConfigurator: address(0)
    });
  }

  function test_setupHubConfiguratorRole_reverts() public {
    bytes4[] memory selectors = wrapper.getHubConfiguratorDomainAdminRoleSelectors();

    vm.expectRevert('invalid access manager');
    wrapper.setupHubConfiguratorRole({
      accessManager: address(0),
      hubConfigurator: hubConfigurator,
      role: Roles.HUB_CONFIGURATOR_DOMAIN_ADMIN_ROLE,
      selectors: selectors
    });

    vm.expectRevert('invalid hub configurator');
    wrapper.setupHubConfiguratorRole({
      accessManager: accessManager,
      hubConfigurator: address(0),
      role: Roles.HUB_CONFIGURATOR_DOMAIN_ADMIN_ROLE,
      selectors: selectors
    });
  }

  function test_grantHubConfiguratorAllRoles() public {
    _grantAdminToWrapper(address(wrapper));
    wrapper.grantHubConfiguratorAllRoles({accessManager: accessManager, admin: admin});

    (uint64[] memory roles, ) = RoleSelectors.hubConfiguratorRoles();
    for (uint256 i; i < roles.length; i++) {
      (bool hasRole, ) = IAccessManager(accessManager).hasRole(roles[i], admin);
      assertTrue(hasRole);
    }
  }

  function test_setupHubConfiguratorAllRoles() public {
    _grantAdminToWrapper(address(wrapper));
    wrapper.setupHubConfiguratorAllRoles({
      accessManager: accessManager,
      hubConfigurator: hubConfigurator
    });

    (uint64[] memory roles, bytes4[][] memory selectors) = RoleSelectors.hubConfiguratorRoles();
    for (uint256 i; i < roles.length; i++) {
      for (uint256 j; j < selectors[i].length; j++) {
        assertEq(
          IAccessManager(accessManager).getTargetFunctionRole(hubConfigurator, selectors[i][j]),
          roles[i]
        );
      }
    }
  }

  function _grantAdminToWrapper(address wrapperAddr) internal {
    vm.prank(accessManagerAdmin);
    IAccessManager(accessManager).grantRole(Roles.ACCESS_MANAGER_ADMIN_ROLE, wrapperAddr, 0);
  }

  function test_getHubConfiguratorDomainAdminRoleSelectors() public view {
    bytes4[] memory selectors = wrapper.getHubConfiguratorDomainAdminRoleSelectors();
    assertEq(selectors.length, 8);
    assertEq(selectors[0], IHubConfigurator.updateLiquidityFee.selector);
    assertEq(selectors[1], IHubConfigurator.updateFeeReceiver.selector);
    assertEq(selectors[2], IHubConfigurator.updateFeeConfig.selector);
    assertEq(selectors[3], IHubConfigurator.updateInterestRateStrategy.selector);
    assertEq(selectors[4], IHubConfigurator.updateReinvestmentController.selector);
    assertEq(selectors[5], IHubConfigurator.resetAssetCaps.selector);
    assertEq(selectors[6], IHubConfigurator.updateSpokeRiskPremiumThreshold.selector);
    assertEq(selectors[7], IHubConfigurator.resetSpokeCaps.selector);
  }

  function test_getHubConfiguratorListingRoleSelectors() public view {
    bytes4[] memory selectors = wrapper.getHubConfiguratorListingRoleSelectors();
    assertEq(selectors.length, 4);
    assertEq(selectors[0], IHubConfigurator.addAsset.selector);
    assertEq(selectors[1], IHubConfigurator.addAssetWithDecimals.selector);
    assertEq(selectors[2], IHubConfigurator.addSpoke.selector);
    assertEq(selectors[3], IHubConfigurator.addSpokeToAssets.selector);
  }

  function test_getHubConfiguratorHaltRoleSelectors() public view {
    bytes4[] memory selectors = wrapper.getHubConfiguratorHaltRoleSelectors();
    assertEq(selectors.length, 3);
    assertEq(selectors[0], IHubConfigurator.haltAsset.selector);
    assertEq(selectors[1], IHubConfigurator.haltSpoke.selector);
    assertEq(selectors[2], IHubConfigurator.haltHub.selector);
  }

  function test_getHubConfiguratorCapZeroRoleSelectors() public view {
    bytes4[] memory selectors = wrapper.getHubConfiguratorCapZeroRoleSelectors();
    assertEq(selectors.length, 2);
    assertEq(selectors[0], IHubConfigurator.zeroAssetCaps.selector);
    assertEq(selectors[1], IHubConfigurator.zeroSpokeCaps.selector);
  }

  function test_getHubConfiguratorHaltReleaseRoleSelectors() public view {
    bytes4[] memory selectors = wrapper.getHubConfiguratorHaltReleaseRoleSelectors();
    assertEq(selectors.length, 6);
    assertEq(selectors[0], IHubConfigurator.restoreAssetCaps.selector);
    assertEq(selectors[1], IHubConfigurator.unhaltAsset.selector);
    assertEq(selectors[2], IHubConfigurator.updateSpokeHalted.selector);
    assertEq(selectors[3], IHubConfigurator.unhaltSpoke.selector);
    assertEq(selectors[4], IHubConfigurator.restoreSpokeCaps.selector);
    assertEq(selectors[5], IHubConfigurator.unhaltHub.selector);
  }

  function test_getHubConfiguratorRatesRoleSelectors() public view {
    bytes4[] memory selectors = wrapper.getHubConfiguratorRatesRoleSelectors();
    assertEq(selectors.length, 1);
    assertEq(selectors[0], IHubConfigurator.updateInterestRateData.selector);
  }

  function test_getHubConfiguratorCapsRoleSelectors() public view {
    bytes4[] memory selectors = wrapper.getHubConfiguratorCapsRoleSelectors();
    assertEq(selectors.length, 3);
    assertEq(selectors[0], IHubConfigurator.updateSpokeAddCap.selector);
    assertEq(selectors[1], IHubConfigurator.updateSpokeDrawCap.selector);
    assertEq(selectors[2], IHubConfigurator.updateSpokeCaps.selector);
  }

  function test_getHubConfiguratorDeactivateRoleSelectors() public view {
    bytes4[] memory selectors = wrapper.getHubConfiguratorDeactivateRoleSelectors();
    assertEq(selectors.length, 3);
    assertEq(selectors[0], IHubConfigurator.deactivateAsset.selector);
    assertEq(selectors[1], IHubConfigurator.updateSpokeActive.selector);
    assertEq(selectors[2], IHubConfigurator.deactivateSpoke.selector);
  }

  function test_canCall_hubConfiguratorAllRoles() public {
    _grantAdminToWrapper(address(wrapper));
    wrapper.grantHubConfiguratorAllRoles({accessManager: accessManager, admin: admin});
    wrapper.setupHubConfiguratorAllRoles({
      accessManager: accessManager,
      hubConfigurator: hubConfigurator
    });

    (, bytes4[][] memory selectors) = RoleSelectors.hubConfiguratorRoles();
    for (uint256 i; i < selectors.length; i++) {
      _assertCanCall(hubConfigurator, selectors[i]);
    }
  }
}
