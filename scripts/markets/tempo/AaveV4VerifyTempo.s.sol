// SPDX-License-Identifier: LicenseRef-BUSL
pragma solidity ^0.8.0;

import {Script} from 'forge-std/Script.sol';
import {console2 as console} from 'forge-std/console2.sol';
import {AaveV4TempoAddresses} from 'scripts/markets/tempo/libraries/AaveV4TempoAddresses.sol';
import {AaveV4TempoConfigInputs} from 'scripts/markets/tempo/libraries/AaveV4TempoConfigInputs.sol';
import {AaveV4TempoVerification} from 'scripts/markets/tempo/libraries/AaveV4TempoVerification.sol';

/// @title AaveV4VerifyTempo
/// @author Aave Labs
/// @notice Asserts the state of the Tempo market after each step of its rollout, one function per step. Every
///         function is `view`, so none can broadcast: it returns having found no difference, or reverts on the
///         first one.
contract AaveV4VerifyTempo is Script {
  error UnknownDeployRun(uint8 runId);

  function afterDeployRun(uint8 runId) external view {
    require(runId >= 1 && runId <= 4, UnknownDeployRun(runId));
    _verify(AaveV4TempoVerification.Stage(runId - 1), address(0));
  }

  function afterConfigEngine() external view {
    AaveV4TempoVerification.verifyConfigEngine(AaveV4TempoConfigInputs.readEngineContracts());
    console.log('Tempo config engine verified');
  }

  function afterConfigureRun1() external view {
    _verify(AaveV4TempoVerification.Stage.ConfigureRun1, address(0));
  }

  function afterConfigure() external view {
    _verify(AaveV4TempoVerification.Stage.Configured, address(0));
  }

  function afterRelinquish() external view {
    _verify(AaveV4TempoVerification.Stage.Relinquished, address(0));
  }

  function afterSafeRound1() external view {
    _verify(AaveV4TempoVerification.Stage.SafeRound1, address(0));
  }

  function afterActivation(address riskSteward) external view {
    _verify(AaveV4TempoVerification.Stage.Activated, riskSteward);
  }

  /// @notice Prints every contract of the market with its code hash, for the bytecode comparison.
  function codeHashes() external view {
    AaveV4TempoConfigInputs.Market memory m = AaveV4TempoConfigInputs.readMarket();
    AaveV4TempoAddresses.Entry[] memory entries = AaveV4TempoAddresses.entries(
      m.core,
      AaveV4TempoConfigInputs.readDeployInputs()
    );
    for (uint256 i; i < entries.length; ++i) {
      _logCodeHash(entries[i].name, entries[i].addr);
    }

    for (uint256 i; i < m.assets.length; ++i) {
      string memory symbol = m.assets[i].symbol;
      _logCodeHash(string.concat(symbol, ' price source'), m.assets[i].priceSource);
      if (m.assets[i].tokenize) {
        AaveV4TempoConfigInputs.TokenizationSpoke memory t = AaveV4TempoConfigInputs
          .tokenizationSpoke(m, m.assets[i]);
        _logCodeHash(string.concat(symbol, ' TokenizationSpoke implementation'), t.implementation);
        _logCodeHash(string.concat(symbol, ' TokenizationSpoke'), t.proxy);
        _logCodeHash(string.concat(symbol, ' TokenizationSpoke ProxyAdmin'), t.proxyAdmin);
      }
    }

    AaveV4TempoConfigInputs.EngineContract[] memory engine = AaveV4TempoConfigInputs
      .readEngineContracts();
    for (uint256 i; i < engine.length; ++i) {
      _logCodeHash(engine[i].name, engine[i].addr);
    }
  }

  function _verify(AaveV4TempoVerification.Stage stage, address riskSteward) private view {
    AaveV4TempoVerification.verify(AaveV4TempoConfigInputs.readMarket(), stage, riskSteward);
    console.log('Tempo market verified at stage %s', uint256(stage));
  }

  function _logCodeHash(string memory name, address target) private view {
    console.log(
      string.concat(
        name,
        ': ',
        vm.toString(target),
        ' ',
        target.code.length > 0 ? vm.toString(target.codehash) : 'not deployed'
      )
    );
  }
}
