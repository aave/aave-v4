// SPDX-License-Identifier: LicenseRef-BUSL
pragma solidity ^0.8.0;

import {AaveV4TempoRunBase} from 'scripts/markets/tempo/AaveV4TempoRunBase.sol';
import {AaveV4TempoConfigInputs} from 'scripts/markets/tempo/libraries/AaveV4TempoConfigInputs.sol';
import {AaveV4TempoHandover} from 'scripts/markets/tempo/libraries/AaveV4TempoHandover.sol';
import {AaveV4TempoVerification} from 'scripts/markets/tempo/libraries/AaveV4TempoVerification.sol';
import {IAccessManager} from 'src/dependencies/openzeppelin/IAccessManager.sol';
import {Ownable} from 'src/dependencies/openzeppelin/Ownable.sol';
import {MetadataLogger} from 'src/deployments/utils/MetadataLogger.sol';
import {Roles} from 'src/deployments/utils/libraries/Roles.sol';
import {IHub} from 'src/hub/interfaces/IHub.sol';
import {IMulticall} from 'src/interfaces/IMulticall.sol';

/// @title AaveV4RelinquishTempo
/// @author Aave Labs
/// @notice Hands the configured and halted Tempo market over to the Security Council and its executor, and
///         leaves the deployer with no role and no ProxyAdmin.
/// @dev The TreasurySpoke, the SignatureGateway and the three position managers are `Ownable2Step`: the deployer
///      stays their owner, with the Security Council as pending owner, until the Security Council accepts in
///      its first transaction. The roles change in one transaction, so the handover of the AccessManager
///      either happens in full or not at all.
contract AaveV4RelinquishTempo is AaveV4TempoRunBase {
  error DeployerNotAdmin(address deployer);
  error AssetsNotListed(uint256 assetCount, uint256 expected);

  function run() external {
    AaveV4TempoConfigInputs.Market memory m = AaveV4TempoConfigInputs.readMarket();
    MetadataLogger logger = _startRun(m.deployer);

    AaveV4TempoVerification.verifyDeployment(m, AaveV4TempoVerification.Stage.DeployRun4);
    (bool isAdmin, ) = IAccessManager(m.core.run1.accessManager).hasRole(
      Roles.ACCESS_MANAGER_ADMIN_ROLE,
      m.deployer
    );
    require(isAdmin, DeployerNotAdmin(m.deployer));
    uint256 assetCount = IHub(m.core.run2.hub).getAssetCount();
    require(assetCount == m.assets.length, AssetsNotListed(assetCount, m.assets.length));
    AaveV4TempoHandover.requireHalted(m);
    AaveV4TempoVerification.verify(m, AaveV4TempoVerification.Stage.Configured, address(0));

    address[] memory proxyAdmins = AaveV4TempoHandover.proxyAdmins(m);
    (string[5] memory names, address[5] memory ownables) = AaveV4TempoVerification.twoStepOwnables(
      m
    );
    _appendSummary('Tempo relinquish: the deployer hands the market over and keeps nothing');
    _appendSummary(string.concat('  Security Council: ', vm.toString(m.securityCouncil)));
    _appendSummary(
      string.concat('  Security Council Executor: ', vm.toString(m.securityCouncilExecutor))
    );
    _appendSummary(
      string.concat('  ProxyAdmins to the Security Council: ', vm.toString(proxyAdmins.length))
    );
    for (uint256 i; i < ownables.length; ++i) {
      _appendSummary(string.concat('  awaits acceptOwnership(): ', names[i]));
    }
    _confirm();

    for (uint256 i; i < proxyAdmins.length; ++i) {
      Ownable(proxyAdmins[i]).transferOwnership(m.securityCouncil);
    }
    for (uint256 i; i < ownables.length; ++i) {
      Ownable(ownables[i]).transferOwnership(m.securityCouncil);
    }
    IMulticall(m.core.run1.accessManager).multicall(AaveV4TempoHandover.roleCalls(m));
    vm.stopBroadcast();

    AaveV4TempoVerification.verify(m, AaveV4TempoVerification.Stage.Relinquished, address(0));

    logger.write('securityCouncil', m.securityCouncil);
    logger.write('securityCouncilExecutor', m.securityCouncilExecutor);
    _finishRun(logger, 'tempo-relinquish');
  }
}
