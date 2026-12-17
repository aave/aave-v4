// SPDX-License-Identifier: LicenseRef-BUSL
pragma solidity ^0.8.0;

import {Vm} from 'forge-std/Vm.sol';
import {AaveV4TempoAddresses} from 'scripts/markets/tempo/libraries/AaveV4TempoAddresses.sol';
import {BatchReports} from 'src/deployments/libraries/BatchReports.sol';
import {OrchestrationReports} from 'src/deployments/libraries/OrchestrationReports.sol';
import {Logger} from 'src/deployments/utils/Logger.sol';
import {MetadataLogger} from 'src/deployments/utils/MetadataLogger.sol';
import {InputUtils} from 'src/deployments/utils/libraries/InputUtils.sol';

/// @title AaveV4TempoDeployReport Library
/// @author Aave Labs
/// @notice Writes the report of a run and checks the report of the run before it.
/// @dev A report lists everything deployed up to and including its run, in the layout of the single-run engine
///      report plus the addresses that report leaves out. A contract a later run creates is the zero address.
library AaveV4TempoDeployReport {
  Vm internal constant vm = Vm(address(uint160(uint256(keccak256('hevm cheat code')))));

  error ReportMismatch(string key, address reported, address expected);

  function write(
    MetadataLogger logger,
    AaveV4TempoAddresses.Addresses memory predicted,
    InputUtils.FullDeployInputs memory inputs,
    address deployer,
    uint8 run
  ) internal {
    AaveV4TempoAddresses.Addresses memory deployed = deployedThrough(predicted, run);

    logger.writeJsonReportMarket(fullReport(deployed, inputs));
    logger.write('run', run);
    logger.write('deployer', deployer);
    logger.write('treasurySpokeImplementation', deployed.run1.treasurySpokeImplementation);
    logger.write('treasurySpokeProxyAdmin', deployed.run1.treasurySpokeProxyAdmin);
    _writeLabelled({
      logger: logger,
      group: 'aaveOracleBatch',
      label: inputs.spokeLabels[0],
      value: deployed.run1.aaveOracleBatch
    });
    _writeLabelled({
      logger: logger,
      group: 'hubProxyAdmin',
      label: inputs.hubLabels[0],
      value: deployed.run2.hubProxyAdmin
    });
    _writeLabelled({
      logger: logger,
      group: 'spokeProxyAdmin',
      label: inputs.spokeLabels[0],
      value: deployed.run3.spokeProxyAdmin
    });
  }

  /// @dev Reverts unless `json`, the report of `run`, lists exactly what `run` and the runs before it create.
  function requireMatches(
    string memory json,
    AaveV4TempoAddresses.Entry[] memory entries,
    uint8 run
  ) internal view {
    for (uint256 i; i < entries.length; ++i) {
      address reported = vm.keyExistsJson(json, entries[i].key)
        ? vm.parseJsonAddress(json, entries[i].key)
        : address(0);
      address expected = entries[i].run <= run ? entries[i].addr : address(0);
      require(reported == expected, ReportMismatch(entries[i].key, reported, expected));
    }
  }

  function deployedThrough(
    AaveV4TempoAddresses.Addresses memory predicted,
    uint8 run
  ) internal pure returns (AaveV4TempoAddresses.Addresses memory deployed) {
    deployed.run1 = predicted.run1;
    if (run >= 2) {
      deployed.run2 = predicted.run2;
    }
    if (run >= 3) {
      deployed.run3 = predicted.run3;
    }
  }

  function fullReport(
    AaveV4TempoAddresses.Addresses memory a,
    InputUtils.FullDeployInputs memory inputs
  ) internal pure returns (OrchestrationReports.FullDeploymentReport memory report) {
    report.salt = inputs.salt;
    report.authorityBatchReport.accessManager = a.run1.accessManager;
    report.hubConfiguratorBatchReport.hubConfigurator = a.run1.hubConfigurator;
    report.spokeConfiguratorBatchReport.spokeConfigurator = a.run1.spokeConfigurator;
    report.treasurySpokeBatchReport.treasurySpoke = a.run1.treasurySpoke;

    report.hubDeploymentReports = new OrchestrationReports.HubDeploymentReport[](1);
    report.hubDeploymentReports[0] = OrchestrationReports.HubDeploymentReport({
      label: inputs.hubLabels[0],
      report: BatchReports.HubProxyBatchReport({
        hubProxy: a.run2.hub,
        hubImplementation: a.run1.hubImplementation,
        irStrategy: a.run2.irStrategy
      })
    });

    report.spokeDeploymentReports = new OrchestrationReports.SpokeDeploymentReport[](1);
    report.spokeDeploymentReports[0] = OrchestrationReports.SpokeDeploymentReport({
      label: inputs.spokeLabels[0],
      report: BatchReports.SpokeProxyBatchReport({
        spokeProxy: a.run3.spoke,
        spokeImplementation: a.run2.spokeImplementation,
        aaveOracle: a.run1.aaveOracle
      })
    });

    report.gatewaysBatchReport.signatureGateway = a.run1.signatureGateway;
    report.giverTakerPositionManagerBatchReport = BatchReports
      .GiverTakerPositionManagerBatchReport({
        giverPositionManager: a.run1.giverPositionManager,
        takerPositionManager: a.run1.takerPositionManager
      });
    report.configPositionManagerBatchReport.configPositionManager = a.run1.configPositionManager;
  }

  function _writeLabelled(
    MetadataLogger logger,
    string memory group,
    string memory label,
    address value
  ) private {
    Logger.AddressEntry[] memory entries = new Logger.AddressEntry[](1);
    entries[0] = Logger.AddressEntry({label: label, value: value});
    logger.writeGroup(group, entries);
  }
}
