// SPDX-License-Identifier: LicenseRef-BUSL
pragma solidity 0.8.28;

/// @title SpokeConfiguratorStorage
/// @author Aave Labs
/// @notice Storage layout for the SpokeConfigurator contract.
/// @dev This contract defines all storage variables used by SpokeConfigurator.
abstract contract SpokeConfiguratorStorage {
  /// @dev Dynamic config key saved the last time the collateral factor went to zero, packed with the levers holding
  /// the collateral factor at zero as a `BulkLeversMap` bitmap.
  struct SavedCollateralFactor {
    uint32 dynamicConfigKey;
    uint8 levers;
  }

  /// @dev Map of Spoke addresses and reserve identifiers to the saved collateral factor.
  mapping(address spoke => mapping(uint256 reserveId => SavedCollateralFactor))
    internal _savedCollateralFactor;

  /// @dev Map of Spoke addresses and reserve identifiers to the bulk levers holding the frozen flag, as a
  /// `BulkLeversMap` bitmap.
  mapping(address spoke => mapping(uint256 reserveId => uint8 bulkLevers))
    internal _frozenByBulkLevers;

  /// @dev Map of Spoke addresses and reserve identifiers to the bulk levers holding the paused flag, as a
  /// `BulkLeversMap` bitmap.
  mapping(address spoke => mapping(uint256 reserveId => uint8 bulkLevers))
    internal _pausedByBulkLevers;

  /// @dev Reserved storage space to allow for future layout updates.
  uint256[50] private __gap;
}
