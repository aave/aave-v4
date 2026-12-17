// SPDX-License-Identifier: LicenseRef-BUSL
pragma solidity ^0.8.0;

import {Script} from 'forge-std/Script.sol';
import {VmSafe} from 'forge-std/Vm.sol';
import {MetadataLogger} from 'src/deployments/utils/MetadataLogger.sol';

/// @title AaveV4TempoRunBase
/// @author Aave Labs
/// @notice What every Tempo run after the deployment shares: the chain and signer checks, the confirmation
///         prompt and the run report.
/// @dev On Tempo forge takes each gas limit from `eth_estimateGas` against the live chain. A run therefore holds
///      no transaction that calls code, or reads storage, an earlier transaction of the same run created or wrote.
abstract contract AaveV4TempoRunBase is Script {
  string internal constant OUTPUT_DIR = 'output/reports/deployments/';
  uint256 internal constant TEMPO_CHAIN_ID = 4217;

  error UnexpectedChainId(uint256 chainId);
  error UnexpectedBroadcaster(address broadcaster, address expected);
  error NotConfirmed();

  string internal _summary;

  /// @dev The logger is created first: created while broadcasting, it would be a transaction of the run.
  function _startRun(address deployer) internal returns (MetadataLogger logger) {
    require(block.chainid == TEMPO_CHAIN_ID, UnexpectedChainId(block.chainid));
    vm.createDir(_reportDir(), true);
    logger = new MetadataLogger(_reportDir());

    vm.startBroadcast();
    (, address broadcaster, ) = vm.readCallers();
    require(broadcaster == deployer, UnexpectedBroadcaster(broadcaster, deployer));
  }

  function _finishRun(MetadataLogger logger, string memory reportName) internal {
    logger.log(_summary);
    // a simulated run must not leave a report that reads as the record of a broadcast one
    logger.save({
      fileName: vm.isContext(VmSafe.ForgeContext.ScriptDryRun)
        ? string.concat(reportName, '-dry-run')
        : reportName,
      withTimestamp: false
    });
  }

  function _appendSummary(string memory line) internal {
    _summary = string.concat(_summary, line, '\n');
  }

  /// @dev Called once every check of the run has passed, before its first transaction.
  function _confirm() internal virtual {
    string memory answer = vm.prompt(string.concat(_summary, "\nenter 'y' to continue"));
    require(keccak256(bytes(answer)) == keccak256('y'), NotConfirmed());
  }

  function _reportDir() internal view virtual returns (string memory) {
    return OUTPUT_DIR;
  }
}
