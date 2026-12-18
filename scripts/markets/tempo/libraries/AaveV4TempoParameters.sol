// SPDX-License-Identifier: LicenseRef-BUSL
pragma solidity ^0.8.0;

import {ISpoke} from 'src/spoke/interfaces/ISpoke.sol';

/// @title AaveV4TempoParameters Library
/// @author Aave Labs
/// @notice The launch parameters of the Tempo market that are not per asset. The per-asset ones are in
///         scripts/markets/tempo/config/config.json.
library AaveV4TempoParameters {
  /// @dev In WAD.
  uint128 internal constant TARGET_HEALTH_FACTOR = 1.24e18;
  /// @dev In WAD.
  uint64 internal constant HEALTH_FACTOR_FOR_MAX_BONUS = 0.90e18;
  /// @dev In BPS.
  uint16 internal constant LIQUIDATION_BONUS_FACTOR = 90_00;

  uint24 internal constant COLLATERAL_RISK = 0;

  uint40 internal constant TOKENIZATION_DRAW_CAP = 0;
  uint24 internal constant TOKENIZATION_RISK_PREMIUM_THRESHOLD = 0;

  /// @dev As it appears in the share token names. The Hub label of the deploy inputs is `core`.
  string internal constant HUB_NAME = 'Core';

  function liquidationConfig() internal pure returns (ISpoke.LiquidationConfig memory) {
    return
      ISpoke.LiquidationConfig({
        targetHealthFactor: TARGET_HEALTH_FACTOR,
        healthFactorForMaxBonus: HEALTH_FACTOR_FOR_MAX_BONUS,
        liquidationBonusFactor: LIQUIDATION_BONUS_FACTOR
      });
  }

  function tokenizationShareName(string memory assetSymbol) internal pure returns (string memory) {
    return string.concat('Wrapped Aave ', HUB_NAME, ' ', assetSymbol);
  }

  function tokenizationShareSymbol(
    string memory assetSymbol
  ) internal pure returns (string memory) {
    return string.concat('wa', HUB_NAME, assetSymbol);
  }

  /// @dev The derivation the Arc and Base markets used.
  function tokenizationSalt(address hub, address underlying) internal pure returns (bytes32) {
    return keccak256(abi.encode(hub, underlying, 'tokenizationSpoke'));
  }
}
