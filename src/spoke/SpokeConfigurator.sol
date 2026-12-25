// SPDX-License-Identifier: LicenseRef-BUSL
pragma solidity 0.8.28;

import {SafeCast} from 'src/dependencies/openzeppelin/SafeCast.sol';
import {AccessManagedUpgradeable} from 'src/dependencies/openzeppelin-upgradeable/AccessManagedUpgradeable.sol';
import {BulkLeversMap} from 'src/libraries/BulkLeversMap.sol';
import {IHub} from 'src/hub/interfaces/IHub.sol';
import {IHubBase} from 'src/hub/interfaces/IHubBase.sol';
import {IAaveOracle} from 'src/spoke/interfaces/IAaveOracle.sol';
import {ISpoke} from 'src/spoke/interfaces/ISpoke.sol';
import {ISpokeConfigurator} from 'src/spoke/interfaces/ISpokeConfigurator.sol';
import {SpokeConfiguratorStorage} from 'src/spoke/SpokeConfiguratorStorage.sol';

/// @title SpokeConfigurator
/// @author Aave Labs
/// @notice Handles administrative functions on the Spoke.
/// @dev Must be granted permission by the Spoke.
abstract contract SpokeConfigurator is
  SpokeConfiguratorStorage,
  AccessManagedUpgradeable,
  ISpokeConfigurator
{
  using SafeCast for uint256;

  /// @dev Identifies a reserve by both its addresses and its resolved identifier.
  struct ReserveKey {
    ISpoke spoke;
    address hub;
    address underlying;
    uint256 reserveId;
  }

  /// @dev To be overridden by the inheriting SpokeConfigurator instance contract.
  function initialize(address authority) external virtual;

  /// @inheritdoc ISpokeConfigurator
  function updateReservePriceSource(
    address spoke,
    address hub,
    address underlying,
    address priceSource
  ) external restricted {
    ReserveKey memory key = _resolveReserveKey(spoke, hub, underlying);
    address oldPriceSource = IAaveOracle(key.spoke.ORACLE()).getReserveSource(key.reserveId);
    key.spoke.updateReservePriceSource(key.reserveId, priceSource);
    emit ReservePriceSourceUpdated(
      spoke,
      hub,
      underlying,
      key.reserveId,
      oldPriceSource,
      priceSource
    );
  }

  /// @inheritdoc ISpokeConfigurator
  function updateLiquidationTargetHealthFactor(
    address spoke,
    uint256 targetHealthFactor
  ) external restricted {
    ISpoke targetSpoke = ISpoke(spoke);
    ISpoke.LiquidationConfig memory liquidationConfig = targetSpoke.getLiquidationConfig();
    uint256 oldTargetHealthFactor = liquidationConfig.targetHealthFactor;
    liquidationConfig.targetHealthFactor = targetHealthFactor.toUint128();
    targetSpoke.updateLiquidationConfig(liquidationConfig);
    emit LiquidationTargetHealthFactorUpdated(spoke, oldTargetHealthFactor, targetHealthFactor);
  }

  /// @inheritdoc ISpokeConfigurator
  function updateHealthFactorForMaxBonus(
    address spoke,
    uint256 healthFactorForMaxBonus
  ) external restricted {
    ISpoke targetSpoke = ISpoke(spoke);
    ISpoke.LiquidationConfig memory liquidationConfig = targetSpoke.getLiquidationConfig();
    uint256 oldHealthFactorForMaxBonus = liquidationConfig.healthFactorForMaxBonus;
    liquidationConfig.healthFactorForMaxBonus = healthFactorForMaxBonus.toUint64();
    targetSpoke.updateLiquidationConfig(liquidationConfig);
    emit HealthFactorForMaxBonusUpdated(spoke, oldHealthFactorForMaxBonus, healthFactorForMaxBonus);
  }

  /// @inheritdoc ISpokeConfigurator
  function updateLiquidationBonusFactor(
    address spoke,
    uint256 liquidationBonusFactor
  ) external restricted {
    ISpoke targetSpoke = ISpoke(spoke);
    ISpoke.LiquidationConfig memory liquidationConfig = targetSpoke.getLiquidationConfig();
    uint256 oldLiquidationBonusFactor = liquidationConfig.liquidationBonusFactor;
    liquidationConfig.liquidationBonusFactor = liquidationBonusFactor.toUint16();
    targetSpoke.updateLiquidationConfig(liquidationConfig);
    emit LiquidationBonusFactorUpdated(spoke, oldLiquidationBonusFactor, liquidationBonusFactor);
  }

  /// @inheritdoc ISpokeConfigurator
  function updateLiquidationConfig(
    address spoke,
    ISpoke.LiquidationConfig calldata liquidationConfig
  ) external restricted {
    ISpoke targetSpoke = ISpoke(spoke);
    ISpoke.LiquidationConfig memory oldConfig = targetSpoke.getLiquidationConfig();
    targetSpoke.updateLiquidationConfig(liquidationConfig);
    emit LiquidationTargetHealthFactorUpdated(
      spoke,
      oldConfig.targetHealthFactor,
      liquidationConfig.targetHealthFactor
    );
    emit HealthFactorForMaxBonusUpdated(
      spoke,
      oldConfig.healthFactorForMaxBonus,
      liquidationConfig.healthFactorForMaxBonus
    );
    emit LiquidationBonusFactorUpdated(
      spoke,
      oldConfig.liquidationBonusFactor,
      liquidationConfig.liquidationBonusFactor
    );
  }

  /// @inheritdoc ISpokeConfigurator
  function addReserve(
    address spoke,
    address hub,
    address underlying,
    address priceSource,
    ISpoke.ReserveConfig calldata config,
    ISpoke.DynamicReserveConfig calldata dynamicConfig
  ) external restricted returns (uint256) {
    uint256 reserveId = ISpoke(spoke).addReserve(
      hub,
      IHubBase(hub).getAssetId(underlying),
      priceSource,
      config,
      dynamicConfig
    );
    ReserveKey memory key = ReserveKey({
      spoke: ISpoke(spoke),
      hub: hub,
      underlying: underlying,
      reserveId: reserveId
    });
    ISpoke.ReserveConfig memory emptyConfig;
    ISpoke.DynamicReserveConfig memory emptyDynamicConfig;
    emit ReservePriceSourceUpdated(spoke, hub, underlying, reserveId, address(0), priceSource);
    _emitReserveConfigUpdated(key, emptyConfig, config);
    _emitDynamicReserveConfigUpdated(key, 0, 0, emptyDynamicConfig, dynamicConfig);
    return reserveId;
  }

  /// @inheritdoc ISpokeConfigurator
  function updatePaused(
    address spoke,
    address hub,
    address underlying,
    bool paused
  ) external restricted {
    ReserveKey memory key = _resolveReserveKey(spoke, hub, underlying);
    delete _pausedByBulkLevers[spoke][key.reserveId];
    _updatePaused(key, paused);
  }

  /// @inheritdoc ISpokeConfigurator
  function updateFrozen(
    address spoke,
    address hub,
    address underlying,
    bool frozen
  ) external restricted {
    ReserveKey memory key = _resolveReserveKey(spoke, hub, underlying);
    delete _frozenByBulkLevers[spoke][key.reserveId];
    if (frozen) {
      SavedCollateralFactor storage saved = _savedCollateralFactor[spoke][key.reserveId];
      saved.levers = BulkLeversMap.brake(saved.levers, BulkLeversMap.RESERVE_MASK, false);
    }
    ISpoke.ReserveConfig memory reserveConfig = key.spoke.getReserveConfig(key.reserveId);
    bool oldFrozen = reserveConfig.frozen;
    reserveConfig.frozen = frozen;
    key.spoke.updateReserveConfig(key.reserveId, reserveConfig);
    emit ReserveFrozenUpdated(spoke, hub, underlying, key.reserveId, oldFrozen, frozen);
  }

  /// @inheritdoc ISpokeConfigurator
  function updateBorrowable(
    address spoke,
    address hub,
    address underlying,
    bool borrowable
  ) external restricted {
    ReserveKey memory key = _resolveReserveKey(spoke, hub, underlying);
    ISpoke.ReserveConfig memory reserveConfig = key.spoke.getReserveConfig(key.reserveId);
    bool oldBorrowable = reserveConfig.borrowable;
    reserveConfig.borrowable = borrowable;
    key.spoke.updateReserveConfig(key.reserveId, reserveConfig);
    emit ReserveBorrowableUpdated(spoke, hub, underlying, key.reserveId, oldBorrowable, borrowable);
  }

  /// @inheritdoc ISpokeConfigurator
  function updateReceiveSharesEnabled(
    address spoke,
    address hub,
    address underlying,
    bool receiveSharesEnabled
  ) external restricted {
    ReserveKey memory key = _resolveReserveKey(spoke, hub, underlying);
    ISpoke.ReserveConfig memory reserveConfig = key.spoke.getReserveConfig(key.reserveId);
    bool oldReceiveSharesEnabled = reserveConfig.receiveSharesEnabled;
    reserveConfig.receiveSharesEnabled = receiveSharesEnabled;
    key.spoke.updateReserveConfig(key.reserveId, reserveConfig);
    emit ReserveReceiveSharesEnabledUpdated(
      spoke,
      hub,
      underlying,
      key.reserveId,
      oldReceiveSharesEnabled,
      receiveSharesEnabled
    );
  }

  /// @inheritdoc ISpokeConfigurator
  function updateCollateralRisk(
    address spoke,
    address hub,
    address underlying,
    uint256 collateralRisk
  ) external restricted {
    ReserveKey memory key = _resolveReserveKey(spoke, hub, underlying);
    ISpoke.ReserveConfig memory reserveConfig = key.spoke.getReserveConfig(key.reserveId);
    uint256 oldCollateralRisk = reserveConfig.collateralRisk;
    reserveConfig.collateralRisk = collateralRisk.toUint24();
    key.spoke.updateReserveConfig(key.reserveId, reserveConfig);
    emit ReserveCollateralRiskUpdated(
      spoke,
      hub,
      underlying,
      key.reserveId,
      oldCollateralRisk,
      collateralRisk
    );
  }

  /// @inheritdoc ISpokeConfigurator
  function addCollateralFactor(
    address spoke,
    address hub,
    address underlying,
    uint16 collateralFactor
  ) external restricted returns (uint32) {
    ReserveKey memory key = _resolveReserveKey(spoke, hub, underlying);
    _savedCollateralFactor[spoke][key.reserveId].levers = 0;
    (uint32 oldKey, ISpoke.DynamicReserveConfig memory oldConfig) = _getLatestDynamicConfig(key);
    ISpoke.DynamicReserveConfig memory newConfig = _copy(oldConfig);
    newConfig.collateralFactor = collateralFactor;
    return _addDynamicReserveConfig(key, oldKey, oldConfig, newConfig);
  }

  /// @inheritdoc ISpokeConfigurator
  function updateCollateralFactor(
    address spoke,
    address hub,
    address underlying,
    uint32 dynamicConfigKey,
    uint16 collateralFactor
  ) external restricted {
    ReserveKey memory key = _resolveReserveKey(spoke, hub, underlying);
    _clearSavedCollateralFactorIfLatest(key, dynamicConfigKey);
    ISpoke.DynamicReserveConfig memory dynamicConfig = key.spoke.getDynamicReserveConfig(
      key.reserveId,
      dynamicConfigKey
    );
    uint256 oldCollateralFactor = dynamicConfig.collateralFactor;
    dynamicConfig.collateralFactor = collateralFactor;
    key.spoke.updateDynamicReserveConfig(key.reserveId, dynamicConfigKey, dynamicConfig);
    emit CollateralFactorUpdated(
      spoke,
      hub,
      underlying,
      key.reserveId,
      dynamicConfigKey,
      dynamicConfigKey,
      oldCollateralFactor,
      collateralFactor
    );
  }

  /// @inheritdoc ISpokeConfigurator
  function addMaxLiquidationBonus(
    address spoke,
    address hub,
    address underlying,
    uint256 maxLiquidationBonus
  ) external restricted returns (uint32) {
    ReserveKey memory key = _resolveReserveKey(spoke, hub, underlying);
    _savedCollateralFactor[spoke][key.reserveId].levers = 0;
    (uint32 oldKey, ISpoke.DynamicReserveConfig memory oldConfig) = _getLatestDynamicConfig(key);
    ISpoke.DynamicReserveConfig memory newConfig = _copy(oldConfig);
    newConfig.maxLiquidationBonus = maxLiquidationBonus.toUint32();
    return _addDynamicReserveConfig(key, oldKey, oldConfig, newConfig);
  }

  /// @inheritdoc ISpokeConfigurator
  function updateMaxLiquidationBonus(
    address spoke,
    address hub,
    address underlying,
    uint32 dynamicConfigKey,
    uint256 maxLiquidationBonus
  ) external restricted {
    ReserveKey memory key = _resolveReserveKey(spoke, hub, underlying);
    ISpoke.DynamicReserveConfig memory dynamicConfig = key.spoke.getDynamicReserveConfig(
      key.reserveId,
      dynamicConfigKey
    );
    uint256 oldMaxLiquidationBonus = dynamicConfig.maxLiquidationBonus;
    dynamicConfig.maxLiquidationBonus = maxLiquidationBonus.toUint32();
    key.spoke.updateDynamicReserveConfig(key.reserveId, dynamicConfigKey, dynamicConfig);
    emit MaxLiquidationBonusUpdated(
      spoke,
      hub,
      underlying,
      key.reserveId,
      dynamicConfigKey,
      dynamicConfigKey,
      oldMaxLiquidationBonus,
      maxLiquidationBonus
    );
  }

  /// @inheritdoc ISpokeConfigurator
  function addLiquidationFee(
    address spoke,
    address hub,
    address underlying,
    uint256 liquidationFee
  ) external restricted returns (uint32) {
    ReserveKey memory key = _resolveReserveKey(spoke, hub, underlying);
    _savedCollateralFactor[spoke][key.reserveId].levers = 0;
    (uint32 oldKey, ISpoke.DynamicReserveConfig memory oldConfig) = _getLatestDynamicConfig(key);
    ISpoke.DynamicReserveConfig memory newConfig = _copy(oldConfig);
    newConfig.liquidationFee = liquidationFee.toUint16();
    return _addDynamicReserveConfig(key, oldKey, oldConfig, newConfig);
  }

  /// @inheritdoc ISpokeConfigurator
  function updateLiquidationFee(
    address spoke,
    address hub,
    address underlying,
    uint32 dynamicConfigKey,
    uint256 liquidationFee
  ) external restricted {
    ReserveKey memory key = _resolveReserveKey(spoke, hub, underlying);
    ISpoke.DynamicReserveConfig memory dynamicConfig = key.spoke.getDynamicReserveConfig(
      key.reserveId,
      dynamicConfigKey
    );
    uint256 oldLiquidationFee = dynamicConfig.liquidationFee;
    dynamicConfig.liquidationFee = liquidationFee.toUint16();
    key.spoke.updateDynamicReserveConfig(key.reserveId, dynamicConfigKey, dynamicConfig);
    emit LiquidationFeeUpdated(
      spoke,
      hub,
      underlying,
      key.reserveId,
      dynamicConfigKey,
      dynamicConfigKey,
      oldLiquidationFee,
      liquidationFee
    );
  }

  /// @inheritdoc ISpokeConfigurator
  function addDynamicReserveConfig(
    address spoke,
    address hub,
    address underlying,
    ISpoke.DynamicReserveConfig calldata dynamicConfig
  ) external restricted returns (uint32) {
    ReserveKey memory key = _resolveReserveKey(spoke, hub, underlying);
    _savedCollateralFactor[spoke][key.reserveId].levers = 0;
    (uint32 oldKey, ISpoke.DynamicReserveConfig memory oldConfig) = _getLatestDynamicConfig(key);
    return _addDynamicReserveConfig(key, oldKey, oldConfig, dynamicConfig);
  }

  /// @inheritdoc ISpokeConfigurator
  function updateDynamicReserveConfig(
    address spoke,
    address hub,
    address underlying,
    uint32 dynamicConfigKey,
    ISpoke.DynamicReserveConfig calldata dynamicConfig
  ) external restricted {
    ReserveKey memory key = _resolveReserveKey(spoke, hub, underlying);
    _clearSavedCollateralFactorIfLatest(key, dynamicConfigKey);
    ISpoke.DynamicReserveConfig memory oldConfig = key.spoke.getDynamicReserveConfig(
      key.reserveId,
      dynamicConfigKey
    );
    key.spoke.updateDynamicReserveConfig(key.reserveId, dynamicConfigKey, dynamicConfig);
    _emitDynamicReserveConfigUpdated(
      key,
      dynamicConfigKey,
      dynamicConfigKey,
      oldConfig,
      dynamicConfig
    );
  }

  /// @inheritdoc ISpokeConfigurator
  function pauseAllReserves(address spoke) external restricted {
    _applySpokeLever(spoke, BulkLever.Pause);
  }

  /// @inheritdoc ISpokeConfigurator
  function pauseAllReservesAndZeroCF(address spoke) external restricted {
    _applySpokeLever(spoke, BulkLever.PauseAndZeroCF);
  }

  /// @inheritdoc ISpokeConfigurator
  function unpauseAllReserves(address spoke) external restricted {
    _applySpokeLever(spoke, BulkLever.Unpause);
  }

  /// @inheritdoc ISpokeConfigurator
  function pauseReserve(address spoke, address hub, address underlying) external restricted {
    ReserveKey memory key = _resolveReserveKey(spoke, hub, underlying);
    delete _pausedByBulkLevers[spoke][key.reserveId];
    if (!key.spoke.getReserveConfig(key.reserveId).paused) {
      _updatePaused(key, true);
    }
  }

  /// @inheritdoc ISpokeConfigurator
  function pauseReserveAndZeroCF(
    address spoke,
    address hub,
    address underlying
  ) external restricted {
    ReserveKey memory key = _resolveReserveKey(spoke, hub, underlying);
    delete _pausedByBulkLevers[spoke][key.reserveId];
    bool pausedUpdated = !key.spoke.getReserveConfig(key.reserveId).paused;
    if (pausedUpdated) {
      _updatePaused(key, true);
    }
    bool collateralFactorZeroed = _zeroCollateralFactor(key, BulkLeversMap.RESERVE_MASK);
    require(pausedUpdated || collateralFactorZeroed, ReserveAlreadyPaused());
  }

  /// @inheritdoc ISpokeConfigurator
  function freezeReserve(address spoke, address hub, address underlying) external restricted {
    ReserveKey memory key = _resolveReserveKey(spoke, hub, underlying);
    uint8 bulkLevers = _frozenByBulkLevers[spoke][key.reserveId];
    uint8 levers = _savedCollateralFactor[spoke][key.reserveId].levers;
    delete _frozenByBulkLevers[spoke][key.reserveId];
    (bool frozenUpdated, bool collateralFactorZeroed) = _freezeReserve(
      key,
      BulkLeversMap.RESERVE_MASK
    );
    require(
      frozenUpdated ||
        collateralFactorZeroed ||
        bulkLevers != 0 ||
        (levers != 0 && !BulkLeversMap.isHeld(levers, BulkLeversMap.RESERVE_MASK)),
      ReserveAlreadyFrozen()
    );
  }

  /// @inheritdoc ISpokeConfigurator
  function unfreezeReserve(address spoke, address hub, address underlying) external restricted {
    ReserveKey memory key = _resolveReserveKey(spoke, hub, underlying);
    delete _frozenByBulkLevers[spoke][key.reserveId];
    require(_unfreezeReserve(key), ReserveNotFrozen());
  }

  /// @inheritdoc ISpokeConfigurator
  function freezeSpoke(address spoke) external restricted {
    _applySpokeLever(spoke, BulkLever.Freeze);
  }

  /// @inheritdoc ISpokeConfigurator
  function unfreezeSpoke(address spoke) external restricted {
    _applySpokeLever(spoke, BulkLever.Unfreeze);
  }

  /// @inheritdoc ISpokeConfigurator
  function freezeAsset(address hub, address underlying) external restricted {
    _applyAssetLever(hub, underlying, BulkLever.Freeze);
  }

  /// @inheritdoc ISpokeConfigurator
  function unfreezeAsset(address hub, address underlying) external restricted {
    _applyAssetLever(hub, underlying, BulkLever.Unfreeze);
  }

  /// @inheritdoc ISpokeConfigurator
  function disableBorrowing(address spoke, address hub, address underlying) external restricted {
    _disableBorrowing(_resolveReserveKey(spoke, hub, underlying));
  }

  /// @inheritdoc ISpokeConfigurator
  function disableAssetBorrowing(address hub, address underlying) external restricted {
    _applyAssetLever(hub, underlying, BulkLever.DisableBorrowing);
  }

  /// @inheritdoc ISpokeConfigurator
  function zeroCollateralFactor(
    address spoke,
    address hub,
    address underlying
  ) external restricted {
    ReserveKey memory key = _resolveReserveKey(spoke, hub, underlying);
    uint8 levers = _savedCollateralFactor[spoke][key.reserveId].levers;
    // joining a hold of bulk levers is a change
    require(
      _zeroCollateralFactor(key, BulkLeversMap.RESERVE_MASK) ||
        (levers != 0 && !BulkLeversMap.isHeld(levers, BulkLeversMap.RESERVE_MASK)),
      CollateralFactorAlreadyZero()
    );
  }

  /// @inheritdoc ISpokeConfigurator
  function restoreCollateralFactor(
    address spoke,
    address hub,
    address underlying
  ) external restricted returns (uint32) {
    ReserveKey memory key = _resolveReserveKey(spoke, hub, underlying);
    ISpoke.ReserveConfig memory reserveConfig = key.spoke.getReserveConfig(key.reserveId);
    require(!reserveConfig.frozen, CannotRestoreFrozenReserve());
    require(!reserveConfig.paused, CannotRestorePausedReserve());
    (uint32 oldKey, ISpoke.DynamicReserveConfig memory oldConfig) = _getLatestDynamicConfig(key);
    require(oldConfig.collateralFactor == 0, CollateralFactorNotZero());
    SavedCollateralFactor memory saved = _savedCollateralFactor[spoke][key.reserveId];
    // a lever's zero config takes the key right after the saved one
    require(
      saved.levers != 0 && oldKey == saved.dynamicConfigKey + 1,
      InvalidSavedCollateralFactor()
    );
    _savedCollateralFactor[spoke][key.reserveId].levers = 0;
    _restoreSavedConfig(key, oldKey, oldConfig, saved.dynamicConfigKey);
    return oldKey;
  }

  /// @inheritdoc ISpokeConfigurator
  function zeroAssetCollateralFactor(address hub, address underlying) external restricted {
    _applyAssetLever(hub, underlying, BulkLever.ZeroCF);
  }

  /// @inheritdoc ISpokeConfigurator
  function restoreAssetCollateralFactor(address hub, address underlying) external restricted {
    _applyAssetLever(hub, underlying, BulkLever.RestoreCF);
  }

  /// @inheritdoc ISpokeConfigurator
  function restoreSpokeCollateralFactor(address spoke) external restricted {
    _applySpokeLever(spoke, BulkLever.RestoreCF);
  }

  /// @inheritdoc ISpokeConfigurator
  function applyAssetLever(address spoke, uint256 reserveId, BulkLever lever) external {
    require(msg.sender == address(this), AccessManagedUnauthorized(msg.sender));
    _applyBulkLever(spoke, reserveId, BulkLeversMap.ASSET_MASK, lever);
  }

  /// @inheritdoc ISpokeConfigurator
  function updatePositionManager(
    address spoke,
    address positionManager,
    bool active
  ) external restricted {
    ISpoke targetSpoke = ISpoke(spoke);
    bool oldActive = targetSpoke.isPositionManagerActive(positionManager);
    targetSpoke.updatePositionManager(positionManager, active);
    emit PositionManagerUpdated(spoke, positionManager, oldActive, active);
  }

  /// @inheritdoc ISpokeConfigurator
  function deactivatePositionManager(
    address[] calldata spokes,
    address positionManager
  ) external restricted {
    for (uint256 i = 0; i < spokes.length; ++i) {
      ISpoke targetSpoke = ISpoke(spokes[i]);
      if (targetSpoke.isPositionManagerActive(positionManager)) {
        targetSpoke.updatePositionManager(positionManager, false);
        emit PositionManagerUpdated(spokes[i], positionManager, true, false);
      }
    }
  }

  /// @inheritdoc ISpokeConfigurator
  function getSavedCollateralFactor(
    address spoke,
    address hub,
    address underlying
  ) external view returns (uint32, bool, bool, bool) {
    SavedCollateralFactor memory saved = _savedCollateralFactor[spoke][
      _resolveReserveKey(spoke, hub, underlying).reserveId
    ];
    return (
      saved.dynamicConfigKey,
      BulkLeversMap.isHeld(saved.levers, BulkLeversMap.ASSET_MASK),
      BulkLeversMap.isHeld(saved.levers, BulkLeversMap.SPOKE_MASK),
      BulkLeversMap.isHeld(saved.levers, BulkLeversMap.RESERVE_MASK)
    );
  }

  /// @inheritdoc ISpokeConfigurator
  function getFrozenByBulkLevers(
    address spoke,
    address hub,
    address underlying
  ) external view returns (bool, bool) {
    uint256 reserveId = _resolveReserveKey(spoke, hub, underlying).reserveId;
    uint8 bulkLevers = _frozenByBulkLevers[spoke][reserveId];
    return (
      BulkLeversMap.isHeld(bulkLevers, BulkLeversMap.ASSET_MASK),
      BulkLeversMap.isHeld(bulkLevers, BulkLeversMap.SPOKE_MASK)
    );
  }

  /// @inheritdoc ISpokeConfigurator
  function getPausedByBulkLevers(
    address spoke,
    address hub,
    address underlying
  ) external view returns (bool) {
    uint256 reserveId = _resolveReserveKey(spoke, hub, underlying).reserveId;
    return BulkLeversMap.isHeld(_pausedByBulkLevers[spoke][reserveId], BulkLeversMap.SPOKE_MASK);
  }

  function _applySpokeLever(address spoke, BulkLever lever) internal {
    uint256 reserveCount = ISpoke(spoke).getReserveCount();
    for (uint256 reserveId = 0; reserveId < reserveCount; ++reserveId) {
      _applyBulkLever(spoke, reserveId, BulkLeversMap.SPOKE_MASK, lever);
    }
  }

  /// @dev Skips Spokes without a reserve for the asset and Spokes that reject the change as unauthorized. Bubbles up
  /// any other revert.
  function _applyAssetLever(address hub, address underlying, BulkLever lever) internal {
    IHub targetHub = IHub(hub);
    uint256 assetId = targetHub.getAssetId(underlying);
    uint256 spokeCount = targetHub.getSpokeCount(assetId);
    for (uint256 i = 0; i < spokeCount; ++i) {
      address spoke = targetHub.getSpokeAddress(assetId, i);
      (bool listed, uint256 reserveId) = _tryGetReserveId(ISpoke(spoke), hub, assetId);
      if (!listed) {
        continue;
      }
      // self-call to roll back the partial changes of a skipped Spoke
      (bool success, bytes memory data) = address(this).call(
        abi.encodeCall(ISpokeConfigurator.applyAssetLever, (spoke, reserveId, lever))
      );
      if (success) {
        continue;
      }
      if (
        keccak256(data) ==
        keccak256(abi.encodeWithSelector(AccessManagedUnauthorized.selector, address(this)))
      ) {
        emit SpokeSkipped(spoke, hub, underlying);
        continue;
      }
      assembly ('memory-safe') {
        revert(add(data, 32), mload(data))
      }
    }
  }

  function _applyBulkLever(address spoke, uint256 reserveId, uint8 mask, BulkLever lever) internal {
    ReserveKey memory key = _getReserveKey(spoke, reserveId);
    if (lever == BulkLever.Pause) {
      _holdPaused(key, mask);
    } else if (lever == BulkLever.PauseAndZeroCF) {
      _holdPaused(key, mask);
      _zeroCollateralFactor(key, mask);
    } else if (lever == BulkLever.Unpause) {
      _releasePaused(key, mask);
    } else if (lever == BulkLever.Freeze) {
      _holdFrozen(key, mask);
    } else if (lever == BulkLever.Unfreeze) {
      _releaseFrozen(key, mask);
    } else if (lever == BulkLever.ZeroCF) {
      _zeroCollateralFactor(key, mask);
    } else if (lever == BulkLever.RestoreCF) {
      _releaseZeroCollateralFactor(key, mask);
    } else {
      _disableBorrowing(key);
    }
  }

  /// @dev Returns false if the Spoke has no reserve for the asset or does not implement `getReserveId`. Bubbles up
  /// any other revert.
  function _tryGetReserveId(
    ISpoke spoke,
    address hub,
    uint256 assetId
  ) internal view returns (bool, uint256) {
    (bool success, bytes memory data) = address(spoke).staticcall(
      abi.encodeCall(ISpoke.getReserveId, (hub, assetId))
    );
    // no data also comes from an address without code or a fallback that accepts any call
    if (data.length == 0) {
      return (false, 0);
    }
    if (success) {
      return (true, abi.decode(data, (uint256)));
    }
    if (data.length == 4 && bytes4(data) == ISpoke.ReserveNotListed.selector) {
      return (false, 0);
    }
    assembly ('memory-safe') {
      revert(add(data, 32), mload(data))
    }
  }

  /// @dev Pauses the reserve and records `mask` as holding the paused flag, per `BulkLeversMap.brake`.
  function _holdPaused(ReserveKey memory key, uint8 mask) internal {
    ISpoke.ReserveConfig memory reserveConfig = key.spoke.getReserveConfig(key.reserveId);
    bool pausedUpdated = !reserveConfig.paused;
    if (pausedUpdated) {
      reserveConfig.paused = true;
      key.spoke.updateReserveConfig(key.reserveId, reserveConfig);
      emit ReservePausedUpdated(
        address(key.spoke),
        key.hub,
        key.underlying,
        key.reserveId,
        false,
        true
      );
    }
    _pausedByBulkLevers[address(key.spoke)][key.reserveId] = BulkLeversMap.brake(
      _pausedByBulkLevers[address(key.spoke)][key.reserveId],
      mask,
      pausedUpdated
    );
  }

  /// @dev Releases the hold of `mask` on the paused flag, and unpauses the reserve once no bulk lever holds it.
  function _releasePaused(ReserveKey memory key, uint8 mask) internal {
    (uint8 bulkLevers, bool released) = BulkLeversMap.release(
      _pausedByBulkLevers[address(key.spoke)][key.reserveId],
      mask
    );
    _pausedByBulkLevers[address(key.spoke)][key.reserveId] = bulkLevers;
    if (!released) {
      return;
    }
    ISpoke.ReserveConfig memory reserveConfig = key.spoke.getReserveConfig(key.reserveId);
    if (reserveConfig.paused) {
      reserveConfig.paused = false;
      key.spoke.updateReserveConfig(key.reserveId, reserveConfig);
      emit ReservePausedUpdated(
        address(key.spoke),
        key.hub,
        key.underlying,
        key.reserveId,
        true,
        false
      );
    }
  }

  /// @dev Freezes the reserve, zeroes its collateral factor and records `mask` as holding both, per
  /// `BulkLeversMap.brake`.
  function _holdFrozen(ReserveKey memory key, uint8 mask) internal {
    (bool frozenUpdated, ) = _freezeReserve(key, mask);
    _frozenByBulkLevers[address(key.spoke)][key.reserveId] = BulkLeversMap.brake(
      _frozenByBulkLevers[address(key.spoke)][key.reserveId],
      mask,
      frozenUpdated
    );
  }

  /// @dev Releases the hold of `mask` on the frozen flag, and unfreezes the reserve once no bulk lever holds it.
  function _releaseFrozen(ReserveKey memory key, uint8 mask) internal {
    (uint8 bulkLevers, bool released) = BulkLeversMap.release(
      _frozenByBulkLevers[address(key.spoke)][key.reserveId],
      mask
    );
    _frozenByBulkLevers[address(key.spoke)][key.reserveId] = bulkLevers;
    if (released) {
      _unfreezeReserve(key);
    }
  }

  /// @dev Releases the hold of `mask` on the zero collateral factor, and once no lever holds it, writes the saved
  /// config over the zero config a lever added if that is still the latest config. Does nothing while the reserve is
  /// paused or a bulk lever holds it frozen, so a later call can restore it.
  function _releaseZeroCollateralFactor(ReserveKey memory key, uint8 mask) internal {
    SavedCollateralFactor memory saved = _savedCollateralFactor[address(key.spoke)][key.reserveId];
    if (
      !BulkLeversMap.isHeld(saved.levers, mask) ||
      _frozenByBulkLevers[address(key.spoke)][key.reserveId] != 0 ||
      key.spoke.getReserveConfig(key.reserveId).paused
    ) {
      return;
    }
    (uint8 levers, bool released) = BulkLeversMap.release(saved.levers, mask);
    if (!released) {
      _savedCollateralFactor[address(key.spoke)][key.reserveId].levers = levers;
      return;
    }
    _savedCollateralFactor[address(key.spoke)][key.reserveId].levers = 0;
    (uint32 oldKey, ISpoke.DynamicReserveConfig memory oldConfig) = _getLatestDynamicConfig(key);
    // a lever's zero config takes the key right after the saved one
    if (oldKey == saved.dynamicConfigKey + 1 && oldConfig.collateralFactor == 0) {
      _restoreSavedConfig(key, oldKey, oldConfig, saved.dynamicConfigKey);
    }
  }

  function _disableBorrowing(ReserveKey memory key) internal {
    ISpoke.ReserveConfig memory reserveConfig = key.spoke.getReserveConfig(key.reserveId);
    if (reserveConfig.borrowable) {
      reserveConfig.borrowable = false;
      key.spoke.updateReserveConfig(key.reserveId, reserveConfig);
      emit ReserveBorrowableUpdated(
        address(key.spoke),
        key.hub,
        key.underlying,
        key.reserveId,
        true,
        false
      );
    }
  }

  /// @dev Returns whether the frozen flag changed and whether the collateral factor was zeroed. Records `mask` as
  /// holding the collateral factor at zero per `_zeroCollateralFactor`.
  function _freezeReserve(ReserveKey memory key, uint8 mask) internal returns (bool, bool) {
    ISpoke.ReserveConfig memory reserveConfig = key.spoke.getReserveConfig(key.reserveId);
    bool frozenUpdated = !reserveConfig.frozen;
    if (frozenUpdated) {
      reserveConfig.frozen = true;
      key.spoke.updateReserveConfig(key.reserveId, reserveConfig);
      emit ReserveFrozenUpdated(
        address(key.spoke),
        key.hub,
        key.underlying,
        key.reserveId,
        false,
        true
      );
    }
    return (frozenUpdated, _zeroCollateralFactor(key, mask));
  }

  /// @dev Returns false if the reserve is not frozen.
  function _unfreezeReserve(ReserveKey memory key) internal returns (bool) {
    ISpoke.ReserveConfig memory reserveConfig = key.spoke.getReserveConfig(key.reserveId);
    if (!reserveConfig.frozen) {
      return false;
    }
    reserveConfig.frozen = false;
    key.spoke.updateReserveConfig(key.reserveId, reserveConfig);
    emit ReserveFrozenUpdated(
      address(key.spoke),
      key.hub,
      key.underlying,
      key.reserveId,
      true,
      false
    );
    return true;
  }

  /// @dev Saves the latest key and zeroes the collateral factor unless it is already zero, and records `mask` as
  /// holding it at zero per `BulkLeversMap.brake`. Returns false if the collateral factor was already zero.
  function _zeroCollateralFactor(ReserveKey memory key, uint8 mask) internal returns (bool) {
    (uint32 oldKey, ISpoke.DynamicReserveConfig memory oldConfig) = _getLatestDynamicConfig(key);
    bool collateralFactorZeroed = oldConfig.collateralFactor != 0;
    if (collateralFactorZeroed) {
      ISpoke.DynamicReserveConfig memory newConfig = _copy(oldConfig);
      newConfig.collateralFactor = 0;
      _addDynamicReserveConfig(key, oldKey, oldConfig, newConfig);
    }
    SavedCollateralFactor storage saved = _savedCollateralFactor[address(key.spoke)][key.reserveId];
    saved.levers = BulkLeversMap.brake(saved.levers, mask, collateralFactorZeroed);
    return collateralFactorZeroed;
  }

  /// @dev Ends every lever hold on the collateral factor if `dynamicConfigKey` is the latest key of the reserve.
  function _clearSavedCollateralFactorIfLatest(
    ReserveKey memory key,
    uint32 dynamicConfigKey
  ) internal {
    if (dynamicConfigKey == key.spoke.getReserve(key.reserveId).dynamicConfigKey) {
      _savedCollateralFactor[address(key.spoke)][key.reserveId].levers = 0;
    }
  }

  /// @dev Saves `oldKey` as the restore target when the collateral factor goes from non-zero to zero.
  function _addDynamicReserveConfig(
    ReserveKey memory key,
    uint32 oldKey,
    ISpoke.DynamicReserveConfig memory oldConfig,
    ISpoke.DynamicReserveConfig memory newConfig
  ) internal returns (uint32) {
    uint32 newKey = key.spoke.addDynamicReserveConfig(key.reserveId, newConfig);
    _emitDynamicReserveConfigUpdated(key, oldKey, newKey, oldConfig, newConfig);
    if (oldConfig.collateralFactor != 0 && newConfig.collateralFactor == 0) {
      SavedCollateralFactor storage saved = _savedCollateralFactor[address(key.spoke)][
        key.reserveId
      ];
      emit SavedDynamicConfigKeyUpdated(
        address(key.spoke),
        key.hub,
        key.underlying,
        key.reserveId,
        saved.dynamicConfigKey,
        oldKey
      );
      saved.dynamicConfigKey = oldKey;
    }
    return newKey;
  }

  /// @dev Writes the config at `savedKey` over the zero config at `zeroKey`, so positions refreshed onto it get the
  /// collateral factor back.
  function _restoreSavedConfig(
    ReserveKey memory key,
    uint32 zeroKey,
    ISpoke.DynamicReserveConfig memory zeroConfig,
    uint32 savedKey
  ) internal {
    ISpoke.DynamicReserveConfig memory savedConfig = key.spoke.getDynamicReserveConfig(
      key.reserveId,
      savedKey
    );
    key.spoke.updateDynamicReserveConfig(key.reserveId, zeroKey, savedConfig);
    _emitDynamicReserveConfigUpdated(key, zeroKey, zeroKey, zeroConfig, savedConfig);
  }

  function _updatePaused(ReserveKey memory key, bool paused) internal {
    ISpoke.ReserveConfig memory reserveConfig = key.spoke.getReserveConfig(key.reserveId);
    bool oldPaused = reserveConfig.paused;
    reserveConfig.paused = paused;
    key.spoke.updateReserveConfig(key.reserveId, reserveConfig);
    emit ReservePausedUpdated(
      address(key.spoke),
      key.hub,
      key.underlying,
      key.reserveId,
      oldPaused,
      paused
    );
  }

  function _emitReserveConfigUpdated(
    ReserveKey memory key,
    ISpoke.ReserveConfig memory oldConfig,
    ISpoke.ReserveConfig memory newConfig
  ) internal {
    address spoke = address(key.spoke);
    emit ReservePausedUpdated(
      spoke,
      key.hub,
      key.underlying,
      key.reserveId,
      oldConfig.paused,
      newConfig.paused
    );
    emit ReserveFrozenUpdated(
      spoke,
      key.hub,
      key.underlying,
      key.reserveId,
      oldConfig.frozen,
      newConfig.frozen
    );
    emit ReserveBorrowableUpdated(
      spoke,
      key.hub,
      key.underlying,
      key.reserveId,
      oldConfig.borrowable,
      newConfig.borrowable
    );
    emit ReserveReceiveSharesEnabledUpdated(
      spoke,
      key.hub,
      key.underlying,
      key.reserveId,
      oldConfig.receiveSharesEnabled,
      newConfig.receiveSharesEnabled
    );
    emit ReserveCollateralRiskUpdated(
      spoke,
      key.hub,
      key.underlying,
      key.reserveId,
      oldConfig.collateralRisk,
      newConfig.collateralRisk
    );
  }

  function _emitDynamicReserveConfigUpdated(
    ReserveKey memory key,
    uint32 oldKey,
    uint32 newKey,
    ISpoke.DynamicReserveConfig memory oldConfig,
    ISpoke.DynamicReserveConfig memory newConfig
  ) internal {
    address spoke = address(key.spoke);
    emit CollateralFactorUpdated(
      spoke,
      key.hub,
      key.underlying,
      key.reserveId,
      oldKey,
      newKey,
      oldConfig.collateralFactor,
      newConfig.collateralFactor
    );
    emit MaxLiquidationBonusUpdated(
      spoke,
      key.hub,
      key.underlying,
      key.reserveId,
      oldKey,
      newKey,
      oldConfig.maxLiquidationBonus,
      newConfig.maxLiquidationBonus
    );
    emit LiquidationFeeUpdated(
      spoke,
      key.hub,
      key.underlying,
      key.reserveId,
      oldKey,
      newKey,
      oldConfig.liquidationFee,
      newConfig.liquidationFee
    );
  }

  function _getLatestDynamicConfig(
    ReserveKey memory key
  ) internal view returns (uint32, ISpoke.DynamicReserveConfig memory) {
    uint32 dynamicConfigKey = key.spoke.getReserve(key.reserveId).dynamicConfigKey;
    return (dynamicConfigKey, key.spoke.getDynamicReserveConfig(key.reserveId, dynamicConfigKey));
  }

  function _resolveReserveKey(
    address spoke,
    address hub,
    address underlying
  ) internal view returns (ReserveKey memory) {
    return
      ReserveKey({
        spoke: ISpoke(spoke),
        hub: hub,
        underlying: underlying,
        reserveId: ISpoke(spoke).getReserveId(hub, IHubBase(hub).getAssetId(underlying))
      });
  }

  function _getReserveKey(
    address spoke,
    uint256 reserveId
  ) internal view returns (ReserveKey memory) {
    ISpoke.Reserve memory reserve = ISpoke(spoke).getReserve(reserveId);
    return
      ReserveKey({
        spoke: ISpoke(spoke),
        hub: address(reserve.hub),
        underlying: reserve.underlying,
        reserveId: reserveId
      });
  }

  function _copy(
    ISpoke.DynamicReserveConfig memory config
  ) internal pure returns (ISpoke.DynamicReserveConfig memory) {
    return
      ISpoke.DynamicReserveConfig({
        collateralFactor: config.collateralFactor,
        maxLiquidationBonus: config.maxLiquidationBonus,
        liquidationFee: config.liquidationFee
      });
  }
}
