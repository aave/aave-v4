// SPDX-License-Identifier: LicenseRef-BUSL
pragma solidity ^0.8.0;

import {IAccessManager} from 'src/dependencies/openzeppelin/IAccessManager.sol';
import {Roles} from 'src/deployments/utils/libraries/Roles.sol';

/// @title AaveV4EmergencyStewardRolesProcedure Library
/// @author Aave Labs
/// @notice Procedures for setting up EmergencySteward roles on the AccessManager.
library AaveV4EmergencyStewardRolesProcedure {
  /// @notice Maps the EmergencySteward selectors to the SpokeConfigurator pause, freeze and release roles.
  /// @param accessManager The address of the AccessManager contract.
  /// @param emergencySteward The address of the EmergencySteward contract.
  function setupEmergencyStewardAllRoles(address accessManager, address emergencySteward) internal {
    setupEmergencyStewardRole(
      accessManager,
      emergencySteward,
      Roles.SPOKE_CONFIGURATOR_PAUSE_ROLE,
      Roles.getEmergencyStewardPauseRoleSelectors()
    );
    setupEmergencyStewardRole(
      accessManager,
      emergencySteward,
      Roles.SPOKE_CONFIGURATOR_FREEZE_ROLE,
      Roles.getEmergencyStewardFreezeRoleSelectors()
    );
    setupEmergencyStewardRole(
      accessManager,
      emergencySteward,
      Roles.SPOKE_CONFIGURATOR_RELEASE_ROLE,
      Roles.getEmergencyStewardReleaseRoleSelectors()
    );
  }

  /// @notice Sets up a specific EmergencySteward role by assigning function selectors to the target.
  /// @param accessManager The address of the AccessManager contract.
  /// @param emergencySteward The address of the EmergencySteward contract.
  /// @param role The role identifier to associate with the selectors.
  /// @param selectors The function selectors to assign to the role.
  function setupEmergencyStewardRole(
    address accessManager,
    address emergencySteward,
    uint64 role,
    bytes4[] memory selectors
  ) internal {
    require(accessManager != address(0), 'invalid access manager');
    require(emergencySteward != address(0), 'invalid emergency steward');
    IAccessManager(accessManager).setTargetFunctionRole(emergencySteward, selectors, role);
  }
}
