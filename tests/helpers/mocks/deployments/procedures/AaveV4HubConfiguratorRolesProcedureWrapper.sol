// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {AaveV4HubConfiguratorRolesProcedure} from 'src/deployments/procedures/roles/AaveV4HubConfiguratorRolesProcedure.sol';
import {Roles} from 'src/deployments/utils/libraries/Roles.sol';

contract AaveV4HubConfiguratorRolesProcedureWrapper {
  bool public IS_TEST = true;

  function grantHubConfiguratorAllRoles(address accessManager, address admin) external {
    AaveV4HubConfiguratorRolesProcedure.grantHubConfiguratorAllRoles(accessManager, admin);
  }

  function grantHubConfiguratorRole(address accessManager, uint64 role, address admin) external {
    AaveV4HubConfiguratorRolesProcedure.grantHubConfiguratorRole(accessManager, role, admin);
  }

  function setupHubConfiguratorAllRoles(address accessManager, address hubConfigurator) external {
    AaveV4HubConfiguratorRolesProcedure.setupHubConfiguratorAllRoles(
      accessManager,
      hubConfigurator
    );
  }

  function setupHubConfiguratorRole(
    address accessManager,
    address hubConfigurator,
    uint64 role,
    bytes4[] memory selectors
  ) external {
    AaveV4HubConfiguratorRolesProcedure.setupHubConfiguratorRole(
      accessManager,
      hubConfigurator,
      role,
      selectors
    );
  }

  function getHubConfiguratorDomainAdminRoleSelectors() external pure returns (bytes4[] memory) {
    return Roles.getHubConfiguratorDomainAdminRoleSelectors();
  }

  function getHubConfiguratorListingRoleSelectors() external pure returns (bytes4[] memory) {
    return Roles.getHubConfiguratorListingRoleSelectors();
  }

  function getHubConfiguratorHaltRoleSelectors() external pure returns (bytes4[] memory) {
    return Roles.getHubConfiguratorHaltRoleSelectors();
  }

  function getHubConfiguratorCapZeroRoleSelectors() external pure returns (bytes4[] memory) {
    return Roles.getHubConfiguratorCapZeroRoleSelectors();
  }

  function getHubConfiguratorHaltReleaseRoleSelectors() external pure returns (bytes4[] memory) {
    return Roles.getHubConfiguratorHaltReleaseRoleSelectors();
  }

  function getHubConfiguratorRatesRoleSelectors() external pure returns (bytes4[] memory) {
    return Roles.getHubConfiguratorRatesRoleSelectors();
  }

  function getHubConfiguratorCapsRoleSelectors() external pure returns (bytes4[] memory) {
    return Roles.getHubConfiguratorCapsRoleSelectors();
  }

  function getHubConfiguratorDeactivateRoleSelectors() external pure returns (bytes4[] memory) {
    return Roles.getHubConfiguratorDeactivateRoleSelectors();
  }
}
