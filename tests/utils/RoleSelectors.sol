// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {Roles} from 'src/deployments/utils/libraries/Roles.sol';

/// @dev Every role of a domain with the selectors `Roles` maps to it, in role ID order.
library RoleSelectors {
  function hubConfiguratorRoles()
    internal
    pure
    returns (uint64[] memory roles, bytes4[][] memory selectors)
  {
    roles = new uint64[](8);
    selectors = new bytes4[][](8);
    roles[0] = Roles.HUB_CONFIGURATOR_DOMAIN_ADMIN_ROLE;
    selectors[0] = Roles.getHubConfiguratorDomainAdminRoleSelectors();
    roles[1] = Roles.HUB_CONFIGURATOR_LISTING_ROLE;
    selectors[1] = Roles.getHubConfiguratorListingRoleSelectors();
    roles[2] = Roles.HUB_CONFIGURATOR_HALT_ROLE;
    selectors[2] = Roles.getHubConfiguratorHaltRoleSelectors();
    roles[3] = Roles.HUB_CONFIGURATOR_CAPS_BRAKE_ROLE;
    selectors[3] = Roles.getHubConfiguratorCapsBrakeRoleSelectors();
    roles[4] = Roles.HUB_CONFIGURATOR_RELEASE_ROLE;
    selectors[4] = Roles.getHubConfiguratorReleaseRoleSelectors();
    roles[5] = Roles.HUB_CONFIGURATOR_RATES_ROLE;
    selectors[5] = Roles.getHubConfiguratorRatesRoleSelectors();
    roles[6] = Roles.HUB_CONFIGURATOR_CAPS_ROLE;
    selectors[6] = Roles.getHubConfiguratorCapsRoleSelectors();
    roles[7] = Roles.HUB_CONFIGURATOR_ACTIVE_FLAG_ROLE;
    selectors[7] = Roles.getHubConfiguratorActiveFlagRoleSelectors();
  }

  function spokeConfiguratorRoles()
    internal
    pure
    returns (uint64[] memory roles, bytes4[][] memory selectors)
  {
    roles = new uint64[](12);
    selectors = new bytes4[][](12);
    roles[0] = Roles.SPOKE_CONFIGURATOR_DOMAIN_ADMIN_ROLE;
    selectors[0] = Roles.getSpokeConfiguratorDomainAdminRoleSelectors();
    roles[1] = Roles.SPOKE_CONFIGURATOR_EMERGENCY_STEWARD_ROLE;
    selectors[1] = Roles.getSpokeConfiguratorEmergencyStewardRoleSelectors();
    roles[2] = Roles.SPOKE_CONFIGURATOR_PAUSE_ROLE;
    selectors[2] = Roles.getSpokeConfiguratorPauseRoleSelectors();
    roles[3] = Roles.SPOKE_CONFIGURATOR_FREEZE_ROLE;
    selectors[3] = Roles.getSpokeConfiguratorFreezeRoleSelectors();
    roles[4] = Roles.SPOKE_CONFIGURATOR_RELEASE_ROLE;
    selectors[4] = Roles.getSpokeConfiguratorReleaseRoleSelectors();
    roles[5] = Roles.SPOKE_CONFIGURATOR_COLLATERAL_ROLE;
    selectors[5] = Roles.getSpokeConfiguratorCollateralRoleSelectors();
    roles[6] = Roles.SPOKE_CONFIGURATOR_LIQUIDATION_ROLE;
    selectors[6] = Roles.getSpokeConfiguratorLiquidationRoleSelectors();
    roles[7] = Roles.SPOKE_CONFIGURATOR_LISTING_ROLE;
    selectors[7] = Roles.getSpokeConfiguratorListingRoleSelectors();
    roles[8] = Roles.SPOKE_CONFIGURATOR_POSITION_MANAGER_BRAKE_ROLE;
    selectors[8] = Roles.getSpokeConfiguratorPositionManagerBrakeRoleSelectors();
    roles[9] = Roles.SPOKE_CONFIGURATOR_RESERVE_SETTERS_ROLE;
    selectors[9] = Roles.getSpokeConfiguratorReserveSettersRoleSelectors();
    roles[10] = Roles.SPOKE_CONFIGURATOR_COLLATERAL_FACTOR_ROLE;
    selectors[10] = Roles.getSpokeConfiguratorCollateralFactorRoleSelectors();
    roles[11] = Roles.SPOKE_CONFIGURATOR_PAUSE_FLAG_ROLE;
    selectors[11] = Roles.getSpokeConfiguratorPauseFlagRoleSelectors();
  }

  function emergencyStewardRoles()
    internal
    pure
    returns (uint64[] memory roles, bytes4[][] memory selectors)
  {
    roles = new uint64[](4);
    selectors = new bytes4[][](4);
    roles[0] = Roles.EMERGENCY_STEWARD_DOMAIN_ADMIN_ROLE;
    selectors[0] = new bytes4[](0);
    roles[1] = Roles.EMERGENCY_STEWARD_PAUSE_ROLE;
    selectors[1] = Roles.getEmergencyStewardPauseRoleSelectors();
    roles[2] = Roles.EMERGENCY_STEWARD_FREEZE_ROLE;
    selectors[2] = Roles.getEmergencyStewardFreezeRoleSelectors();
    roles[3] = Roles.EMERGENCY_STEWARD_RELEASE_ROLE;
    selectors[3] = Roles.getEmergencyStewardReleaseRoleSelectors();
  }
}
