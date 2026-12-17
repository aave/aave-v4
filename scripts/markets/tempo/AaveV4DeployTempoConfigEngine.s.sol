// SPDX-License-Identifier: LicenseRef-BUSL
pragma solidity ^0.8.0;

import {AaveV4TempoRunBase} from 'scripts/markets/tempo/AaveV4TempoRunBase.sol';
import {AaveV4TempoConfigInputs} from 'scripts/markets/tempo/libraries/AaveV4TempoConfigInputs.sol';
import {MetadataLogger} from 'src/deployments/utils/MetadataLogger.sol';
import {Create2Utils} from 'src/deployments/utils/libraries/Create2Utils.sol';

/// @title AaveV4DeployTempoConfigEngine
/// @author Aave Labs
/// @notice Deploys the `AaveV4ConfigEngine` and its five libraries at the addresses they have on Ethereum,
///         Avalanche, Base and Arc, listed in scripts/markets/tempo/config/config.json.
/// @dev Those addresses follow from the CREATE2 factory, the salt and the creation code, and the creation code
///      of the engine and of `HubEngine` holds the address of the libraries they are linked to. The build must
///      therefore link the five libraries at the listed addresses, which `FOUNDRY_LIBRARIES` does in the
///      Makefile: any other build yields other addresses, and the run stops before its first transaction.
contract AaveV4DeployTempoConfigEngine is AaveV4TempoRunBase {
  string internal constant REPORT_NAME = 'tempo-config-engine';

  error UnexpectedAddress(string name, address predicted, address expected);
  error AlreadyDeployed();
  error UnexpectedCodeHash(string name, bytes32 codeHash, bytes32 expected);

  function run() external {
    AaveV4TempoConfigInputs.EngineContract[] memory contracts = AaveV4TempoConfigInputs
      .readEngineContracts();
    bytes32 salt = AaveV4TempoConfigInputs.readEngineSalt();
    MetadataLogger logger = _startRun(AaveV4TempoConfigInputs.readDeployer());

    bytes[] memory creationCodes = new bytes[](contracts.length);
    uint256 missing;
    _appendSummary('Tempo config engine: five libraries, then the engine linked to them');
    for (uint256 i; i < contracts.length; ++i) {
      creationCodes[i] = vm.getCode(contracts[i].artifact);
      address predicted = Create2Utils.computeCreate2Address(salt, creationCodes[i]);
      require(
        predicted == contracts[i].addr,
        UnexpectedAddress(contracts[i].name, predicted, contracts[i].addr)
      );
      // a contract that is already there counts as deployed when it holds the expected code
      if (predicted.code.length > 0) {
        _requireCodeHash(contracts[i]);
        _appendSummary(string.concat('  ', contracts[i].name, ': already deployed'));
      } else {
        ++missing;
        _appendSummary(string.concat('  ', contracts[i].name, ': ', vm.toString(predicted)));
      }
    }
    require(missing > 0, AlreadyDeployed());
    _confirm();

    for (uint256 i; i < contracts.length; ++i) {
      if (contracts[i].addr.code.length == 0) {
        Create2Utils.create2Deploy(salt, creationCodes[i]);
        _requireCodeHash(contracts[i]);
      }
    }
    vm.stopBroadcast();

    for (uint256 i; i < contracts.length; ++i) {
      logger.write(contracts[i].name, contracts[i].addr);
    }
    _finishRun(logger, REPORT_NAME);
  }

  function _requireCodeHash(AaveV4TempoConfigInputs.EngineContract memory c) internal view {
    require(c.addr.codehash == c.codeHash, UnexpectedCodeHash(c.name, c.addr.codehash, c.codeHash));
  }
}
