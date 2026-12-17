// SPDX-License-Identifier: LicenseRef-BUSL
pragma solidity ^0.8.0;

import {AaveV4TempoConfigInputs} from 'scripts/markets/tempo/libraries/AaveV4TempoConfigInputs.sol';
import {AaveV4TempoVerification} from 'scripts/markets/tempo/libraries/AaveV4TempoVerification.sol';
import {IAccessManager} from 'src/dependencies/openzeppelin/IAccessManager.sol';
import {Roles} from 'src/deployments/utils/libraries/Roles.sol';
import {IHub} from 'src/hub/interfaces/IHub.sol';

/// @title AaveV4TempoHandover Library
/// @author Aave Labs
/// @notice Builds the relinquish run of the Tempo market: what moves from the deployer to the Security Council
///         and its executor.
library AaveV4TempoHandover {
  error NotHalted(uint256 assetId, address spoke);

  /// @dev The handover moves control of a market nobody can use yet.
  function requireHalted(AaveV4TempoConfigInputs.Market memory m) internal view {
    IHub hub = IHub(m.core.run2.hub);
    uint256 assetCount = hub.getAssetCount();
    for (uint256 assetId; assetId < assetCount; ++assetId) {
      uint256 spokeCount = hub.getSpokeCount(assetId);
      for (uint256 i; i < spokeCount; ++i) {
        address spoke = hub.getSpokeAddress(assetId, i);
        require(hub.getSpokeConfig(assetId, spoke).halted, NotHalted(assetId, spoke));
      }
    }
  }

  /// @notice The ProxyAdmins, whose ownership moves in one step.
  function proxyAdmins(
    AaveV4TempoConfigInputs.Market memory m
  ) internal pure returns (address[] memory admins) {
    uint256 count = 3;
    for (uint256 i; i < m.assets.length; ++i) {
      if (m.assets[i].tokenize) {
        ++count;
      }
    }
    admins = new address[](count);
    admins[0] = m.core.run1.treasurySpokeProxyAdmin;
    admins[1] = m.core.run2.hubProxyAdmin;
    admins[2] = m.core.run3.spokeProxyAdmin;
    uint256 n = 3;
    for (uint256 i; i < m.assets.length; ++i) {
      if (m.assets[i].tokenize) {
        admins[n++] = AaveV4TempoConfigInputs.tokenizationSpoke(m, m.assets[i]).proxyAdmin;
      }
    }
  }

  /// @notice The role changes, as calls the deployer makes in one `AccessManager.multicall`.
  /// @dev The difference between the members each role has after configuration and after the handover, as
  ///      `AaveV4TempoVerification.expectedRoleMembers` lists them. The admin role comes last and the deployer's
  ///      own admin role last of all: from there on the deployer can change nothing.
  function roleCalls(
    AaveV4TempoConfigInputs.Market memory m
  ) internal pure returns (bytes[] memory calls) {
    uint64[9] memory labelled = AaveV4TempoVerification.labelledRoles();
    uint64[] memory roles = new uint64[](labelled.length + 1);
    for (uint256 i; i < labelled.length; ++i) {
      roles[i] = labelled[i];
    }
    roles[labelled.length] = Roles.ACCESS_MANAGER_ADMIN_ROLE;

    calls = new bytes[](0);
    for (uint256 i; i < roles.length; ++i) {
      address[] memory before = AaveV4TempoVerification.expectedRoleMembers({
        m: m,
        stage: AaveV4TempoVerification.Stage.Configured,
        riskSteward: address(0),
        role: roles[i]
      });
      address[] memory afterwards = AaveV4TempoVerification.expectedRoleMembers({
        m: m,
        stage: AaveV4TempoVerification.Stage.Relinquished,
        riskSteward: address(0),
        role: roles[i]
      });
      for (uint256 j; j < afterwards.length; ++j) {
        if (!_contains(before, afterwards[j])) {
          calls = _append(
            calls,
            abi.encodeCall(IAccessManager.grantRole, (roles[i], afterwards[j], 0))
          );
        }
      }
      for (uint256 j; j < before.length; ++j) {
        if (!_contains(afterwards, before[j])) {
          calls = _append(calls, abi.encodeCall(IAccessManager.revokeRole, (roles[i], before[j])));
        }
      }
    }
  }

  function _contains(address[] memory list, address account) private pure returns (bool) {
    for (uint256 i; i < list.length; ++i) {
      if (list[i] == account) {
        return true;
      }
    }
    return false;
  }

  function _append(
    bytes[] memory calls,
    bytes memory call
  ) private pure returns (bytes[] memory extended) {
    extended = new bytes[](calls.length + 1);
    for (uint256 i; i < calls.length; ++i) {
      extended[i] = calls[i];
    }
    extended[calls.length] = call;
  }
}
