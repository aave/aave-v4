// SPDX-License-Identifier: LicenseRef-BUSL
pragma solidity ^0.8.0;

import {Script} from 'forge-std/Script.sol';
import {AaveV4TempoConfigInputs} from 'scripts/markets/tempo/libraries/AaveV4TempoConfigInputs.sol';
import {AaveV4TempoSafeBatch} from 'scripts/markets/tempo/libraries/AaveV4TempoSafeBatch.sol';

/// @title AaveV4TempoSafeRound1
/// @author Aave Labs
/// @notice Writes the Security Council's first transaction as a Safe Transaction Builder file. `make
///         tempo-safe-round1` copies it to scripts/markets/tempo/docs/safe-1-setup.json.
contract AaveV4TempoSafeRound1 is Script {
  string internal constant OUTPUT_PATH = 'output/reports/deployments/4217-tempo-safe-1-setup.json';

  function run() external {
    vm.writeFile(
      OUTPUT_PATH,
      AaveV4TempoSafeBatch.round1Json(AaveV4TempoConfigInputs.readMarket())
    );
  }
}
