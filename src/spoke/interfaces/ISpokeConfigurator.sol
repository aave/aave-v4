// SPDX-License-Identifier: LicenseRef-BUSL
pragma solidity ^0.8.0;

import {ISpoke} from 'src/spoke/interfaces/ISpoke.sol';

/// @title ISpokeConfigurator
/// @author Aave Labs
/// @notice Interface for the SpokeConfigurator.
interface ISpokeConfigurator {
  /// @notice The actions a bulk lever applies to each reserve.
  enum BulkLever {
    Pause,
    PauseAndZeroCF,
    Unpause,
    Freeze,
    Unfreeze,
    ZeroCF,
    RestoreCF,
    DisableBorrowing
  }

  /// @notice Data to restore the collateral factor of a reserve that levers hold at zero.
  /// @dev dynamicConfigKey The dynamic config key saved the last time the collateral factor went to zero.
  /// @dev levers The levers holding the collateral factor at zero, as a `BulkLeversMap` bitmap.
  struct SavedCollateralFactor {
    uint32 dynamicConfigKey;
    uint8 levers;
  }

  /// @notice Emitted when the price source of a reserve is updated.
  /// @param spoke The address of the Spoke.
  /// @param hub The address of the Hub.
  /// @param underlying The address of the underlying asset.
  /// @param reserveId The identifier of the reserve.
  /// @param oldPriceSource The previous price source.
  /// @param newPriceSource The new price source.
  event ReservePriceSourceUpdated(
    address indexed spoke,
    address indexed hub,
    address indexed underlying,
    uint256 reserveId,
    address oldPriceSource,
    address newPriceSource
  );

  /// @notice Emitted when the paused flag of a reserve is updated.
  /// @param spoke The address of the Spoke.
  /// @param hub The address of the Hub.
  /// @param underlying The address of the underlying asset.
  /// @param reserveId The identifier of the reserve.
  /// @param oldPaused The previous paused flag.
  /// @param newPaused The new paused flag.
  event ReservePausedUpdated(
    address indexed spoke,
    address indexed hub,
    address indexed underlying,
    uint256 reserveId,
    bool oldPaused,
    bool newPaused
  );

  /// @notice Emitted when the frozen flag of a reserve is updated.
  /// @param spoke The address of the Spoke.
  /// @param hub The address of the Hub.
  /// @param underlying The address of the underlying asset.
  /// @param reserveId The identifier of the reserve.
  /// @param oldFrozen The previous frozen flag.
  /// @param newFrozen The new frozen flag.
  event ReserveFrozenUpdated(
    address indexed spoke,
    address indexed hub,
    address indexed underlying,
    uint256 reserveId,
    bool oldFrozen,
    bool newFrozen
  );

  /// @notice Emitted when the borrowable flag of a reserve is updated.
  /// @param spoke The address of the Spoke.
  /// @param hub The address of the Hub.
  /// @param underlying The address of the underlying asset.
  /// @param reserveId The identifier of the reserve.
  /// @param oldBorrowable The previous borrowable flag.
  /// @param newBorrowable The new borrowable flag.
  event ReserveBorrowableUpdated(
    address indexed spoke,
    address indexed hub,
    address indexed underlying,
    uint256 reserveId,
    bool oldBorrowable,
    bool newBorrowable
  );

  /// @notice Emitted when the receiveSharesEnabled flag of a reserve is updated.
  /// @param spoke The address of the Spoke.
  /// @param hub The address of the Hub.
  /// @param underlying The address of the underlying asset.
  /// @param reserveId The identifier of the reserve.
  /// @param oldReceiveSharesEnabled The previous receiveSharesEnabled flag.
  /// @param newReceiveSharesEnabled The new receiveSharesEnabled flag.
  event ReserveReceiveSharesEnabledUpdated(
    address indexed spoke,
    address indexed hub,
    address indexed underlying,
    uint256 reserveId,
    bool oldReceiveSharesEnabled,
    bool newReceiveSharesEnabled
  );

  /// @notice Emitted when the collateral risk of a reserve is updated.
  /// @param spoke The address of the Spoke.
  /// @param hub The address of the Hub.
  /// @param underlying The address of the underlying asset.
  /// @param reserveId The identifier of the reserve.
  /// @param oldCollateralRisk The previous collateral risk.
  /// @param newCollateralRisk The new collateral risk.
  event ReserveCollateralRiskUpdated(
    address indexed spoke,
    address indexed hub,
    address indexed underlying,
    uint256 reserveId,
    uint256 oldCollateralRisk,
    uint256 newCollateralRisk
  );

  /// @notice Emitted when the liquidation target health factor of a Spoke is updated.
  /// @param spoke The address of the Spoke.
  /// @param oldTargetHealthFactor The previous target health factor.
  /// @param newTargetHealthFactor The new target health factor.
  event LiquidationTargetHealthFactorUpdated(
    address indexed spoke,
    uint256 oldTargetHealthFactor,
    uint256 newTargetHealthFactor
  );

  /// @notice Emitted when the health factor for max liquidation bonus of a Spoke is updated.
  /// @param spoke The address of the Spoke.
  /// @param oldHealthFactorForMaxBonus The previous health factor for max bonus.
  /// @param newHealthFactorForMaxBonus The new health factor for max bonus.
  event HealthFactorForMaxBonusUpdated(
    address indexed spoke,
    uint256 oldHealthFactorForMaxBonus,
    uint256 newHealthFactorForMaxBonus
  );

  /// @notice Emitted when the liquidation bonus factor of a Spoke is updated.
  /// @param spoke The address of the Spoke.
  /// @param oldLiquidationBonusFactor The previous liquidation bonus factor.
  /// @param newLiquidationBonusFactor The new liquidation bonus factor.
  event LiquidationBonusFactorUpdated(
    address indexed spoke,
    uint256 oldLiquidationBonusFactor,
    uint256 newLiquidationBonusFactor
  );

  /// @notice Emitted when the collateral factor of a reserve's dynamic config is added or updated.
  /// @dev On an addition `oldKey` is the previous latest key; on an update `oldKey` equals `newKey`.
  /// @param spoke The address of the Spoke.
  /// @param hub The address of the Hub.
  /// @param underlying The address of the underlying asset.
  /// @param reserveId The identifier of the reserve.
  /// @param oldKey The dynamic config key holding the previous value.
  /// @param newKey The dynamic config key holding the new value.
  /// @param oldCollateralFactor The previous collateral factor.
  /// @param newCollateralFactor The new collateral factor.
  event CollateralFactorUpdated(
    address indexed spoke,
    address indexed hub,
    address indexed underlying,
    uint256 reserveId,
    uint32 oldKey,
    uint32 newKey,
    uint256 oldCollateralFactor,
    uint256 newCollateralFactor
  );

  /// @notice Emitted when the max liquidation bonus of a reserve's dynamic config is added or updated.
  /// @dev On an addition `oldKey` is the previous latest key; on an update `oldKey` equals `newKey`.
  /// @param spoke The address of the Spoke.
  /// @param hub The address of the Hub.
  /// @param underlying The address of the underlying asset.
  /// @param reserveId The identifier of the reserve.
  /// @param oldKey The dynamic config key holding the previous value.
  /// @param newKey The dynamic config key holding the new value.
  /// @param oldMaxLiquidationBonus The previous max liquidation bonus.
  /// @param newMaxLiquidationBonus The new max liquidation bonus.
  event MaxLiquidationBonusUpdated(
    address indexed spoke,
    address indexed hub,
    address indexed underlying,
    uint256 reserveId,
    uint32 oldKey,
    uint32 newKey,
    uint256 oldMaxLiquidationBonus,
    uint256 newMaxLiquidationBonus
  );

  /// @notice Emitted when the liquidation fee of a reserve's dynamic config is added or updated.
  /// @dev On an addition `oldKey` is the previous latest key; on an update `oldKey` equals `newKey`.
  /// @param spoke The address of the Spoke.
  /// @param hub The address of the Hub.
  /// @param underlying The address of the underlying asset.
  /// @param reserveId The identifier of the reserve.
  /// @param oldKey The dynamic config key holding the previous value.
  /// @param newKey The dynamic config key holding the new value.
  /// @param oldLiquidationFee The previous liquidation fee.
  /// @param newLiquidationFee The new liquidation fee.
  event LiquidationFeeUpdated(
    address indexed spoke,
    address indexed hub,
    address indexed underlying,
    uint256 reserveId,
    uint32 oldKey,
    uint32 newKey,
    uint256 oldLiquidationFee,
    uint256 newLiquidationFee
  );

  /// @notice Emitted when the saved dynamic config key of a reserve is updated.
  /// @dev Emitted on any dynamic config addition that zeroes the collateral factor, whether or not a lever holds it.
  /// @param spoke The address of the Spoke.
  /// @param hub The address of the Hub.
  /// @param underlying The address of the underlying asset.
  /// @param reserveId The identifier of the reserve.
  /// @param oldSavedKey The previous saved dynamic config key.
  /// @param newSavedKey The new saved dynamic config key.
  event SavedDynamicConfigKeyUpdated(
    address indexed spoke,
    address indexed hub,
    address indexed underlying,
    uint256 reserveId,
    uint32 oldSavedKey,
    uint32 newSavedKey
  );

  /// @notice Emitted when the active flag of a Spoke's position manager is updated.
  /// @param spoke The address of the Spoke.
  /// @param positionManager The address of the position manager.
  /// @param oldActive The previous active flag.
  /// @param newActive The new active flag.
  event PositionManagerUpdated(
    address indexed spoke,
    address indexed positionManager,
    bool oldActive,
    bool newActive
  );

  /// @notice Emitted when an asset-wide lever skips a Spoke that rejects the change as unauthorized.
  /// @param spoke The address of the Spoke.
  /// @param hub The address of the Hub.
  /// @param underlying The address of the underlying asset.
  event SpokeSkipped(address indexed spoke, address indexed hub, address indexed underlying);

  /// @notice Thrown when an address parameter is the zero address.
  error InvalidAddress();

  /// @notice Thrown when freezing a reserve that is already frozen with a zero collateral factor, unless a bulk lever
  /// holds the frozen flag or only bulk levers hold the collateral factor at zero.
  error ReserveAlreadyFrozen();

  /// @notice Thrown when unfreezing a reserve that is not frozen.
  error ReserveNotFrozen();

  /// @notice Thrown when pausing a reserve that is already paused with a zero collateral factor.
  error ReserveAlreadyPaused();

  /// @notice Thrown when restoring the collateral factor of a frozen reserve.
  error CannotRestoreFrozenReserve();

  /// @notice Thrown when restoring the collateral factor of a paused reserve.
  error CannotRestorePausedReserve();

  /// @notice Thrown when zeroing a collateral factor that is already zero, unless only bulk levers hold it at zero.
  error CollateralFactorAlreadyZero();

  /// @notice Thrown when restoring the collateral factor of a reserve whose latest collateral factor is not zero.
  error CollateralFactorNotZero();

  /// @notice Thrown when restoring a collateral factor whose latest config is not the zero config a lever holds.
  error InvalidSavedCollateralFactor();

  /// @notice Updates the price source of a reserve.
  /// @dev The price source must implement IPriceFeed.
  /// @param spoke The address of the Spoke.
  /// @param hub The address of the Hub.
  /// @param underlying The address of the underlying asset.
  /// @param priceSource The new price source.
  function updateReservePriceSource(
    address spoke,
    address hub,
    address underlying,
    address priceSource
  ) external;

  /// @notice Updates the liquidation target health factor of a spoke.
  /// @param spoke The address of the Spoke.
  /// @param targetHealthFactor The new liquidation target health factor.
  function updateLiquidationTargetHealthFactor(address spoke, uint256 targetHealthFactor) external;

  /// @notice Updates the health factor for max liquidation bonus of a spoke.
  /// @param spoke The address of the Spoke.
  /// @param healthFactorForMaxBonus The new health factor for max liquidation bonus.
  function updateHealthFactorForMaxBonus(address spoke, uint256 healthFactorForMaxBonus) external;

  /// @notice Updates the liquidation bonus factor of a spoke.
  /// @param spoke The address of the Spoke.
  /// @param liquidationBonusFactor The new liquidation bonus factor.
  function updateLiquidationBonusFactor(address spoke, uint256 liquidationBonusFactor) external;

  /// @notice Updates the liquidation config of a spoke.
  /// @param spoke The address of the Spoke.
  /// @param liquidationConfig The new liquidation config.
  function updateLiquidationConfig(
    address spoke,
    ISpoke.LiquidationConfig calldata liquidationConfig
  ) external;

  /// @notice Adds a new reserve to a spoke.
  /// @dev The asset corresponding to the reserve must be already listed on the Hub.
  /// @dev The price source must implement IPriceFeed.
  /// @param spoke The address of the Spoke.
  /// @param hub The address of the Hub where the asset corresponding to the reserve is listed.
  /// @param underlying The address of the underlying asset.
  /// @param priceSource The address of the price source.
  /// @param config The configuration of the reserve.
  /// @param dynamicConfig The dynamic configuration of the reserve.
  /// @return reserveId The identifier of the reserve.
  function addReserve(
    address spoke,
    address hub,
    address underlying,
    address priceSource,
    ISpoke.ReserveConfig calldata config,
    ISpoke.DynamicReserveConfig calldata dynamicConfig
  ) external returns (uint256);

  /// @notice Updates the paused flag of a reserve.
  /// @dev Clears the bulk lever records of the paused flag.
  /// @param spoke The address of the Spoke.
  /// @param hub The address of the Hub.
  /// @param underlying The address of the underlying asset.
  /// @param paused The new paused flag.
  function updatePaused(address spoke, address hub, address underlying, bool paused) external;

  /// @notice Updates the frozen flag of a reserve.
  /// @dev Leaves the collateral factor unchanged; `freezeReserve` also zeroes it. Clears the bulk lever records of
  /// the frozen flag. If a lever already holds the collateral factor at zero, freezing also keeps bulk releases from
  /// restoring it.
  /// @param spoke The address of the Spoke.
  /// @param hub The address of the Hub.
  /// @param underlying The address of the underlying asset.
  /// @param frozen The new frozen flag.
  function updateFrozen(address spoke, address hub, address underlying, bool frozen) external;

  /// @notice Updates the borrowable flag of a reserve.
  /// @param spoke The address of the Spoke.
  /// @param hub The address of the Hub.
  /// @param underlying The address of the underlying asset.
  /// @param borrowable The new borrowable flag.
  function updateBorrowable(
    address spoke,
    address hub,
    address underlying,
    bool borrowable
  ) external;

  /// @notice Updates whether receiving shares on liquidation is enabled.
  /// @param spoke The address of the Spoke.
  /// @param hub The address of the Hub.
  /// @param underlying The address of the underlying asset.
  /// @param receiveSharesEnabled The new receiveSharesEnabled flag.
  function updateReceiveSharesEnabled(
    address spoke,
    address hub,
    address underlying,
    bool receiveSharesEnabled
  ) external;

  /// @notice Updates the collateral risk of a reserve.
  /// @param spoke The address of the Spoke.
  /// @param hub The address of the Hub.
  /// @param underlying The address of the underlying asset.
  /// @param collateralRisk The new collateral risk.
  function updateCollateralRisk(
    address spoke,
    address hub,
    address underlying,
    uint256 collateralRisk
  ) external;

  /// @notice Adds a dynamic config to a reserve, identical to the latest one but with the specified collateral factor.
  /// @dev Ends every lever hold on the collateral factor, so a zero set here can't be restored. A
  /// non-zero collateral factor applies even while the reserve is frozen.
  /// @param spoke The address of the Spoke.
  /// @param hub The address of the Hub.
  /// @param underlying The address of the underlying asset.
  /// @param collateralFactor The new collateral factor.
  /// @return The dynamicConfigKey of the added dynamic configuration.
  function addCollateralFactor(
    address spoke,
    address hub,
    address underlying,
    uint16 collateralFactor
  ) external returns (uint32);

  /// @notice Updates an existing collateral factor of a reserve at the specified key.
  /// @dev Applies even while the reserve is frozen. On the latest key, ends every lever hold on the collateral
  /// factor. On the saved key, it also changes what `restoreCollateralFactor` restores.
  /// @param spoke The address of the Spoke.
  /// @param hub The address of the Hub.
  /// @param underlying The address of the underlying asset.
  /// @param dynamicConfigKey The key of the dynamic config to update.
  /// @param collateralFactor The new collateral factor.
  function updateCollateralFactor(
    address spoke,
    address hub,
    address underlying,
    uint32 dynamicConfigKey,
    uint16 collateralFactor
  ) external;

  /// @notice Adds a dynamic config to a reserve, identical to the latest one but with the specified max liquidation bonus.
  /// @dev Ends every lever hold on the collateral factor, so a collateral factor a lever zeroed stays zero until set.
  /// @param spoke The address of the Spoke.
  /// @param hub The address of the Hub.
  /// @param underlying The address of the underlying asset.
  /// @param maxLiquidationBonus The new max liquidation bonus.
  /// @return The dynamicConfigKey of the added dynamic configuration.
  function addMaxLiquidationBonus(
    address spoke,
    address hub,
    address underlying,
    uint256 maxLiquidationBonus
  ) external returns (uint32);

  /// @notice Updates an existing liquidation bonus of a reserve at the specified key.
  /// @dev On the saved key, it also changes what `restoreCollateralFactor` restores. Reverts on a key with a zero
  /// collateral factor; use `addMaxLiquidationBonus` instead.
  /// @param spoke The address of the Spoke.
  /// @param hub The address of the Hub.
  /// @param underlying The address of the underlying asset.
  /// @param dynamicConfigKey The key of the dynamic config to update.
  /// @param maxLiquidationBonus The new liquidation bonus.
  function updateMaxLiquidationBonus(
    address spoke,
    address hub,
    address underlying,
    uint32 dynamicConfigKey,
    uint256 maxLiquidationBonus
  ) external;

  /// @notice Adds a dynamic config to a reserve, identical to the latest one but with the specified liquidation fee.
  /// @dev Ends every lever hold on the collateral factor, so a collateral factor a lever zeroed stays zero until set.
  /// @param spoke The address of the Spoke.
  /// @param hub The address of the Hub.
  /// @param underlying The address of the underlying asset.
  /// @param liquidationFee The new liquidation fee.
  /// @return The dynamicConfigKey of the added dynamic configuration.
  function addLiquidationFee(
    address spoke,
    address hub,
    address underlying,
    uint256 liquidationFee
  ) external returns (uint32);

  /// @notice Updates an existing liquidation fee of a reserve at the specified key.
  /// @dev On the saved key, it also changes what `restoreCollateralFactor` restores. Reverts on a key with a zero
  /// collateral factor; use `addLiquidationFee` instead.
  /// @param spoke The address of the Spoke.
  /// @param hub The address of the Hub.
  /// @param underlying The address of the underlying asset.
  /// @param dynamicConfigKey The key of the dynamic config to update.
  /// @param liquidationFee The new liquidation fee.
  function updateLiquidationFee(
    address spoke,
    address hub,
    address underlying,
    uint32 dynamicConfigKey,
    uint256 liquidationFee
  ) external;

  /// @notice Adds a dynamic config to a reserve.
  /// @dev Ends every lever hold on the collateral factor, so a zero set here can't be restored. A
  /// non-zero collateral factor applies even while the reserve is frozen.
  /// @param spoke The address of the Spoke.
  /// @param hub The address of the Hub.
  /// @param underlying The address of the underlying asset.
  /// @param dynamicConfig The new dynamic config.
  /// @return dynamicConfigKey The key of the added dynamic config.
  function addDynamicReserveConfig(
    address spoke,
    address hub,
    address underlying,
    ISpoke.DynamicReserveConfig calldata dynamicConfig
  ) external returns (uint32);

  /// @notice Updates the dynamic config of a reserve at the specified key.
  /// @dev Applies even while the reserve is frozen. On the latest key, ends every lever hold on the collateral
  /// factor. On the saved key, it also changes what `restoreCollateralFactor` restores.
  /// @param spoke The address of the Spoke.
  /// @param hub The address of the Hub.
  /// @param underlying The address of the underlying asset.
  /// @param dynamicConfigKey The key of the dynamic config to update.
  /// @param dynamicConfig The new dynamic config.
  function updateDynamicReserveConfig(
    address spoke,
    address hub,
    address underlying,
    uint32 dynamicConfigKey,
    ISpoke.DynamicReserveConfig calldata dynamicConfig
  ) external;

  /// @notice Pauses all reserves of a Spoke.
  /// @dev Records the reserves it pauses so `unpauseAllReserves` unpauses only those.
  /// @param spoke The address of the Spoke.
  function pauseAllReserves(address spoke) external;

  /// @notice Pauses all reserves of a Spoke and zeroes their collateral factors.
  /// @dev Existing positions keep their collateral factor until refreshed. Records the reserves it pauses so
  /// `unpauseAllReserves` unpauses only those, and the collateral factors it zeroes so
  /// `restoreSpokeCollateralFactor` restores only those, once the reserves are unpaused.
  /// @param spoke The address of the Spoke.
  function pauseAllReservesAndZeroCF(address spoke) external;

  /// @notice Unpauses the reserves that `pauseAllReserves` or `pauseAllReservesAndZeroCF` paused on a Spoke.
  /// @dev Does not restore collateral factors; see `restoreSpokeCollateralFactor`.
  /// @param spoke The address of the Spoke.
  function unpauseAllReserves(address spoke) external;

  /// @notice Pauses a reserve of a spoke.
  /// @dev Clears the bulk lever records of the paused flag. Skips the write if the reserve is already paused.
  /// @param spoke The address of the Spoke.
  /// @param hub The address of the Hub.
  /// @param underlying The address of the underlying asset.
  function pauseReserve(address spoke, address hub, address underlying) external;

  /// @notice Pauses a reserve and zeroes its collateral factor.
  /// @dev Existing positions keep their collateral factor until refreshed. Clears the bulk lever records of the
  /// paused flag. Undo with `updatePaused`, then `restoreCollateralFactor`.
  /// @param spoke The address of the Spoke.
  /// @param hub The address of the Hub.
  /// @param underlying The address of the underlying asset.
  function pauseReserveAndZeroCF(address spoke, address hub, address underlying) external;

  /// @notice Freezes a reserve and zeroes its collateral factor.
  /// @dev Existing positions keep their collateral factor until refreshed, such as through
  /// `updateUserDynamicConfig`. Clears the bulk lever records of the frozen flag. Bulk releases leave the
  /// collateral factor at zero, also when a bulk lever zeroed it first; `restoreCollateralFactor` restores it.
  /// @param spoke The address of the Spoke.
  /// @param hub The address of the Hub.
  /// @param underlying The address of the underlying asset.
  function freezeReserve(address spoke, address hub, address underlying) external;

  /// @notice Unfreezes a reserve.
  /// @dev Does not restore the collateral factor; see `restoreCollateralFactor`. Clears the bulk lever records of
  /// the frozen flag.
  /// @param spoke The address of the Spoke.
  /// @param hub The address of the Hub.
  /// @param underlying The address of the underlying asset.
  function unfreezeReserve(address spoke, address hub, address underlying) external;

  /// @notice Freezes all reserves of a Spoke and zeroes their collateral factors.
  /// @dev Records the reserves it freezes so `unfreezeSpoke` unfreezes only those, and the collateral factors it
  /// zeroes so `restoreSpokeCollateralFactor` restores only those.
  /// @param spoke The address of the Spoke.
  function freezeSpoke(address spoke) external;

  /// @notice Unfreezes the reserves that `freezeSpoke` froze on a Spoke.
  /// @dev Reserves also frozen by `freezeAsset` stay frozen. Does not restore collateral factors; see
  /// `restoreSpokeCollateralFactor`.
  /// @param spoke The address of the Spoke.
  function unfreezeSpoke(address spoke) external;

  /// @notice Freezes the reserve of an asset and zeroes its collateral factor on every Spoke registered for that
  /// asset on a specified Hub.
  /// @dev Records the reserves it freezes so `unfreezeAsset` unfreezes only those, and the collateral factors it
  /// zeroes so `restoreAssetCollateralFactor` restores only those. Skips Spokes without a reserve for the asset.
  /// Skips Spokes that reject the change as unauthorized and emits `SpokeSkipped` for each.
  /// @param hub The address of the Hub.
  /// @param underlying The address of the underlying asset.
  function freezeAsset(address hub, address underlying) external;

  /// @notice Unfreezes the reserves that `freezeAsset` froze for an asset on a specified Hub.
  /// @dev Reserves also frozen by `freezeSpoke` stay frozen. Does not restore collateral factors; see
  /// `restoreAssetCollateralFactor`. Skips Spokes that reject the change as unauthorized and emits `SpokeSkipped`
  /// for each; call again once they authorize it.
  /// @param hub The address of the Hub.
  /// @param underlying The address of the underlying asset.
  function unfreezeAsset(address hub, address underlying) external;

  /// @notice Disables borrowing of a reserve.
  /// @dev Does nothing if the reserve is already not borrowable. Re-enabling is done through `updateBorrowable`.
  /// @param spoke The address of the Spoke.
  /// @param hub The address of the Hub.
  /// @param underlying The address of the underlying asset.
  function disableBorrowing(address spoke, address hub, address underlying) external;

  /// @notice Disables borrowing of an asset on every Spoke registered for that asset on a specified Hub.
  /// @dev Skips Spokes without a reserve for the asset. Skips Spokes that reject the change as unauthorized and
  /// emits `SpokeSkipped` for each. Re-enabling is done through `updateBorrowable`.
  /// @param hub The address of the Hub.
  /// @param underlying The address of the underlying asset.
  function disableAssetBorrowing(address hub, address underlying) external;

  /// @notice Zeroes the collateral factor of a reserve without freezing it.
  /// @dev Saves the previous config for `restoreCollateralFactor`. Bulk releases leave it at zero, also when a bulk
  /// lever zeroed it first. Existing positions keep their collateral factor until refreshed.
  /// @param spoke The address of the Spoke.
  /// @param hub The address of the Hub.
  /// @param underlying The address of the underlying asset.
  function zeroCollateralFactor(address spoke, address hub, address underlying) external;

  /// @notice Restores the collateral factor of a reserve by writing the full dynamic config at the saved key over the
  /// zero config a lever added, so positions refreshed onto the zero config get it back too.
  /// @dev Reverts unless a lever zeroed the collateral factor and the latest config is still the zero config it
  /// added. The reserve must be unfrozen and unpaused first. Also clears the holds of bulk levers.
  /// @param spoke The address of the Spoke.
  /// @param hub The address of the Hub.
  /// @param underlying The address of the underlying asset.
  /// @return The dynamicConfigKey of the restored dynamic config.
  function restoreCollateralFactor(
    address spoke,
    address hub,
    address underlying
  ) external returns (uint32);

  /// @notice Zeroes the collateral factor of an asset on every Spoke registered for that asset on a specified Hub,
  /// without freezing it.
  /// @dev Records the collateral factors it zeroes so `restoreAssetCollateralFactor` restores only those. Skips
  /// Spokes without a reserve for the asset. Skips Spokes that reject the change as unauthorized and emits
  /// `SpokeSkipped` for each.
  /// @param hub The address of the Hub.
  /// @param underlying The address of the underlying asset.
  function zeroAssetCollateralFactor(address hub, address underlying) external;

  /// @notice Restores the collateral factors that `zeroAssetCollateralFactor` or `freezeAsset` zeroed for an asset
  /// on a specified Hub.
  /// @dev Collateral factors also zeroed by another lever stay at zero, and reserves given a new dynamic config since
  /// are left as they are. Skips reserves that are paused or still frozen by a bulk lever; call again once they are
  /// released. Skips Spokes that reject the change as unauthorized and emits `SpokeSkipped` for each; call again
  /// once they authorize it.
  /// @param hub The address of the Hub.
  /// @param underlying The address of the underlying asset.
  function restoreAssetCollateralFactor(address hub, address underlying) external;

  /// @notice Restores the collateral factors that `freezeSpoke` or `pauseAllReservesAndZeroCF` zeroed on a Spoke.
  /// @dev Collateral factors also zeroed by another lever stay at zero, and reserves given a new dynamic config since
  /// are left as they are. Skips reserves that are paused or still frozen by a bulk lever; call again once they are
  /// released.
  /// @param spoke The address of the Spoke.
  function restoreSpokeCollateralFactor(address spoke) external;

  /// @notice Applies an asset-wide lever to a reserve.
  /// @dev Only callable by the SpokeConfigurator itself.
  /// @param spoke The address of the Spoke.
  /// @param reserveId The identifier of the reserve.
  /// @param lever The bulk lever to apply.
  function applyAssetLever(address spoke, uint256 reserveId, BulkLever lever) external;

  /// @notice Updates the active flag of a spoke's position manager.
  /// @param spoke The address of the Spoke.
  /// @param positionManager The address of the position manager.
  /// @param active The new active flag.
  function updatePositionManager(address spoke, address positionManager, bool active) external;

  /// @notice Deactivates a position manager on each of the specified Spokes.
  /// @dev Skips Spokes where it is already inactive. User approvals are kept, so re-activating it through
  /// `updatePositionManager` restores its access.
  /// @param spokes The addresses of the Spokes.
  /// @param positionManager The address of the position manager.
  function deactivatePositionManager(address[] calldata spokes, address positionManager) external;

  /// @notice Returns the dynamic config key saved the last time the collateral factor of a reserve went to zero, and
  /// which levers hold it at zero.
  /// @dev The key stays after the holds end; restores write it back only while a lever holds the collateral factor.
  /// @param spoke The address of the Spoke.
  /// @param hub The address of the Hub.
  /// @param underlying The address of the underlying asset.
  /// @return The saved dynamic config key.
  /// @return True if the asset-wide bulk lever holds the collateral factor at zero.
  /// @return True if the Spoke-wide bulk lever holds the collateral factor at zero.
  /// @return True if a single-reserve lever holds the collateral factor at zero.
  function getSavedCollateralFactor(
    address spoke,
    address hub,
    address underlying
  ) external view returns (uint32, bool, bool, bool);

  /// @notice Returns which bulk levers hold the frozen flag of a reserve.
  /// @param spoke The address of the Spoke.
  /// @param hub The address of the Hub.
  /// @param underlying The address of the underlying asset.
  /// @return True if the asset-wide bulk lever holds the frozen flag.
  /// @return True if the Spoke-wide bulk lever holds the frozen flag.
  function getFrozenByBulkLevers(
    address spoke,
    address hub,
    address underlying
  ) external view returns (bool, bool);

  /// @notice Returns which bulk levers hold the paused flag of a reserve.
  /// @param spoke The address of the Spoke.
  /// @param hub The address of the Hub.
  /// @param underlying The address of the underlying asset.
  /// @return True if the Spoke-wide bulk lever holds the paused flag.
  function getPausedByBulkLevers(
    address spoke,
    address hub,
    address underlying
  ) external view returns (bool);
}
