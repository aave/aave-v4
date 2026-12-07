// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import 'tests/setup/Base.t.sol';

abstract contract SpokeConfiguratorBaseTest is Base {
  struct BorrowingReserve {
    ISpoke market;
    uint256 id;
    uint32 configKey;
    ISpoke.ReserveConfig config;
  }

  address public spokeAddr;
  ISpoke public spoke;
  address public hubAddr;
  address public underlying;
  uint256 public reserveId;
  address public unlistedUnderlying = makeAddr('UNLISTED_UNDERLYING');

  function setUp() public virtual override {
    super.setUp();
    spokeAddr = address(spoke1);
    spoke = ISpoke(spokeAddr);
    hubAddr = address(hub1);
    underlying = address(tokenList.weth);
    reserveId = _wethReserveId(spoke);
    _grantSpokeConfiguratorRole(spoke, address(spokeConfigurator));
  }

  function _expectReserveFrozenUpdated(
    ISpoke targetSpoke,
    uint256 targetReserveId,
    bool oldFrozen,
    bool newFrozen
  ) internal {
    ISpoke.Reserve memory reserve = targetSpoke.getReserve(targetReserveId);
    vm.expectEmit(address(spokeConfigurator));
    emit ISpokeConfigurator.ReserveFrozenUpdated(
      address(targetSpoke),
      address(reserve.hub),
      reserve.underlying,
      targetReserveId,
      oldFrozen,
      newFrozen
    );
  }

  function _expectReservePausedUpdated(
    ISpoke targetSpoke,
    uint256 targetReserveId,
    bool oldPaused,
    bool newPaused
  ) internal {
    ISpoke.Reserve memory reserve = targetSpoke.getReserve(targetReserveId);
    vm.expectEmit(address(spokeConfigurator));
    emit ISpokeConfigurator.ReservePausedUpdated(
      address(targetSpoke),
      address(reserve.hub),
      reserve.underlying,
      targetReserveId,
      oldPaused,
      newPaused
    );
  }

  function _expectDynamicConfigUpdated(
    ISpoke targetSpoke,
    uint256 targetReserveId,
    uint32 oldKey,
    uint32 newKey,
    ISpoke.DynamicReserveConfig memory oldConfig,
    ISpoke.DynamicReserveConfig memory newConfig
  ) internal {
    ISpoke.Reserve memory reserve = targetSpoke.getReserve(targetReserveId);
    vm.expectEmit(address(spokeConfigurator));
    emit ISpokeConfigurator.CollateralFactorUpdated(
      address(targetSpoke),
      address(reserve.hub),
      reserve.underlying,
      targetReserveId,
      oldKey,
      newKey,
      oldConfig.collateralFactor,
      newConfig.collateralFactor
    );
    vm.expectEmit(address(spokeConfigurator));
    emit ISpokeConfigurator.MaxLiquidationBonusUpdated(
      address(targetSpoke),
      address(reserve.hub),
      reserve.underlying,
      targetReserveId,
      oldKey,
      newKey,
      oldConfig.maxLiquidationBonus,
      newConfig.maxLiquidationBonus
    );
    vm.expectEmit(address(spokeConfigurator));
    emit ISpokeConfigurator.LiquidationFeeUpdated(
      address(targetSpoke),
      address(reserve.hub),
      reserve.underlying,
      targetReserveId,
      oldKey,
      newKey,
      oldConfig.liquidationFee,
      newConfig.liquidationFee
    );
  }

  function _expectSavedDynamicConfigKeyUpdated(
    ISpoke targetSpoke,
    uint256 targetReserveId,
    uint32 oldSavedKey,
    uint32 newSavedKey
  ) internal {
    ISpoke.Reserve memory reserve = targetSpoke.getReserve(targetReserveId);
    vm.expectEmit(address(spokeConfigurator));
    emit ISpokeConfigurator.SavedDynamicConfigKeyUpdated(
      address(targetSpoke),
      address(reserve.hub),
      reserve.underlying,
      targetReserveId,
      oldSavedKey,
      newSavedKey
    );
  }

  /// @dev Number of logs emitted by the configurator since the last `vm.recordLogs`.
  function _configuratorLogCount() internal view returns (uint256 count) {
    Vm.Log[] memory logs = vm.getRecordedLogs();
    for (uint256 i; i < logs.length; ++i) {
      if (logs[i].emitter == address(spokeConfigurator)) ++count;
    }
  }

  function _savedKey(ISpoke targetSpoke, uint256 targetReserveId) internal view returns (uint32) {
    ISpoke.Reserve memory reserve = targetSpoke.getReserve(targetReserveId);
    (uint32 savedKey, , , ) = spokeConfigurator.getSavedCollateralFactor(
      address(targetSpoke),
      address(reserve.hub),
      reserve.underlying
    );
    return savedKey;
  }

  function _assertSavedCollateralFactor(
    ISpoke targetSpoke,
    uint256 targetReserveId,
    uint32 savedKey,
    bool byAsset,
    bool bySpoke,
    bool byReserve
  ) internal view {
    ISpoke.Reserve memory reserve = targetSpoke.getReserve(targetReserveId);
    (
      uint32 actualSavedKey,
      bool actualByAsset,
      bool actualBySpoke,
      bool actualByReserve
    ) = spokeConfigurator.getSavedCollateralFactor(
        address(targetSpoke),
        address(reserve.hub),
        reserve.underlying
      );
    assertEq(actualSavedKey, savedKey, 'savedKey');
    assertEq(actualByAsset, byAsset, 'byAsset');
    assertEq(actualBySpoke, bySpoke, 'bySpoke');
    assertEq(actualByReserve, byReserve, 'byReserve');
  }

  function _latestKey(ISpoke targetSpoke, uint256 targetReserveId) internal view returns (uint32) {
    return targetSpoke.getReserve(targetReserveId).dynamicConfigKey;
  }

  function _assertPausedByBulkLevers(uint256 targetReserveId, bool expected) internal view {
    ISpoke.Reserve memory reserve = spoke.getReserve(targetReserveId);
    assertEq(
      spokeConfigurator.getPausedByBulkLevers(spokeAddr, address(reserve.hub), reserve.underlying),
      expected,
      'paused by pauseAllReserves'
    );
  }

  function _assertFrozenByBulkLevers(
    ISpoke targetSpoke,
    uint256 targetReserveId,
    bool byFreezeAsset,
    bool byFreezeSpoke
  ) internal view {
    ISpoke.Reserve memory reserve = targetSpoke.getReserve(targetReserveId);
    (bool frozenByFreezeAsset, bool frozenByFreezeSpoke) = spokeConfigurator.getFrozenByBulkLevers(
      address(targetSpoke),
      address(reserve.hub),
      reserve.underlying
    );
    assertEq(frozenByFreezeAsset, byFreezeAsset, 'frozen by freezeAsset');
    assertEq(frozenByFreezeSpoke, byFreezeSpoke, 'frozen by freezeSpoke');
  }

  function _prepareBorrowingReserves(
    uint256 flags
  ) internal returns (BorrowingReserve[] memory reserves) {
    uint256 targetId = _usdyReserveId(spoke1);
    uint256 otherId = targetId == 0 ? 1 : 0;

    vm.startPrank(SPOKE_CONFIGURATOR_ADMIN);
    spokeConfigurator.updateBorrowable(spokeAddr, hubAddr, address(tokenList.usdy), flags & 1 != 0);
    spokeConfigurator.updateBorrowable(
      address(spoke2),
      hubAddr,
      address(tokenList.usdy),
      flags & 2 != 0
    );
    spokeConfigurator.updateBorrowable(
      spokeAddr,
      hubAddr,
      spoke1.getReserve(otherId).underlying,
      flags & 4 != 0
    );
    vm.stopPrank();

    uint256 reserveCount = spoke1.getReserveCount();
    reserves = new BorrowingReserve[](reserveCount + 3);
    reserves[0] = _borrowingReserve(spoke1, targetId);
    reserves[1] = _borrowingReserve(spoke2, _usdyReserveId(spoke2));
    uint256 index = 2;
    for (uint256 id; id < reserveCount; ++id) {
      if (id != targetId) reserves[index++] = _borrowingReserve(spoke1, id);
    }
    reserves[index++] = _borrowingReserve(spoke2, _wethReserveId(spoke2));
    reserves[index] = _borrowingReserve(spoke3, _wethReserveId(spoke3));
  }

  function _borrowingReserve(
    ISpoke market,
    uint256 id
  ) private view returns (BorrowingReserve memory) {
    return BorrowingReserve(market, id, _latestKey(market, id), market.getReserveConfig(id));
  }

  function _assertBorrowingDisabledAndRestore(
    BorrowingReserve[] memory reserves,
    uint256 scopeSize
  ) internal {
    Vm.Log[] memory logs = vm.getRecordedLogs();
    uint256 expectedEvents;
    for (uint256 i; i < reserves.length; ++i) {
      BorrowingReserve memory before = reserves[i];
      ISpoke.ReserveConfig memory afterConfig = before.market.getReserveConfig(before.id);
      bool changed = i < scopeSize && before.config.borrowable;
      assertEq(afterConfig.borrowable, before.config.borrowable && !changed, 'borrowable');
      afterConfig.borrowable = before.config.borrowable;
      assertEq(afterConfig, before.config);
      assertEq(_latestKey(before.market, before.id), before.configKey, 'dynamic config key');
      if (changed) ++expectedEvents;
    }

    uint256 eventCount;
    for (uint256 i; i < logs.length; ++i) {
      Vm.Log memory entry = logs[i];
      if (entry.emitter != address(spokeConfigurator)) continue;
      assertEq(entry.topics[0], ISpokeConfigurator.ReserveBorrowableUpdated.selector);
      ISpoke market = ISpoke(address(uint160(uint256(entry.topics[1]))));
      address hub = address(uint160(uint256(entry.topics[2])));
      address asset = address(uint160(uint256(entry.topics[3])));
      (uint256 id, bool oldBorrowable, bool newBorrowable) = abi.decode(
        entry.data,
        (uint256, bool, bool)
      );
      assertTrue(market == spoke1 || (scopeSize == 2 && market == spoke2), 'event spoke');
      assertEq(hub, hubAddr, 'event hub');
      assertEq(asset, address(tokenList.usdy), 'event asset');
      assertEq(id, _usdyReserveId(market), 'event reserve id');
      assertTrue(oldBorrowable, 'old borrowable');
      assertFalse(newBorrowable, 'new borrowable');
      assertFalse(market.getReserveConfig(id).borrowable, 'duplicate borrowable event');
      vm.prank(SPOKE_CONFIGURATOR_ADMIN);
      spokeConfigurator.updateBorrowable(address(market), hub, asset, oldBorrowable);
      ++eventCount;
    }
    assertEq(eventCount, expectedEvents, 'borrowable event count');
    for (uint256 i; i < reserves.length; ++i) {
      BorrowingReserve memory before = reserves[i];
      assertEq(before.market.getReserveConfig(before.id).borrowable, before.config.borrowable);
    }
  }
}

contract SpokeConfiguratorTest is SpokeConfiguratorBaseTest {
  using SafeCast for uint256;

  function test_updateReservePriceSource_revertsWith_AccessManagedUnauthorized() public {
    vm.expectRevert(
      abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, alice)
    );
    vm.prank(alice);
    spokeConfigurator.updateReservePriceSource(spokeAddr, hubAddr, underlying, address(0));
  }

  function test_updateReservePriceSource() public {
    address newPriceSource = _deployMockPriceFeed(spoke, 1000e8);
    address oldPriceSource = IAaveOracle(spoke.ORACLE()).getReserveSource(reserveId);

    vm.recordLogs();
    vm.expectCall(
      spokeAddr,
      abi.encodeCall(ISpoke.updateReservePriceSource, (reserveId, newPriceSource))
    );
    vm.expectEmit(address(spoke));
    emit ISpoke.UpdateReservePriceSource(reserveId, newPriceSource);
    vm.expectEmit(address(spokeConfigurator));
    emit ISpokeConfigurator.ReservePriceSourceUpdated(
      spokeAddr,
      hubAddr,
      underlying,
      reserveId,
      oldPriceSource,
      newPriceSource
    );
    vm.prank(SPOKE_CONFIGURATOR_ADMIN);
    spokeConfigurator.updateReservePriceSource(spokeAddr, hubAddr, underlying, newPriceSource);

    assertEq(_configuratorLogCount(), 1);
    assertEq(IAaveOracle(spoke.ORACLE()).getReserveSource(reserveId), newPriceSource);
  }

  function test_updateLiquidationTargetHealthFactor_revertsWith_AccessManagedUnauthorized() public {
    vm.expectRevert(
      abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, alice)
    );
    vm.prank(alice);
    spokeConfigurator.updateLiquidationTargetHealthFactor(spokeAddr, 0);
  }

  function test_updateLiquidationTargetHealthFactor() public {
    uint128 newTargetHealthFactor = HEALTH_FACTOR_LIQUIDATION_THRESHOLD * 2;

    ISpoke.LiquidationConfig memory expectedLiquidationConfig = spoke.getLiquidationConfig();
    uint256 oldTargetHealthFactor = expectedLiquidationConfig.targetHealthFactor;
    expectedLiquidationConfig.targetHealthFactor = newTargetHealthFactor;

    vm.recordLogs();
    vm.expectCall(
      spokeAddr,
      abi.encodeCall(ISpoke.updateLiquidationConfig, (expectedLiquidationConfig))
    );
    vm.expectEmit(address(spoke));
    emit ISpoke.UpdateLiquidationConfig(expectedLiquidationConfig);
    vm.expectEmit(address(spokeConfigurator));
    emit ISpokeConfigurator.LiquidationTargetHealthFactorUpdated(
      spokeAddr,
      oldTargetHealthFactor,
      newTargetHealthFactor
    );
    vm.prank(SPOKE_CONFIGURATOR_ADMIN);
    spokeConfigurator.updateLiquidationTargetHealthFactor(spokeAddr, newTargetHealthFactor);

    assertEq(_configuratorLogCount(), 1);
    assertEq(spoke.getLiquidationConfig(), expectedLiquidationConfig);
  }

  function test_updateHealthFactorForMaxBonus_revertsWith_AccessManagedUnauthorized() public {
    vm.expectRevert(
      abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, alice)
    );
    vm.prank(alice);
    spokeConfigurator.updateHealthFactorForMaxBonus(spokeAddr, 0);
  }

  function test_updateHealthFactorForMaxBonus() public {
    uint64 newHealthFactorForMaxBonus = HEALTH_FACTOR_LIQUIDATION_THRESHOLD / 2;

    ISpoke.LiquidationConfig memory expectedLiquidationConfig = spoke.getLiquidationConfig();
    uint256 oldHealthFactorForMaxBonus = expectedLiquidationConfig.healthFactorForMaxBonus;
    expectedLiquidationConfig.healthFactorForMaxBonus = newHealthFactorForMaxBonus;

    vm.recordLogs();
    vm.expectCall(
      spokeAddr,
      abi.encodeCall(ISpoke.updateLiquidationConfig, (expectedLiquidationConfig))
    );
    vm.expectEmit(address(spoke));
    emit ISpoke.UpdateLiquidationConfig(expectedLiquidationConfig);
    vm.expectEmit(address(spokeConfigurator));
    emit ISpokeConfigurator.HealthFactorForMaxBonusUpdated(
      spokeAddr,
      oldHealthFactorForMaxBonus,
      newHealthFactorForMaxBonus
    );
    vm.prank(SPOKE_CONFIGURATOR_ADMIN);
    spokeConfigurator.updateHealthFactorForMaxBonus(spokeAddr, newHealthFactorForMaxBonus);

    assertEq(_configuratorLogCount(), 1);
    assertEq(spoke.getLiquidationConfig().healthFactorForMaxBonus, newHealthFactorForMaxBonus);
  }

  function test_updateLiquidationBonusFactor_revertsWith_AccessManagedUnauthorized() public {
    vm.expectRevert(
      abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, alice)
    );
    vm.prank(alice);
    spokeConfigurator.updateLiquidationBonusFactor(spokeAddr, 0);
  }

  function test_updateLiquidationBonusFactor() public {
    uint16 newLiquidationBonusFactor = PercentageMath.PERCENTAGE_FACTOR.toUint16() / 2;

    ISpoke.LiquidationConfig memory expectedLiquidationConfig = spoke.getLiquidationConfig();
    uint256 oldLiquidationBonusFactor = expectedLiquidationConfig.liquidationBonusFactor;
    expectedLiquidationConfig.liquidationBonusFactor = newLiquidationBonusFactor;

    vm.recordLogs();
    vm.expectCall(
      spokeAddr,
      abi.encodeCall(ISpoke.updateLiquidationConfig, (expectedLiquidationConfig))
    );
    vm.expectEmit(address(spoke));
    emit ISpoke.UpdateLiquidationConfig(expectedLiquidationConfig);
    vm.expectEmit(address(spokeConfigurator));
    emit ISpokeConfigurator.LiquidationBonusFactorUpdated(
      spokeAddr,
      oldLiquidationBonusFactor,
      newLiquidationBonusFactor
    );
    vm.prank(SPOKE_CONFIGURATOR_ADMIN);
    spokeConfigurator.updateLiquidationBonusFactor(spokeAddr, newLiquidationBonusFactor);

    assertEq(_configuratorLogCount(), 1);
    assertEq(spoke.getLiquidationConfig(), expectedLiquidationConfig);
  }

  function test_updateLiquidationConfig_revertsWith_AccessManagedUnauthorized() public {
    vm.expectRevert(
      abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, alice)
    );
    vm.prank(alice);
    spokeConfigurator.updateLiquidationConfig(
      spokeAddr,
      ISpoke.LiquidationConfig({
        targetHealthFactor: 0,
        healthFactorForMaxBonus: 0,
        liquidationBonusFactor: 0
      })
    );
  }

  function test_updateLiquidationConfig() public {
    ISpoke.LiquidationConfig memory oldLiquidationConfig = spoke.getLiquidationConfig();
    ISpoke.LiquidationConfig memory newLiquidationConfig = ISpoke.LiquidationConfig({
      targetHealthFactor: HEALTH_FACTOR_LIQUIDATION_THRESHOLD * 2,
      healthFactorForMaxBonus: HEALTH_FACTOR_LIQUIDATION_THRESHOLD / 2,
      liquidationBonusFactor: PercentageMath.PERCENTAGE_FACTOR.toUint16() / 2
    });

    vm.recordLogs();
    vm.expectCall(
      spokeAddr,
      abi.encodeCall(ISpoke.updateLiquidationConfig, (newLiquidationConfig))
    );
    vm.expectEmit(address(spoke));
    emit ISpoke.UpdateLiquidationConfig(newLiquidationConfig);
    vm.expectEmit(address(spokeConfigurator));
    emit ISpokeConfigurator.LiquidationTargetHealthFactorUpdated(
      spokeAddr,
      oldLiquidationConfig.targetHealthFactor,
      newLiquidationConfig.targetHealthFactor
    );
    vm.expectEmit(address(spokeConfigurator));
    emit ISpokeConfigurator.HealthFactorForMaxBonusUpdated(
      spokeAddr,
      oldLiquidationConfig.healthFactorForMaxBonus,
      newLiquidationConfig.healthFactorForMaxBonus
    );
    vm.expectEmit(address(spokeConfigurator));
    emit ISpokeConfigurator.LiquidationBonusFactorUpdated(
      spokeAddr,
      oldLiquidationConfig.liquidationBonusFactor,
      newLiquidationConfig.liquidationBonusFactor
    );
    vm.prank(SPOKE_CONFIGURATOR_ADMIN);
    spokeConfigurator.updateLiquidationConfig(spokeAddr, newLiquidationConfig);

    assertEq(_configuratorLogCount(), 3);
    assertEq(spoke.getLiquidationConfig(), newLiquidationConfig);
  }

  function test_addReserve_revertsWith_AccessManagedUnauthorized() public {
    vm.expectRevert(
      abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, alice)
    );
    vm.prank(alice);
    spokeConfigurator.addReserve({
      spoke: spokeAddr,
      hub: hubAddr,
      underlying: address(tokenList.usdz),
      priceSource: address(0),
      config: _getDefaultReserveConfig(15_00),
      dynamicConfig: ISpoke.DynamicReserveConfig({
        collateralFactor: 80_00,
        maxLiquidationBonus: 100_00,
        liquidationFee: 0
      })
    });
  }

  function test_addReserve_revertsWith_AssetNotListed() public {
    address newPriceSource = _deployMockPriceFeed(spoke, 1000e8);
    vm.expectRevert(IHub.AssetNotListed.selector, hubAddr);
    vm.prank(SPOKE_CONFIGURATOR_ADMIN);
    spokeConfigurator.addReserve({
      spoke: spokeAddr,
      hub: hubAddr,
      underlying: unlistedUnderlying,
      priceSource: newPriceSource,
      config: _getDefaultReserveConfig(15_00),
      dynamicConfig: ISpoke.DynamicReserveConfig({
        collateralFactor: 80_00,
        maxLiquidationBonus: 100_00,
        liquidationFee: 0
      })
    });
  }

  function test_addReserve() public {
    uint256 expectedReserveId = spoke.getReserveCount();
    address usdz = address(tokenList.usdz);

    address newPriceSource = _deployMockPriceFeed(spoke, 1000e8);
    ISpoke.ReserveConfig memory config = _getDefaultReserveConfig(15_00);
    ISpoke.DynamicReserveConfig memory dynamicConfig = ISpoke.DynamicReserveConfig({
      collateralFactor: 80_00,
      maxLiquidationBonus: 100_00,
      liquidationFee: 0
    });

    vm.recordLogs();
    vm.expectCall(
      spokeAddr,
      abi.encodeCall(
        ISpoke.addReserve,
        (hubAddr, usdzAssetId, newPriceSource, config, dynamicConfig)
      )
    );
    vm.expectEmit(address(spoke));
    emit ISpoke.AddReserve(expectedReserveId, usdzAssetId, hubAddr);
    vm.expectEmit(address(spoke));
    emit ISpoke.UpdateReserveConfig(expectedReserveId, config);
    vm.expectEmit(address(spoke));
    emit ISpoke.AddDynamicReserveConfig(expectedReserveId, 0, dynamicConfig);
    vm.expectEmit(address(spokeConfigurator));
    emit ISpokeConfigurator.ReservePriceSourceUpdated(
      spokeAddr,
      hubAddr,
      usdz,
      expectedReserveId,
      address(0),
      newPriceSource
    );
    vm.expectEmit(address(spokeConfigurator));
    emit ISpokeConfigurator.ReservePausedUpdated(
      spokeAddr,
      hubAddr,
      usdz,
      expectedReserveId,
      false,
      config.paused
    );
    vm.expectEmit(address(spokeConfigurator));
    emit ISpokeConfigurator.ReserveFrozenUpdated(
      spokeAddr,
      hubAddr,
      usdz,
      expectedReserveId,
      false,
      config.frozen
    );
    vm.expectEmit(address(spokeConfigurator));
    emit ISpokeConfigurator.ReserveBorrowableUpdated(
      spokeAddr,
      hubAddr,
      usdz,
      expectedReserveId,
      false,
      config.borrowable
    );
    vm.expectEmit(address(spokeConfigurator));
    emit ISpokeConfigurator.ReserveReceiveSharesEnabledUpdated(
      spokeAddr,
      hubAddr,
      usdz,
      expectedReserveId,
      false,
      config.receiveSharesEnabled
    );
    vm.expectEmit(address(spokeConfigurator));
    emit ISpokeConfigurator.ReserveCollateralRiskUpdated(
      spokeAddr,
      hubAddr,
      usdz,
      expectedReserveId,
      0,
      config.collateralRisk
    );
    vm.expectEmit(address(spokeConfigurator));
    emit ISpokeConfigurator.CollateralFactorUpdated(
      spokeAddr,
      hubAddr,
      usdz,
      expectedReserveId,
      0,
      0,
      0,
      dynamicConfig.collateralFactor
    );
    vm.expectEmit(address(spokeConfigurator));
    emit ISpokeConfigurator.MaxLiquidationBonusUpdated(
      spokeAddr,
      hubAddr,
      usdz,
      expectedReserveId,
      0,
      0,
      0,
      dynamicConfig.maxLiquidationBonus
    );
    vm.expectEmit(address(spokeConfigurator));
    emit ISpokeConfigurator.LiquidationFeeUpdated(
      spokeAddr,
      hubAddr,
      usdz,
      expectedReserveId,
      0,
      0,
      0,
      dynamicConfig.liquidationFee
    );
    vm.prank(SPOKE_CONFIGURATOR_ADMIN);
    uint256 actualReserveId = spokeConfigurator.addReserve({
      spoke: spokeAddr,
      hub: hubAddr,
      underlying: usdz,
      priceSource: newPriceSource,
      config: config,
      dynamicConfig: dynamicConfig
    });

    assertEq(_configuratorLogCount(), 9);
    assertEq(actualReserveId, expectedReserveId);
    assertEq(spoke.getReserveId(hubAddr, usdzAssetId), expectedReserveId);
    _assertSavedCollateralFactor(spoke, expectedReserveId, 0, false, false, false);
  }

  function test_updatePaused_revertsWith_AccessManagedUnauthorized() public {
    vm.expectRevert(
      abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, alice)
    );
    vm.prank(alice);
    spokeConfigurator.updatePaused(spokeAddr, hubAddr, underlying, true);
  }

  function test_updatePaused() public {
    ISpoke.ReserveConfig memory expectedReserveConfig = spoke.getReserveConfig(reserveId);

    for (uint256 i = 0; i < 2; i += 1) {
      bool oldPaused = expectedReserveConfig.paused;
      expectedReserveConfig.paused = (i == 0) ? false : true;

      vm.recordLogs();
      vm.expectCall(
        spokeAddr,
        abi.encodeCall(ISpoke.updateReserveConfig, (reserveId, expectedReserveConfig))
      );
      vm.expectEmit(address(spoke));
      emit ISpoke.UpdateReserveConfig(reserveId, expectedReserveConfig);
      vm.expectEmit(address(spokeConfigurator));
      emit ISpokeConfigurator.ReservePausedUpdated(
        spokeAddr,
        hubAddr,
        underlying,
        reserveId,
        oldPaused,
        expectedReserveConfig.paused
      );
      vm.prank(SPOKE_CONFIGURATOR_ADMIN);
      spokeConfigurator.updatePaused(spokeAddr, hubAddr, underlying, expectedReserveConfig.paused);

      assertEq(_configuratorLogCount(), 1);
      assertEq(spoke.getReserveConfig(reserveId), expectedReserveConfig);
    }
  }

  function test_updateFrozen_revertsWith_AccessManagedUnauthorized() public {
    vm.expectRevert(
      abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, alice)
    );
    vm.prank(alice);
    spokeConfigurator.updateFrozen(spokeAddr, hubAddr, underlying, true);
  }

  function test_updateFrozen() public {
    ISpoke.ReserveConfig memory expectedReserveConfig = spoke.getReserveConfig(reserveId);
    uint32 latestKeyBefore = _latestKey(spoke, reserveId);

    for (uint256 i = 0; i < 2; i += 1) {
      bool oldFrozen = expectedReserveConfig.frozen;
      expectedReserveConfig.frozen = (i == 0) ? false : true;

      vm.recordLogs();
      vm.expectCall(
        spokeAddr,
        abi.encodeCall(ISpoke.updateReserveConfig, (reserveId, expectedReserveConfig))
      );
      vm.expectEmit(address(spoke));
      emit ISpoke.UpdateReserveConfig(reserveId, expectedReserveConfig);
      _expectReserveFrozenUpdated(spoke, reserveId, oldFrozen, expectedReserveConfig.frozen);
      vm.prank(SPOKE_CONFIGURATOR_ADMIN);
      spokeConfigurator.updateFrozen(spokeAddr, hubAddr, underlying, expectedReserveConfig.frozen);

      assertEq(_configuratorLogCount(), 1);
      assertEq(spoke.getReserveConfig(reserveId), expectedReserveConfig);
      assertEq(_latestKey(spoke, reserveId), latestKeyBefore);
    }
  }

  function test_updateBorrowable_revertsWith_AccessManagedUnauthorized() public {
    vm.expectRevert(
      abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, alice)
    );
    vm.prank(alice);
    spokeConfigurator.updateBorrowable(spokeAddr, hubAddr, underlying, true);
  }

  function test_updateBorrowable() public {
    ISpoke.ReserveConfig memory expectedReserveConfig = spoke.getReserveConfig(reserveId);

    for (uint256 i = 0; i < 2; i += 1) {
      bool oldBorrowable = expectedReserveConfig.borrowable;
      expectedReserveConfig.borrowable = (i == 0) ? false : true;

      vm.recordLogs();
      vm.expectCall(
        spokeAddr,
        abi.encodeCall(ISpoke.updateReserveConfig, (reserveId, expectedReserveConfig))
      );
      vm.expectEmit(address(spoke));
      emit ISpoke.UpdateReserveConfig(reserveId, expectedReserveConfig);
      vm.expectEmit(address(spokeConfigurator));
      emit ISpokeConfigurator.ReserveBorrowableUpdated(
        spokeAddr,
        hubAddr,
        underlying,
        reserveId,
        oldBorrowable,
        expectedReserveConfig.borrowable
      );
      vm.prank(SPOKE_CONFIGURATOR_ADMIN);
      spokeConfigurator.updateBorrowable(
        spokeAddr,
        hubAddr,
        underlying,
        expectedReserveConfig.borrowable
      );

      assertEq(_configuratorLogCount(), 1);
      assertEq(spoke.getReserveConfig(reserveId), expectedReserveConfig);
    }
  }

  function test_updateReceiveSharesEnabled_revertsWith_AccessManagedUnauthorized() public {
    vm.expectRevert(
      abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, alice)
    );
    vm.prank(alice);
    spokeConfigurator.updateReceiveSharesEnabled(spokeAddr, hubAddr, underlying, false);
  }

  function test_updateReceiveSharesEnabled() public {
    ISpoke.ReserveConfig memory expectedReserveConfig = spoke.getReserveConfig(reserveId);

    for (uint256 i = 0; i < 2; i += 1) {
      bool oldReceiveSharesEnabled = expectedReserveConfig.receiveSharesEnabled;
      expectedReserveConfig.receiveSharesEnabled = (i == 0) ? false : true;

      vm.recordLogs();
      vm.expectCall(
        spokeAddr,
        abi.encodeCall(ISpoke.updateReserveConfig, (reserveId, expectedReserveConfig))
      );
      vm.expectEmit(address(spoke));
      emit ISpoke.UpdateReserveConfig(reserveId, expectedReserveConfig);
      vm.expectEmit(address(spokeConfigurator));
      emit ISpokeConfigurator.ReserveReceiveSharesEnabledUpdated(
        spokeAddr,
        hubAddr,
        underlying,
        reserveId,
        oldReceiveSharesEnabled,
        expectedReserveConfig.receiveSharesEnabled
      );
      vm.prank(SPOKE_CONFIGURATOR_ADMIN);
      spokeConfigurator.updateReceiveSharesEnabled(
        spokeAddr,
        hubAddr,
        underlying,
        expectedReserveConfig.receiveSharesEnabled
      );

      assertEq(_configuratorLogCount(), 1);
      assertEq(spoke.getReserveConfig(reserveId), expectedReserveConfig);
    }
  }

  function test_updateCollateralRisk_revertsWith_AccessManagedUnauthorized() public {
    vm.expectRevert(
      abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, alice)
    );
    vm.prank(alice);
    spokeConfigurator.updateCollateralRisk(spokeAddr, hubAddr, underlying, 0);
  }

  function test_updateCollateralRisk() public {
    uint24 newCollateralRisk = MAX_ALLOWED_COLLATERAL_RISK / 2;

    ISpoke.ReserveConfig memory expectedReserveConfig = spoke.getReserveConfig(reserveId);
    uint256 oldCollateralRisk = expectedReserveConfig.collateralRisk;
    expectedReserveConfig.collateralRisk = newCollateralRisk;

    vm.recordLogs();
    vm.expectCall(
      spokeAddr,
      abi.encodeCall(ISpoke.updateReserveConfig, (reserveId, expectedReserveConfig))
    );
    vm.expectEmit(address(spoke));
    emit ISpoke.UpdateReserveConfig(reserveId, expectedReserveConfig);
    vm.expectEmit(address(spokeConfigurator));
    emit ISpokeConfigurator.ReserveCollateralRiskUpdated(
      spokeAddr,
      hubAddr,
      underlying,
      reserveId,
      oldCollateralRisk,
      newCollateralRisk
    );
    vm.prank(SPOKE_CONFIGURATOR_ADMIN);
    spokeConfigurator.updateCollateralRisk(spokeAddr, hubAddr, underlying, newCollateralRisk);

    assertEq(_configuratorLogCount(), 1);
    assertEq(spoke.getReserveConfig(reserveId), expectedReserveConfig);
  }

  function test_addCollateralFactor_revertsWith_AccessManagedUnauthorized() public {
    vm.expectRevert(
      abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, alice)
    );
    vm.prank(alice);
    spokeConfigurator.addCollateralFactor(spokeAddr, hubAddr, underlying, 0);
  }

  function test_addCollateralFactor() public {
    uint16 newCollateralFactor = PercentageMath.PERCENTAGE_FACTOR.toUint16() / 2;

    uint32 oldConfigKey = _latestKey(spoke, reserveId);
    ISpoke.DynamicReserveConfig memory oldDynamicReserveConfig = _getLatestDynamicReserveConfig(
      spoke,
      reserveId
    );
    ISpoke.DynamicReserveConfig
      memory expectedDynamicReserveConfig = _getLatestDynamicReserveConfig(spoke, reserveId);
    expectedDynamicReserveConfig.collateralFactor = newCollateralFactor;

    uint32 expectedConfigKey = _nextDynamicConfigKey(spoke, reserveId);

    vm.recordLogs();
    vm.expectCall(
      spokeAddr,
      abi.encodeCall(ISpoke.addDynamicReserveConfig, (reserveId, expectedDynamicReserveConfig))
    );
    vm.expectEmit(address(spoke));
    emit ISpoke.AddDynamicReserveConfig(reserveId, expectedConfigKey, expectedDynamicReserveConfig);
    _expectDynamicConfigUpdated(
      spoke,
      reserveId,
      oldConfigKey,
      expectedConfigKey,
      oldDynamicReserveConfig,
      expectedDynamicReserveConfig
    );
    vm.prank(SPOKE_CONFIGURATOR_ADMIN);
    uint32 dynamicConfigKey = spokeConfigurator.addCollateralFactor(
      spokeAddr,
      hubAddr,
      underlying,
      newCollateralFactor
    );

    assertEq(_configuratorLogCount(), 3);
    assertEq(dynamicConfigKey, expectedConfigKey);
    assertEq(spoke.getReserve(reserveId).dynamicConfigKey, expectedConfigKey);
    assertEq(_getLatestDynamicReserveConfig(spoke, reserveId), expectedDynamicReserveConfig);
    assertEq(_savedKey(spoke, reserveId), 0);
  }

  function test_updateCollateralFactor_revertsWith_AccessManagedUnauthorized() public {
    vm.expectRevert(
      abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, alice)
    );
    vm.prank(alice);
    spokeConfigurator.updateCollateralFactor(spokeAddr, hubAddr, underlying, 0, 0);
  }

  function test_updateCollateralFactor() public {
    uint16 newCollateralFactor = PercentageMath.PERCENTAGE_FACTOR.toUint16() / 4;

    uint32 dynamicConfigKey = 0;

    ISpoke.DynamicReserveConfig memory oldDynamicReserveConfig = spoke.getDynamicReserveConfig(
      reserveId,
      dynamicConfigKey
    );
    ISpoke.DynamicReserveConfig memory expectedDynamicReserveConfig = spoke.getDynamicReserveConfig(
      reserveId,
      dynamicConfigKey
    );
    expectedDynamicReserveConfig.collateralFactor = newCollateralFactor;

    vm.recordLogs();
    vm.expectCall(
      spokeAddr,
      abi.encodeCall(
        ISpoke.updateDynamicReserveConfig,
        (reserveId, dynamicConfigKey, expectedDynamicReserveConfig)
      )
    );
    vm.expectEmit(address(spoke));
    emit ISpoke.UpdateDynamicReserveConfig(
      reserveId,
      dynamicConfigKey,
      expectedDynamicReserveConfig
    );
    vm.expectEmit(address(spokeConfigurator));
    emit ISpokeConfigurator.CollateralFactorUpdated(
      spokeAddr,
      hubAddr,
      underlying,
      reserveId,
      dynamicConfigKey,
      dynamicConfigKey,
      oldDynamicReserveConfig.collateralFactor,
      newCollateralFactor
    );
    vm.prank(SPOKE_CONFIGURATOR_ADMIN);
    spokeConfigurator.updateCollateralFactor(
      spokeAddr,
      hubAddr,
      underlying,
      dynamicConfigKey,
      newCollateralFactor
    );

    assertEq(_configuratorLogCount(), 1);
    assertEq(
      spoke.getDynamicReserveConfig(reserveId, dynamicConfigKey),
      expectedDynamicReserveConfig
    );
  }

  function test_addLiquidationBonus_revertsWith_AccessManagedUnauthorized() public {
    vm.expectRevert(
      abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, alice)
    );
    vm.prank(alice);
    spokeConfigurator.addMaxLiquidationBonus(spokeAddr, hubAddr, underlying, 0);
  }

  function test_addMaxLiquidationBonus() public {
    uint32 newLiquidationBonus = PercentageMath.PERCENTAGE_FACTOR.toUint32() + 1;

    uint32 oldConfigKey = _latestKey(spoke, reserveId);
    ISpoke.DynamicReserveConfig memory oldDynamicReserveConfig = _getLatestDynamicReserveConfig(
      spoke,
      reserveId
    );
    ISpoke.DynamicReserveConfig
      memory expectedDynamicReserveConfig = _getLatestDynamicReserveConfig(spoke, reserveId);
    expectedDynamicReserveConfig.maxLiquidationBonus = newLiquidationBonus;

    uint32 expectedConfigKey = _nextDynamicConfigKey(spoke, reserveId);

    vm.recordLogs();
    vm.expectCall(
      spokeAddr,
      abi.encodeCall(ISpoke.addDynamicReserveConfig, (reserveId, expectedDynamicReserveConfig))
    );
    vm.expectEmit(address(spoke));
    emit ISpoke.AddDynamicReserveConfig(reserveId, expectedConfigKey, expectedDynamicReserveConfig);
    _expectDynamicConfigUpdated(
      spoke,
      reserveId,
      oldConfigKey,
      expectedConfigKey,
      oldDynamicReserveConfig,
      expectedDynamicReserveConfig
    );
    vm.prank(SPOKE_CONFIGURATOR_ADMIN);
    uint32 dynamicConfigKey = spokeConfigurator.addMaxLiquidationBonus(
      spokeAddr,
      hubAddr,
      underlying,
      newLiquidationBonus
    );

    assertEq(_configuratorLogCount(), 3);
    assertEq(dynamicConfigKey, expectedConfigKey);
    assertEq(spoke.getReserve(reserveId).dynamicConfigKey, expectedConfigKey);
    assertEq(_getLatestDynamicReserveConfig(spoke, reserveId), expectedDynamicReserveConfig);
  }

  function test_updateMaxLiquidationBonus_revertsWith_AccessManagedUnauthorized() public {
    vm.expectRevert(
      abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, alice)
    );
    vm.prank(alice);
    spokeConfigurator.updateMaxLiquidationBonus(spokeAddr, hubAddr, underlying, 0, 0);
  }

  function test_updateMaxLiquidationBonus() public {
    uint32 newLiquidationBonus = PercentageMath.PERCENTAGE_FACTOR.toUint32() + 123;

    uint32 dynamicConfigKey = 0;

    ISpoke.DynamicReserveConfig memory oldDynamicReserveConfig = spoke.getDynamicReserveConfig(
      reserveId,
      dynamicConfigKey
    );
    ISpoke.DynamicReserveConfig memory expectedDynamicReserveConfig = spoke.getDynamicReserveConfig(
      reserveId,
      dynamicConfigKey
    );
    expectedDynamicReserveConfig.maxLiquidationBonus = newLiquidationBonus;

    vm.recordLogs();
    vm.expectCall(
      spokeAddr,
      abi.encodeCall(
        ISpoke.updateDynamicReserveConfig,
        (reserveId, dynamicConfigKey, expectedDynamicReserveConfig)
      )
    );
    vm.expectEmit(address(spoke));
    emit ISpoke.UpdateDynamicReserveConfig(
      reserveId,
      dynamicConfigKey,
      expectedDynamicReserveConfig
    );
    vm.expectEmit(address(spokeConfigurator));
    emit ISpokeConfigurator.MaxLiquidationBonusUpdated(
      spokeAddr,
      hubAddr,
      underlying,
      reserveId,
      dynamicConfigKey,
      dynamicConfigKey,
      oldDynamicReserveConfig.maxLiquidationBonus,
      newLiquidationBonus
    );
    vm.prank(SPOKE_CONFIGURATOR_ADMIN);
    spokeConfigurator.updateMaxLiquidationBonus(
      spokeAddr,
      hubAddr,
      underlying,
      dynamicConfigKey,
      newLiquidationBonus
    );

    assertEq(_configuratorLogCount(), 1);
    assertEq(
      spoke.getDynamicReserveConfig(reserveId, dynamicConfigKey),
      expectedDynamicReserveConfig
    );
  }

  function test_addLiquidationFee_revertsWith_AccessManagedUnauthorized() public {
    vm.expectRevert(
      abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, alice)
    );
    vm.prank(alice);
    spokeConfigurator.addLiquidationFee(spokeAddr, hubAddr, underlying, 0);
  }

  function test_addLiquidationFee() public {
    uint16 newLiquidationFee = PercentageMath.PERCENTAGE_FACTOR.toUint16() / 2;

    uint32 oldConfigKey = _latestKey(spoke, reserveId);
    ISpoke.DynamicReserveConfig memory oldDynamicReserveConfig = _getLatestDynamicReserveConfig(
      spoke,
      reserveId
    );
    ISpoke.DynamicReserveConfig
      memory expectedDynamicReserveConfig = _getLatestDynamicReserveConfig(spoke, reserveId);
    expectedDynamicReserveConfig.liquidationFee = newLiquidationFee;

    uint32 expectedConfigKey = _nextDynamicConfigKey(spoke, reserveId);

    vm.recordLogs();
    vm.expectCall(
      spokeAddr,
      abi.encodeCall(ISpoke.addDynamicReserveConfig, (reserveId, expectedDynamicReserveConfig))
    );
    vm.expectEmit(address(spoke));
    emit ISpoke.AddDynamicReserveConfig(reserveId, expectedConfigKey, expectedDynamicReserveConfig);
    _expectDynamicConfigUpdated(
      spoke,
      reserveId,
      oldConfigKey,
      expectedConfigKey,
      oldDynamicReserveConfig,
      expectedDynamicReserveConfig
    );
    vm.prank(SPOKE_CONFIGURATOR_ADMIN);
    uint32 dynamicConfigKey = spokeConfigurator.addLiquidationFee(
      spokeAddr,
      hubAddr,
      underlying,
      newLiquidationFee
    );

    assertEq(_configuratorLogCount(), 3);
    assertEq(dynamicConfigKey, expectedConfigKey);
    assertEq(spoke.getReserve(reserveId).dynamicConfigKey, expectedConfigKey);
    assertEq(_getLatestDynamicReserveConfig(spoke, reserveId), expectedDynamicReserveConfig);
  }

  function test_updateLiquidationFee_revertsWith_AccessManagedUnauthorized() public {
    vm.expectRevert(
      abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, alice)
    );
    vm.prank(alice);
    spokeConfigurator.updateLiquidationFee(spokeAddr, hubAddr, underlying, 0, 0);
  }

  function test_updateLiquidationFee() public {
    uint16 newLiquidationFee = PercentageMath.PERCENTAGE_FACTOR.toUint16() / 4;

    uint32 dynamicConfigKey = 0;

    ISpoke.DynamicReserveConfig memory oldDynamicReserveConfig = spoke.getDynamicReserveConfig(
      reserveId,
      dynamicConfigKey
    );
    ISpoke.DynamicReserveConfig memory expectedDynamicReserveConfig = spoke.getDynamicReserveConfig(
      reserveId,
      dynamicConfigKey
    );
    expectedDynamicReserveConfig.liquidationFee = newLiquidationFee;

    vm.recordLogs();
    vm.expectCall(
      spokeAddr,
      abi.encodeCall(
        ISpoke.updateDynamicReserveConfig,
        (reserveId, dynamicConfigKey, expectedDynamicReserveConfig)
      )
    );
    vm.expectEmit(address(spoke));
    emit ISpoke.UpdateDynamicReserveConfig(
      reserveId,
      dynamicConfigKey,
      expectedDynamicReserveConfig
    );
    vm.expectEmit(address(spokeConfigurator));
    emit ISpokeConfigurator.LiquidationFeeUpdated(
      spokeAddr,
      hubAddr,
      underlying,
      reserveId,
      dynamicConfigKey,
      dynamicConfigKey,
      oldDynamicReserveConfig.liquidationFee,
      newLiquidationFee
    );
    vm.prank(SPOKE_CONFIGURATOR_ADMIN);
    spokeConfigurator.updateLiquidationFee(
      spokeAddr,
      hubAddr,
      underlying,
      dynamicConfigKey,
      newLiquidationFee
    );

    assertEq(_configuratorLogCount(), 1);
    assertEq(
      spoke.getDynamicReserveConfig(reserveId, dynamicConfigKey),
      expectedDynamicReserveConfig
    );
  }

  function test_addDynamicReserveConfig_revertsWith_AccessManagedUnauthorized() public {
    vm.expectRevert(
      abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, alice)
    );
    vm.prank(alice);
    spokeConfigurator.addDynamicReserveConfig(
      spokeAddr,
      hubAddr,
      underlying,
      ISpoke.DynamicReserveConfig({
        collateralFactor: 20_00,
        maxLiquidationBonus: 130_00,
        liquidationFee: 15_00
      })
    );
  }

  function test_addDynamicReserveConfig() public {
    ISpoke.DynamicReserveConfig memory newDynamicReserveConfig = ISpoke.DynamicReserveConfig({
      collateralFactor: 20_00,
      maxLiquidationBonus: 130_00,
      liquidationFee: 15_00
    });

    uint32 oldConfigKey = _latestKey(spoke, reserveId);
    ISpoke.DynamicReserveConfig memory oldDynamicReserveConfig = _getLatestDynamicReserveConfig(
      spoke,
      reserveId
    );
    uint32 expectedConfigKey = _nextDynamicConfigKey(spoke, reserveId);

    vm.recordLogs();
    vm.expectCall(
      spokeAddr,
      abi.encodeCall(ISpoke.addDynamicReserveConfig, (reserveId, newDynamicReserveConfig))
    );
    vm.expectEmit(address(spoke));
    emit ISpoke.AddDynamicReserveConfig(reserveId, expectedConfigKey, newDynamicReserveConfig);
    _expectDynamicConfigUpdated(
      spoke,
      reserveId,
      oldConfigKey,
      expectedConfigKey,
      oldDynamicReserveConfig,
      newDynamicReserveConfig
    );
    vm.prank(SPOKE_CONFIGURATOR_ADMIN);
    uint32 actualConfigKey = spokeConfigurator.addDynamicReserveConfig(
      spokeAddr,
      hubAddr,
      underlying,
      newDynamicReserveConfig
    );

    assertEq(_configuratorLogCount(), 3);
    assertEq(_getLatestDynamicReserveConfig(spoke, reserveId), newDynamicReserveConfig);
    assertEq(actualConfigKey, expectedConfigKey);
  }

  function test_updateDynamicReserveConfig_revertsWith_AccessManagedUnauthorized() public {
    vm.expectRevert(
      abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, alice)
    );
    vm.prank(alice);
    spokeConfigurator.updateDynamicReserveConfig(
      spokeAddr,
      hubAddr,
      underlying,
      0,
      ISpoke.DynamicReserveConfig({
        collateralFactor: 10_00,
        maxLiquidationBonus: 150_00,
        liquidationFee: 12_00
      })
    );
  }

  function test_updateDynamicReserveConfig() public {
    uint256 count = vm.randomUint(1, 50);
    for (uint256 i; i < count; ++i) test_addDynamicReserveConfig();
    assertEq(spoke.getReserve(reserveId).dynamicConfigKey, count);

    ISpoke.DynamicReserveConfig memory newDynamicReserveConfig = ISpoke.DynamicReserveConfig({
      collateralFactor: 10_00,
      maxLiquidationBonus: 150_00,
      liquidationFee: 12_00
    });
    uint16 configKeyToUpdate = vm.randomUint(0, count).toUint16();
    ISpoke.DynamicReserveConfig memory oldDynamicReserveConfig = spoke.getDynamicReserveConfig(
      reserveId,
      configKeyToUpdate
    );

    vm.recordLogs();
    vm.expectCall(
      spokeAddr,
      abi.encodeCall(
        ISpoke.updateDynamicReserveConfig,
        (reserveId, configKeyToUpdate, newDynamicReserveConfig)
      )
    );

    vm.expectEmit(address(spoke));
    emit ISpoke.UpdateDynamicReserveConfig(reserveId, configKeyToUpdate, newDynamicReserveConfig);
    _expectDynamicConfigUpdated(
      spoke,
      reserveId,
      configKeyToUpdate,
      configKeyToUpdate,
      oldDynamicReserveConfig,
      newDynamicReserveConfig
    );
    vm.prank(SPOKE_CONFIGURATOR_ADMIN);
    spokeConfigurator.updateDynamicReserveConfig(
      spokeAddr,
      hubAddr,
      underlying,
      configKeyToUpdate,
      newDynamicReserveConfig
    );

    assertEq(_configuratorLogCount(), 3);
    assertEq(spoke.getDynamicReserveConfig(reserveId, configKeyToUpdate), newDynamicReserveConfig);
  }

  function test_pauseReserve_revertsWith_AccessManagedUnauthorized() public {
    vm.expectRevert(
      abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, alice)
    );
    vm.prank(alice);
    spokeConfigurator.pauseReserve(spokeAddr, hubAddr, underlying);
  }

  function test_pauseReserve() public {
    ISpoke.ReserveConfig memory reserveConfig = spoke.getReserveConfig(reserveId);
    bool oldPaused = reserveConfig.paused;
    reserveConfig.paused = true;

    vm.recordLogs();
    vm.expectCall(
      spokeAddr,
      abi.encodeCall(ISpoke.updateReserveConfig, (reserveId, reserveConfig))
    );
    vm.expectEmit(address(spoke));
    emit ISpoke.UpdateReserveConfig(reserveId, reserveConfig);
    vm.expectEmit(address(spokeConfigurator));
    emit ISpokeConfigurator.ReservePausedUpdated(
      spokeAddr,
      hubAddr,
      underlying,
      reserveId,
      oldPaused,
      true
    );
    vm.prank(SPOKE_CONFIGURATOR_ADMIN);
    spokeConfigurator.pauseReserve(spokeAddr, hubAddr, underlying);

    assertEq(_configuratorLogCount(), 1);
    assertTrue(spoke.getReserveConfig(reserveId).paused);
  }

  function test_pauseReserve_skipsAlreadyPausedReserve() public {
    vm.prank(SPOKE_CONFIGURATOR_ADMIN);
    emergencySteward.pauseAllReserves(spokeAddr);
    ISpoke.ReserveConfig memory reserveConfig = spoke.getReserveConfig(reserveId);
    vm.expectCall(
      spokeAddr,
      abi.encodeCall(ISpoke.updateReserveConfig, (reserveId, reserveConfig)),
      0
    );

    vm.recordLogs();
    vm.prank(SPOKE_CONFIGURATOR_ADMIN);
    spokeConfigurator.pauseReserve(spokeAddr, hubAddr, underlying);

    assertEq(_configuratorLogCount(), 0);
    assertTrue(spoke.getReserveConfig(reserveId).paused);
    assertFalse(spokeConfigurator.getPausedByBulkLevers(spokeAddr, hubAddr, underlying));
  }

  function test_pauseReserveAndZeroCF_revertsWith_AccessManagedUnauthorized() public {
    vm.expectRevert(
      abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, alice)
    );
    vm.prank(alice);
    spokeConfigurator.pauseReserveAndZeroCF(spokeAddr, hubAddr, underlying);
  }

  function test_freezeReserve_revertsWith_AccessManagedUnauthorized() public {
    vm.expectRevert(
      abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, alice)
    );
    vm.prank(alice);
    spokeConfigurator.freezeReserve(spokeAddr, hubAddr, underlying);
  }

  function test_freezeReserve() public {
    ISpoke.ReserveConfig memory reserveConfig = spoke.getReserveConfig(reserveId);
    reserveConfig.frozen = true;
    uint32 oldConfigKey = _latestKey(spoke, reserveId);
    uint32 expectedConfigKey = _nextDynamicConfigKey(spoke, reserveId);
    ISpoke.DynamicReserveConfig memory oldDynamicReserveConfig = _getLatestDynamicReserveConfig(
      spoke,
      reserveId
    );
    ISpoke.DynamicReserveConfig
      memory expectedDynamicReserveConfig = _getLatestDynamicReserveConfig(spoke, reserveId);
    expectedDynamicReserveConfig.collateralFactor = 0;

    vm.recordLogs();
    vm.expectCall(
      spokeAddr,
      abi.encodeCall(ISpoke.updateReserveConfig, (reserveId, reserveConfig))
    );
    vm.expectCall(
      spokeAddr,
      abi.encodeCall(ISpoke.addDynamicReserveConfig, (reserveId, expectedDynamicReserveConfig))
    );
    vm.expectEmit(address(spoke));
    emit ISpoke.UpdateReserveConfig(reserveId, reserveConfig);
    _expectReserveFrozenUpdated(spoke, reserveId, false, true);
    vm.expectEmit(address(spoke));
    emit ISpoke.AddDynamicReserveConfig(reserveId, expectedConfigKey, expectedDynamicReserveConfig);
    _expectDynamicConfigUpdated(
      spoke,
      reserveId,
      oldConfigKey,
      expectedConfigKey,
      oldDynamicReserveConfig,
      expectedDynamicReserveConfig
    );
    _expectSavedDynamicConfigKeyUpdated(spoke, reserveId, 0, oldConfigKey);
    vm.prank(SPOKE_CONFIGURATOR_ADMIN);
    spokeConfigurator.freezeReserve(spokeAddr, hubAddr, underlying);

    assertEq(_configuratorLogCount(), 5);
    assertTrue(spoke.getReserveConfig(reserveId).frozen);
    assertEq(_latestKey(spoke, reserveId), expectedConfigKey);
    assertEq(_getLatestDynamicReserveConfig(spoke, reserveId), expectedDynamicReserveConfig);
    assertEq(_savedKey(spoke, reserveId), oldConfigKey);
  }

  function test_unfreezeReserve_revertsWith_AccessManagedUnauthorized() public {
    vm.expectRevert(
      abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, alice)
    );
    vm.prank(alice);
    spokeConfigurator.unfreezeReserve(spokeAddr, hubAddr, underlying);
  }

  function test_unfreezeReserve() public {
    vm.prank(SPOKE_CONFIGURATOR_ADMIN);
    spokeConfigurator.freezeReserve(spokeAddr, hubAddr, underlying);

    ISpoke.ReserveConfig memory reserveConfig = spoke.getReserveConfig(reserveId);
    reserveConfig.frozen = false;
    uint32 latestKey = _latestKey(spoke, reserveId);
    uint32 savedKey = _savedKey(spoke, reserveId);

    vm.recordLogs();
    vm.expectCall(
      spokeAddr,
      abi.encodeCall(ISpoke.updateReserveConfig, (reserveId, reserveConfig))
    );
    vm.expectEmit(address(spoke));
    emit ISpoke.UpdateReserveConfig(reserveId, reserveConfig);
    _expectReserveFrozenUpdated(spoke, reserveId, true, false);
    vm.prank(SPOKE_CONFIGURATOR_ADMIN);
    spokeConfigurator.unfreezeReserve(spokeAddr, hubAddr, underlying);

    assertEq(_configuratorLogCount(), 1);
    assertEq(spoke.getReserveConfig(reserveId), reserveConfig);
    assertEq(_latestKey(spoke, reserveId), latestKey);
    assertEq(_getLatestDynamicReserveConfig(spoke, reserveId).collateralFactor, 0);
    assertEq(_savedKey(spoke, reserveId), savedKey);
  }

  function test_disableBorrowing_revertsWith_AccessManagedUnauthorized() public {
    vm.expectRevert(
      abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, alice)
    );
    vm.prank(alice);
    spokeConfigurator.disableBorrowing(spokeAddr, hubAddr, underlying);
  }

  function test_disableBorrowing() public {
    ISpoke.ReserveConfig memory reserveConfig = spoke.getReserveConfig(reserveId);
    assertTrue(reserveConfig.borrowable);
    reserveConfig.borrowable = false;
    uint32 oldConfigKey = _latestKey(spoke, reserveId);

    vm.recordLogs();
    vm.expectCall(
      spokeAddr,
      abi.encodeCall(ISpoke.updateReserveConfig, (reserveId, reserveConfig))
    );
    vm.expectEmit(address(spoke));
    emit ISpoke.UpdateReserveConfig(reserveId, reserveConfig);
    vm.expectEmit(address(spokeConfigurator));
    emit ISpokeConfigurator.ReserveBorrowableUpdated(
      spokeAddr,
      hubAddr,
      underlying,
      reserveId,
      true,
      false
    );
    vm.prank(SPOKE_CONFIGURATOR_ADMIN);
    spokeConfigurator.disableBorrowing(spokeAddr, hubAddr, underlying);

    assertEq(_configuratorLogCount(), 1);
    assertEq(spoke.getReserveConfig(reserveId), reserveConfig);
    assertEq(_latestKey(spoke, reserveId), oldConfigKey);
  }

  function test_disableBorrowing_canBeUndoneFromEvents() public {
    address asset = address(tokenList.usdy);
    for (uint256 flags; flags < 8; ++flags) {
      uint256 initial = vm.snapshotState();
      BorrowingReserve[] memory reserves = _prepareBorrowingReserves(flags);
      uint256 beforeUpdate = vm.snapshotState();

      vm.recordLogs();
      vm.prank(SPOKE_CONFIGURATOR_ADMIN);
      spokeConfigurator.disableBorrowing(spokeAddr, hubAddr, asset);
      _assertBorrowingDisabledAndRestore(reserves, 1);

      assertTrue(vm.revertToState(beforeUpdate));
      vm.prank(SPOKE_CONFIGURATOR_ADMIN);
      spokeConfigurator.updateBorrowable(spokeAddr, hubAddr, asset, true);
      assertTrue(spoke.getReserveConfig(reserves[0].id).borrowable);
      assertTrue(vm.revertToStateAndDelete(beforeUpdate));
      vm.prank(SPOKE_CONFIGURATOR_ADMIN);
      spokeConfigurator.updateBorrowable(spokeAddr, hubAddr, asset, false);
      assertFalse(spoke.getReserveConfig(reserves[0].id).borrowable);
      assertTrue(vm.revertToStateAndDelete(initial));
    }
  }

  function test_disableBorrowing_skipsReserveAlreadyNotBorrowable() public {
    vm.prank(SPOKE_CONFIGURATOR_ADMIN);
    spokeConfigurator.updateBorrowable(spokeAddr, hubAddr, underlying, false);
    ISpoke.ReserveConfig memory reserveConfig = spoke.getReserveConfig(reserveId);

    vm.expectCall(
      spokeAddr,
      abi.encodeCall(ISpoke.updateReserveConfig, (reserveId, reserveConfig)),
      0
    );
    vm.recordLogs();
    vm.prank(SPOKE_CONFIGURATOR_ADMIN);
    spokeConfigurator.disableBorrowing(spokeAddr, hubAddr, underlying);

    assertEq(_configuratorLogCount(), 0);
    assertFalse(spoke.getReserveConfig(reserveId).borrowable);
  }

  /// @dev Only new borrows are blocked: existing debt can be repaid, the reserve can still be supplied and
  /// withdrawn, and borrowing resumes once it is re-enabled through `updateBorrowable`.
  function test_disableBorrowing_onlyBlocksNewBorrows() public {
    uint256 daiId = _daiReserveId(spoke);
    address dai = address(tokenList.dai);
    _increaseCollateralSupply(spoke, reserveId, 10e18, bob);
    _increaseCollateralSupply(spoke, daiId, 1_000e18, alice);
    SpokeActions.borrow({
      spoke: spoke,
      reserveId: daiId,
      caller: bob,
      amount: 100e18,
      onBehalfOf: bob
    });

    vm.prank(SPOKE_CONFIGURATOR_ADMIN);
    spokeConfigurator.disableBorrowing(spokeAddr, hubAddr, dai);

    vm.expectRevert(ISpoke.ReserveNotBorrowable.selector);
    SpokeActions.borrow({
      spoke: spoke,
      reserveId: daiId,
      caller: bob,
      amount: 1e18,
      onBehalfOf: bob
    });

    SpokeActions.approve({spoke: spoke, reserveId: daiId, owner: bob, amount: UINT256_MAX});
    SpokeActions.repay({
      spoke: spoke,
      reserveId: daiId,
      caller: bob,
      amount: 50e18,
      onBehalfOf: bob
    });
    _increaseCollateralSupply(spoke, daiId, 10e18, alice);
    SpokeActions.withdraw({
      spoke: spoke,
      reserveId: daiId,
      caller: alice,
      amount: 10e18,
      onBehalfOf: alice
    });

    vm.prank(SPOKE_CONFIGURATOR_ADMIN);
    spokeConfigurator.updateBorrowable(spokeAddr, hubAddr, dai, true);
    SpokeActions.borrow({
      spoke: spoke,
      reserveId: daiId,
      caller: bob,
      amount: 1e18,
      onBehalfOf: bob
    });
  }

  function test_holdPaused_revertsWith_AccessManagedUnauthorized() public {
    vm.expectRevert(
      abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, alice)
    );
    vm.prank(alice);
    spokeConfigurator.holdPaused(spokeAddr, reserveId, BulkLeversMap.SPOKE_MASK);
  }

  function test_releasePaused_revertsWith_AccessManagedUnauthorized() public {
    vm.expectRevert(
      abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, alice)
    );
    vm.prank(alice);
    spokeConfigurator.releasePaused(spokeAddr, reserveId, BulkLeversMap.SPOKE_MASK);
  }

  function test_holdFrozen_revertsWith_AccessManagedUnauthorized() public {
    vm.expectRevert(
      abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, alice)
    );
    vm.prank(alice);
    spokeConfigurator.holdFrozen(spokeAddr, reserveId, BulkLeversMap.SPOKE_MASK);
  }

  function test_releaseFrozen_revertsWith_AccessManagedUnauthorized() public {
    vm.expectRevert(
      abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, alice)
    );
    vm.prank(alice);
    spokeConfigurator.releaseFrozen(spokeAddr, reserveId, BulkLeversMap.SPOKE_MASK);
  }

  function test_holdZeroCollateralFactor_revertsWith_AccessManagedUnauthorized() public {
    vm.expectRevert(
      abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, alice)
    );
    vm.prank(alice);
    spokeConfigurator.holdZeroCollateralFactor(spokeAddr, reserveId, BulkLeversMap.ASSET_MASK);
  }

  function test_releaseZeroCollateralFactor_revertsWith_AccessManagedUnauthorized() public {
    vm.expectRevert(
      abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, alice)
    );
    vm.prank(alice);
    spokeConfigurator.releaseZeroCollateralFactor(spokeAddr, reserveId, BulkLeversMap.ASSET_MASK);
  }

  function test_bulkLeverRecordFunctions_revertsWith_InvalidBulkLeverMask() public {
    vm.startPrank(SPOKE_CONFIGURATOR_ADMIN);
    vm.expectRevert(ISpokeConfigurator.InvalidBulkLeverMask.selector);
    spokeConfigurator.holdPaused(spokeAddr, reserveId, 0);
    vm.expectRevert(ISpokeConfigurator.InvalidBulkLeverMask.selector);
    spokeConfigurator.releasePaused(spokeAddr, reserveId, 0);
    vm.expectRevert(ISpokeConfigurator.InvalidBulkLeverMask.selector);
    spokeConfigurator.holdFrozen(spokeAddr, reserveId, 0);
    vm.expectRevert(ISpokeConfigurator.InvalidBulkLeverMask.selector);
    spokeConfigurator.releaseFrozen(spokeAddr, reserveId, 0);
    vm.expectRevert(ISpokeConfigurator.InvalidBulkLeverMask.selector);
    spokeConfigurator.holdZeroCollateralFactor(spokeAddr, reserveId, 0);
    vm.expectRevert(ISpokeConfigurator.InvalidBulkLeverMask.selector);
    spokeConfigurator.releaseZeroCollateralFactor(spokeAddr, reserveId, 0);
    vm.stopPrank();
  }

  function test_bulkLeverRecordFunctions_revertsWith_ReserveNotListed() public {
    uint256 unlistedReserveId = spoke.getReserveCount();
    vm.startPrank(SPOKE_CONFIGURATOR_ADMIN);
    vm.expectRevert(ISpoke.ReserveNotListed.selector, spokeAddr);
    spokeConfigurator.holdPaused(spokeAddr, unlistedReserveId, BulkLeversMap.SPOKE_MASK);
    vm.expectRevert(ISpoke.ReserveNotListed.selector, spokeAddr);
    spokeConfigurator.releasePaused(spokeAddr, unlistedReserveId, BulkLeversMap.SPOKE_MASK);
    vm.expectRevert(ISpoke.ReserveNotListed.selector, spokeAddr);
    spokeConfigurator.holdFrozen(spokeAddr, unlistedReserveId, BulkLeversMap.SPOKE_MASK);
    vm.expectRevert(ISpoke.ReserveNotListed.selector, spokeAddr);
    spokeConfigurator.releaseFrozen(spokeAddr, unlistedReserveId, BulkLeversMap.SPOKE_MASK);
    vm.expectRevert(ISpoke.ReserveNotListed.selector, spokeAddr);
    spokeConfigurator.holdZeroCollateralFactor(
      spokeAddr,
      unlistedReserveId,
      BulkLeversMap.SPOKE_MASK
    );
    vm.expectRevert(ISpoke.ReserveNotListed.selector, spokeAddr);
    spokeConfigurator.releaseZeroCollateralFactor(
      spokeAddr,
      unlistedReserveId,
      BulkLeversMap.SPOKE_MASK
    );
    vm.stopPrank();
  }

  function test_fuzz_pausedRecordFunctions_revertsWith_InvalidBulkLeverMask(uint8 mask) public {
    vm.assume(mask != BulkLeversMap.SPOKE_MASK);
    vm.startPrank(SPOKE_CONFIGURATOR_ADMIN);
    vm.expectRevert(ISpokeConfigurator.InvalidBulkLeverMask.selector);
    spokeConfigurator.holdPaused(spokeAddr, reserveId, mask);
    vm.expectRevert(ISpokeConfigurator.InvalidBulkLeverMask.selector);
    spokeConfigurator.releasePaused(spokeAddr, reserveId, mask);
    vm.stopPrank();
  }

  function test_fuzz_frozenAndCollateralFactorRecordFunctions_revertsWith_InvalidBulkLeverMask(
    uint8 mask
  ) public {
    vm.assume(mask != BulkLeversMap.ASSET_MASK && mask != BulkLeversMap.SPOKE_MASK);
    vm.startPrank(SPOKE_CONFIGURATOR_ADMIN);
    vm.expectRevert(ISpokeConfigurator.InvalidBulkLeverMask.selector);
    spokeConfigurator.holdFrozen(spokeAddr, reserveId, mask);
    vm.expectRevert(ISpokeConfigurator.InvalidBulkLeverMask.selector);
    spokeConfigurator.releaseFrozen(spokeAddr, reserveId, mask);
    vm.expectRevert(ISpokeConfigurator.InvalidBulkLeverMask.selector);
    spokeConfigurator.holdZeroCollateralFactor(spokeAddr, reserveId, mask);
    vm.expectRevert(ISpokeConfigurator.InvalidBulkLeverMask.selector);
    spokeConfigurator.releaseZeroCollateralFactor(spokeAddr, reserveId, mask);
    vm.stopPrank();
  }

  function test_holdPaused_releasePaused() public {
    vm.expectEmit(address(spokeConfigurator));
    emit ISpokeConfigurator.ReservePausedUpdated(
      spokeAddr,
      hubAddr,
      underlying,
      reserveId,
      false,
      true
    );
    vm.prank(SPOKE_CONFIGURATOR_ADMIN);
    spokeConfigurator.holdPaused(spokeAddr, reserveId, BulkLeversMap.SPOKE_MASK);
    assertTrue(spoke.getReserveConfig(reserveId).paused);
    _assertPausedByBulkLevers(reserveId, true);

    vm.expectEmit(address(spokeConfigurator));
    emit ISpokeConfigurator.ReservePausedUpdated(
      spokeAddr,
      hubAddr,
      underlying,
      reserveId,
      true,
      false
    );
    vm.prank(SPOKE_CONFIGURATOR_ADMIN);
    spokeConfigurator.releasePaused(spokeAddr, reserveId, BulkLeversMap.SPOKE_MASK);
    assertFalse(spoke.getReserveConfig(reserveId).paused);
    _assertPausedByBulkLevers(reserveId, false);
  }

  function test_holdPaused_alreadyPaused_doesNotRecord() public {
    vm.startPrank(SPOKE_CONFIGURATOR_ADMIN);
    spokeConfigurator.pauseReserve(spokeAddr, hubAddr, underlying);
    vm.recordLogs();
    spokeConfigurator.holdPaused(spokeAddr, reserveId, BulkLeversMap.SPOKE_MASK);
    assertEq(_configuratorLogCount(), 0);
    _assertPausedByBulkLevers(reserveId, false);

    // the release finds no record, so the reserve stays paused
    spokeConfigurator.releasePaused(spokeAddr, reserveId, BulkLeversMap.SPOKE_MASK);
    vm.stopPrank();
    assertTrue(spoke.getReserveConfig(reserveId).paused);
  }

  function test_pauseReserveAndZeroCF_clearsBulkLeverRecord() public {
    vm.startPrank(SPOKE_CONFIGURATOR_ADMIN);
    spokeConfigurator.holdPaused(spokeAddr, reserveId, BulkLeversMap.SPOKE_MASK);
    spokeConfigurator.pauseReserveAndZeroCF(spokeAddr, hubAddr, underlying);
    _assertPausedByBulkLevers(reserveId, false);

    // the bulk release no longer holds the reserve, so the direct pause stays
    spokeConfigurator.releasePaused(spokeAddr, reserveId, BulkLeversMap.SPOKE_MASK);
    vm.stopPrank();
    assertTrue(spoke.getReserveConfig(reserveId).paused);
  }

  function test_holdFrozen_releaseFrozen() public {
    vm.prank(SPOKE_CONFIGURATOR_ADMIN);
    spokeConfigurator.holdFrozen(spokeAddr, reserveId, BulkLeversMap.ASSET_MASK);
    assertTrue(spoke.getReserveConfig(reserveId).frozen);
    assertEq(_getLatestDynamicReserveConfig(spoke, reserveId).collateralFactor, 0);
    _assertFrozenByBulkLevers(spoke, reserveId, true, false);

    _expectReserveFrozenUpdated(spoke, reserveId, true, false);
    vm.prank(SPOKE_CONFIGURATOR_ADMIN);
    spokeConfigurator.releaseFrozen(spokeAddr, reserveId, BulkLeversMap.ASSET_MASK);
    assertFalse(spoke.getReserveConfig(reserveId).frozen);
    _assertFrozenByBulkLevers(spoke, reserveId, false, false);
  }

  function test_holdFrozen_alreadyFrozenWithZeroCollateralFactor_doesNotRevertOrRecord() public {
    vm.startPrank(SPOKE_CONFIGURATOR_ADMIN);
    spokeConfigurator.freezeReserve(spokeAddr, hubAddr, underlying);
    vm.recordLogs();
    spokeConfigurator.holdFrozen(spokeAddr, reserveId, BulkLeversMap.ASSET_MASK);
    assertEq(_configuratorLogCount(), 0);
    _assertFrozenByBulkLevers(spoke, reserveId, false, false);

    // the release finds no record, so the reserve stays frozen
    spokeConfigurator.releaseFrozen(spokeAddr, reserveId, BulkLeversMap.ASSET_MASK);
    vm.stopPrank();
    assertTrue(spoke.getReserveConfig(reserveId).frozen);
  }

  function test_releaseFrozen_keepsReserveFrozenWhileAnotherBulkLeverHoldsIt() public {
    vm.startPrank(SPOKE_CONFIGURATOR_ADMIN);
    spokeConfigurator.holdFrozen(spokeAddr, reserveId, BulkLeversMap.ASSET_MASK);
    spokeConfigurator.holdFrozen(spokeAddr, reserveId, BulkLeversMap.SPOKE_MASK);
    _assertFrozenByBulkLevers(spoke, reserveId, true, true);

    spokeConfigurator.releaseFrozen(spokeAddr, reserveId, BulkLeversMap.ASSET_MASK);
    assertTrue(spoke.getReserveConfig(reserveId).frozen);
    _assertFrozenByBulkLevers(spoke, reserveId, false, true);

    spokeConfigurator.releaseFrozen(spokeAddr, reserveId, BulkLeversMap.SPOKE_MASK);
    vm.stopPrank();
    assertFalse(spoke.getReserveConfig(reserveId).frozen);
    _assertFrozenByBulkLevers(spoke, reserveId, false, false);
  }

  function test_freezeReserve_clearsBulkLeverRecord() public {
    vm.startPrank(SPOKE_CONFIGURATOR_ADMIN);
    spokeConfigurator.holdFrozen(spokeAddr, reserveId, BulkLeversMap.SPOKE_MASK);
    spokeConfigurator.unfreezeReserve(spokeAddr, hubAddr, underlying);
    spokeConfigurator.freezeReserve(spokeAddr, hubAddr, underlying);
    _assertFrozenByBulkLevers(spoke, reserveId, false, false);

    // the bulk release no longer holds the reserve, so the direct freeze stays
    spokeConfigurator.releaseFrozen(spokeAddr, reserveId, BulkLeversMap.SPOKE_MASK);
    vm.stopPrank();
    assertTrue(spoke.getReserveConfig(reserveId).frozen);
  }

  function test_updateFrozen_clearsBulkLeverRecord() public {
    vm.startPrank(SPOKE_CONFIGURATOR_ADMIN);
    spokeConfigurator.holdFrozen(spokeAddr, reserveId, BulkLeversMap.SPOKE_MASK);
    _expectReserveFrozenUpdated(spoke, reserveId, true, true);
    spokeConfigurator.updateFrozen(spokeAddr, hubAddr, underlying, true);
    _assertFrozenByBulkLevers(spoke, reserveId, false, false);

    // the bulk release no longer holds the reserve, so the direct freeze stays
    spokeConfigurator.releaseFrozen(spokeAddr, reserveId, BulkLeversMap.SPOKE_MASK);
    vm.stopPrank();
    assertTrue(spoke.getReserveConfig(reserveId).frozen);
  }

  function test_zeroCollateralFactor_revertsWith_AccessManagedUnauthorized() public {
    vm.expectRevert(
      abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, alice)
    );
    vm.prank(alice);
    spokeConfigurator.zeroCollateralFactor(spokeAddr, hubAddr, underlying);
  }

  function test_restoreCollateralFactor_revertsWith_AccessManagedUnauthorized() public {
    vm.expectRevert(
      abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, alice)
    );
    vm.prank(alice);
    spokeConfigurator.restoreCollateralFactor(spokeAddr, hubAddr, underlying);
  }

  function test_updatePositionManager_revertsWith_AccessManagedUnauthorized() public {
    vm.expectRevert(
      abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, alice)
    );
    vm.prank(alice);
    spokeConfigurator.updatePositionManager(spokeAddr, address(0), true);
  }

  function test_updatePositionManager() public {
    address newPositionManager = makeAddr('NEW_POSITION_MANAGER');
    for (uint256 i = 0; i < 2; i += 1) {
      bool active = (i == 0) ? true : false;
      bool oldActive = spoke.isPositionManagerActive(newPositionManager);
      vm.recordLogs();
      vm.expectCall(
        spokeAddr,
        abi.encodeCall(ISpoke.updatePositionManager, (newPositionManager, active))
      );
      vm.expectEmit(address(spoke));
      emit ISpoke.UpdatePositionManager(newPositionManager, active);
      vm.expectEmit(address(spokeConfigurator));
      emit ISpokeConfigurator.PositionManagerUpdated(
        spokeAddr,
        newPositionManager,
        oldActive,
        active
      );
      vm.prank(SPOKE_CONFIGURATOR_ADMIN);
      spokeConfigurator.updatePositionManager(spokeAddr, newPositionManager, active);
      assertEq(_configuratorLogCount(), 1);
      assertEq(spoke.isPositionManagerActive(newPositionManager), active);
    }
  }

  function test_deactivatePositionManager_revertsWith_AccessManagedUnauthorized() public {
    vm.expectRevert(
      abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, alice)
    );
    vm.prank(alice);
    spokeConfigurator.deactivatePositionManager(_allSpokeAddresses(), makeAddr('POSITION_MANAGER'));
  }

  function test_deactivatePositionManager() public {
    address positionManager = makeAddr('POSITION_MANAGER');
    address[] memory spokes = _allSpokeAddresses();
    for (uint256 i; i < spokes.length; ++i) {
      _activatePositionManager(spokes[i], positionManager);
    }

    vm.recordLogs();
    for (uint256 i; i < spokes.length; ++i) {
      vm.expectCall(
        spokes[i],
        abi.encodeCall(ISpoke.updatePositionManager, (positionManager, false))
      );
      vm.expectEmit(spokes[i]);
      emit ISpoke.UpdatePositionManager(positionManager, false);
      vm.expectEmit(address(spokeConfigurator));
      emit ISpokeConfigurator.PositionManagerUpdated(spokes[i], positionManager, true, false);
    }
    vm.prank(SPOKE_CONFIGURATOR_ADMIN);
    spokeConfigurator.deactivatePositionManager(spokes, positionManager);

    assertEq(_configuratorLogCount(), spokes.length);
    for (uint256 i; i < spokes.length; ++i) {
      assertFalse(ISpoke(spokes[i]).isPositionManagerActive(positionManager));
    }
  }

  function test_fuzz_deactivatePositionManager_skipsSpokesWherePositionManagerIsInactive(
    bool[3] memory active
  ) public {
    address positionManager = makeAddr('POSITION_MANAGER');
    address[] memory spokes = _allSpokeAddresses();
    uint256 activeCount;
    for (uint256 i; i < spokes.length; ++i) {
      if (active[i]) {
        _activatePositionManager(spokes[i], positionManager);
        ++activeCount;
      }
    }

    vm.recordLogs();
    for (uint256 i; i < spokes.length; ++i) {
      if (active[i]) {
        vm.expectEmit(address(spokeConfigurator));
        emit ISpokeConfigurator.PositionManagerUpdated(spokes[i], positionManager, true, false);
      } else {
        vm.expectCall(
          spokes[i],
          abi.encodeCall(ISpoke.updatePositionManager, (positionManager, false)),
          0
        );
      }
    }
    vm.prank(SPOKE_CONFIGURATOR_ADMIN);
    spokeConfigurator.deactivatePositionManager(spokes, positionManager);

    assertEq(_configuratorLogCount(), activeCount);
    for (uint256 i; i < spokes.length; ++i) {
      assertFalse(ISpoke(spokes[i]).isPositionManagerActive(positionManager));
    }
  }

  function test_deactivatePositionManager_canBeUndoneFromEvents() public {
    address manager = makeAddr('POSITION_MANAGER');
    address otherManager = makeAddr('OTHER_POSITION_MANAGER');
    address[] memory spokes = _allSpokeAddresses();
    for (uint256 flags; flags < 1 << spokes.length; ++flags) {
      uint256 initial = vm.snapshotState();
      vm.startPrank(SPOKE_CONFIGURATOR_ADMIN);
      for (uint256 i; i < spokes.length; ++i) {
        spokeConfigurator.updatePositionManager(spokes[i], manager, (flags >> i) & 1 != 0);
        spokeConfigurator.updatePositionManager(spokes[i], otherManager, true);
      }
      vm.stopPrank();

      uint256 beforeDeactivate = vm.snapshotState();
      _checkPositionManagerDeactivation(spokes, 2, flags, manager, otherManager);
      assertTrue(vm.revertToState(beforeDeactivate));
      _checkPositionManagerDeactivation(spokes, 3, flags, manager, otherManager);
      assertTrue(vm.revertToState(beforeDeactivate));

      vm.prank(SPOKE_CONFIGURATOR_ADMIN);
      spokeConfigurator.updatePositionManager(spokeAddr, manager, true);
      assertTrue(spoke.isPositionManagerActive(manager));
      assertTrue(vm.revertToStateAndDelete(beforeDeactivate));
      vm.prank(SPOKE_CONFIGURATOR_ADMIN);
      spokeConfigurator.updatePositionManager(spokeAddr, manager, false);
      assertFalse(spoke.isPositionManagerActive(manager));
      assertTrue(vm.revertToStateAndDelete(initial));
    }
  }

  function test_deactivatePositionManager_duplicateSpoke() public {
    address positionManager = makeAddr('POSITION_MANAGER');
    _activatePositionManager(spokeAddr, positionManager);
    address[] memory spokes = new address[](2);
    spokes[0] = spokeAddr;
    spokes[1] = spokeAddr;

    vm.recordLogs();
    vm.prank(SPOKE_CONFIGURATOR_ADMIN);
    spokeConfigurator.deactivatePositionManager(spokes, positionManager);

    assertEq(_configuratorLogCount(), 1);
    assertFalse(spoke.isPositionManagerActive(positionManager));
  }

  function test_deactivatePositionManager_keepsOtherPositionManagersActive() public {
    address positionManager = makeAddr('POSITION_MANAGER');
    address otherPositionManager = makeAddr('OTHER_POSITION_MANAGER');
    address[] memory spokes = _allSpokeAddresses();
    for (uint256 i; i < spokes.length; ++i) {
      _activatePositionManager(spokes[i], positionManager);
      _activatePositionManager(spokes[i], otherPositionManager);
    }

    vm.prank(SPOKE_CONFIGURATOR_ADMIN);
    spokeConfigurator.deactivatePositionManager(spokes, positionManager);

    for (uint256 i; i < spokes.length; ++i) {
      assertFalse(ISpoke(spokes[i]).isPositionManagerActive(positionManager));
      assertTrue(ISpoke(spokes[i]).isPositionManagerActive(otherPositionManager));
    }
  }

  function test_deactivatePositionManager_blocksApprovedPositionManager_keepsUserApproval() public {
    address positionManager = makeAddr('POSITION_MANAGER');
    _activatePositionManager(spokeAddr, positionManager);
    vm.prank(alice);
    spoke.setUserPositionManager(positionManager, true);
    assertTrue(spoke.isPositionManager(alice, positionManager));

    vm.prank(SPOKE_CONFIGURATOR_ADMIN);
    spokeConfigurator.deactivatePositionManager(_singleSpokeAddress(spokeAddr), positionManager);

    assertFalse(spoke.isPositionManager(alice, positionManager));
    vm.expectRevert(ISpoke.Unauthorized.selector);
    vm.prank(positionManager);
    spoke.setUsingAsCollateral(reserveId, true, alice);

    // re-activating restores access without a new user approval
    vm.prank(SPOKE_CONFIGURATOR_ADMIN);
    spokeConfigurator.updatePositionManager(spokeAddr, positionManager, true);
    assertTrue(spoke.isPositionManager(alice, positionManager));
  }

  function test_deactivatePositionManager_revertsWith_AccessManagedUnauthorized_onSpoke() public {
    address positionManager = makeAddr('POSITION_MANAGER');
    IAccessManager spokeAuthority = IAccessManager(spoke.authority());
    vm.prank(ADMIN);
    spokeAuthority.revokeRole(Roles.SPOKE_CONFIGURATOR_ROLE, address(spokeConfigurator));

    // a Spoke where the position manager is already inactive is skipped without calling it
    vm.prank(SPOKE_CONFIGURATOR_ADMIN);
    spokeConfigurator.deactivatePositionManager(_singleSpokeAddress(spokeAddr), positionManager);

    _activatePositionManager(spokeAddr, positionManager);
    vm.expectRevert(
      abi.encodeWithSelector(
        IAccessManaged.AccessManagedUnauthorized.selector,
        address(spokeConfigurator)
      )
    );
    vm.prank(SPOKE_CONFIGURATOR_ADMIN);
    spokeConfigurator.deactivatePositionManager(_singleSpokeAddress(spokeAddr), positionManager);
  }

  function test_reserveFunctions_revertsWith_AssetNotListed() public {
    bytes[] memory calls = _reserveCalldata(unlistedUnderlying);
    for (uint256 i; i < calls.length; ++i) {
      vm.prank(SPOKE_CONFIGURATOR_ADMIN);
      (bool ok, bytes memory ret) = address(spokeConfigurator).call(calls[i]);
      assertFalse(ok);
      assertEq(ret, abi.encodeWithSelector(IHub.AssetNotListed.selector));
    }

    vm.expectRevert(IHub.AssetNotListed.selector, hubAddr);
    spokeConfigurator.getSavedCollateralFactor(spokeAddr, hubAddr, unlistedUnderlying);
  }

  function test_reserveFunctions_revertsWith_ReserveNotListed() public {
    // usdz is listed on hub1 but has no reserve on spoke1
    address usdz = address(tokenList.usdz);
    assertEq(hub1.getAssetId(usdz), usdzAssetId);

    bytes[] memory calls = _reserveCalldata(usdz);
    for (uint256 i; i < calls.length; ++i) {
      vm.prank(SPOKE_CONFIGURATOR_ADMIN);
      (bool ok, bytes memory ret) = address(spokeConfigurator).call(calls[i]);
      assertFalse(ok);
      assertEq(ret, abi.encodeWithSelector(ISpoke.ReserveNotListed.selector));
    }

    vm.expectRevert(ISpoke.ReserveNotListed.selector, spokeAddr);
    spokeConfigurator.getSavedCollateralFactor(spokeAddr, hubAddr, usdz);
  }

  function test_getSavedCollateralFactor_defaultsToZero() public view {
    for (uint256 id; id < spoke.getReserveCount(); ++id) {
      _assertSavedCollateralFactor(spoke, id, 0, false, false, false);
    }
  }

  function test_implementation_initialize_revertsWith_InvalidInitialization() public {
    ISpokeConfiguratorInstance impl = ISpokeConfiguratorInstance(
      _getImplementationAddress(address(spokeConfigurator))
    );
    assertEq(_getProxyInitializedVersion(address(impl)), type(uint64).max);

    address authority = spoke.authority();

    vm.expectRevert(Initializable.InvalidInitialization.selector);
    impl.initialize(authority);
  }

  function test_proxy_initialize_revertsWith_InvalidInitialization() public {
    assertEq(_getProxyInitializedVersion(address(spokeConfigurator)), 1);
    address authority = spoke.authority();

    vm.expectRevert(Initializable.InvalidInitialization.selector);
    ISpokeConfiguratorInstance(address(spokeConfigurator)).initialize(authority);
  }

  function test_revision() public view {
    assertEq(
      ISpokeConfiguratorInstance(address(spokeConfigurator)).SPOKE_CONFIGURATOR_REVISION(),
      1
    );
  }

  function test_proxy_constructor_revertsWith_InvalidAddress() public {
    address impl = deployCode(
      'src/spoke/instances/SpokeConfiguratorInstance.sol:SpokeConfiguratorInstance'
    );

    vm.expectRevert(ISpokeConfigurator.InvalidAddress.selector);
    new TransparentUpgradeableProxy(
      impl,
      ADMIN,
      abi.encodeCall(ISpokeConfiguratorInstance.initialize, (address(0)))
    );
  }

  function test_initialize_revertsWith_InvalidAddress() public {
    ISpokeConfiguratorInstance proxy = ISpokeConfiguratorInstance(
      address(
        new TransparentUpgradeableProxy(
          deployCode('src/spoke/instances/SpokeConfiguratorInstance.sol:SpokeConfiguratorInstance'),
          ADMIN,
          ''
        )
      )
    );
    assertEq(_getProxyInitializedVersion(address(proxy)), 0);

    vm.expectRevert(ISpokeConfigurator.InvalidAddress.selector);
    proxy.initialize(address(0));

    proxy.initialize(spoke.authority());
    assertEq(_getProxyInitializedVersion(address(proxy)), 1);
    assertEq(IAccessManaged(address(proxy)).authority(), spoke.authority());
  }

  function _checkPositionManagerDeactivation(
    address[] memory spokes,
    uint256 scopeSize,
    uint256 flags,
    address manager,
    address otherManager
  ) internal {
    address[] memory scope = new address[](scopeSize);
    for (uint256 i; i < scopeSize; ++i) scope[i] = spokes[i];

    vm.recordLogs();
    vm.prank(SPOKE_CONFIGURATOR_ADMIN);
    spokeConfigurator.deactivatePositionManager(scope, manager);

    uint256 expectedEvents;
    for (uint256 i; i < spokes.length; ++i) {
      bool wasActive = (flags >> i) & 1 != 0;
      assertEq(ISpoke(spokes[i]).isPositionManagerActive(manager), i >= scopeSize && wasActive);
      assertTrue(ISpoke(spokes[i]).isPositionManagerActive(otherManager));
      if (i < scopeSize && wasActive) ++expectedEvents;
    }

    Vm.Log[] memory logs = vm.getRecordedLogs();
    uint256 eventCount;
    for (uint256 i; i < logs.length; ++i) {
      Vm.Log memory entry = logs[i];
      if (entry.emitter != address(spokeConfigurator)) continue;
      assertEq(entry.topics[0], ISpokeConfigurator.PositionManagerUpdated.selector);
      address market = address(uint160(uint256(entry.topics[1])));
      address positionManager = address(uint160(uint256(entry.topics[2])));
      (bool oldActive, bool newActive) = abi.decode(entry.data, (bool, bool));
      assertTrue(
        market == spokes[0] || market == spokes[1] || (scopeSize == 3 && market == spokes[2]),
        'event spoke'
      );
      assertEq(positionManager, manager, 'event position manager');
      assertTrue(oldActive, 'old active');
      assertFalse(newActive, 'new active');
      assertFalse(
        ISpoke(market).isPositionManagerActive(positionManager),
        'duplicate manager event'
      );
      vm.prank(SPOKE_CONFIGURATOR_ADMIN);
      spokeConfigurator.updatePositionManager(market, positionManager, oldActive);
      ++eventCount;
    }
    assertEq(eventCount, expectedEvents, 'position manager event count');
    for (uint256 i; i < spokes.length; ++i) {
      assertEq(ISpoke(spokes[i]).isPositionManagerActive(manager), (flags >> i) & 1 != 0);
    }
  }

  function _activatePositionManager(address targetSpoke, address positionManager) internal {
    vm.prank(SPOKE_ADMIN);
    ISpoke(targetSpoke).updatePositionManager(positionManager, true);
  }

  function _allSpokeAddresses() internal view returns (address[] memory spokes) {
    spokes = new address[](3);
    spokes[0] = address(spoke1);
    spokes[1] = address(spoke2);
    spokes[2] = address(spoke3);
  }

  function _singleSpokeAddress(
    address targetSpoke
  ) internal pure returns (address[] memory spokes) {
    spokes = new address[](1);
    spokes[0] = targetSpoke;
  }

  function _reserveCalldata(address targetUnderlying) internal returns (bytes[] memory calls) {
    address newPriceSource = _deployMockPriceFeed(spoke, 1000e8);
    ISpoke.DynamicReserveConfig memory dynamicConfig = ISpoke.DynamicReserveConfig({
      collateralFactor: 80_00,
      maxLiquidationBonus: 110_00,
      liquidationFee: 5_00
    });

    calls = new bytes[](21);
    calls[0] = abi.encodeCall(
      ISpokeConfigurator.updateReservePriceSource,
      (spokeAddr, hubAddr, targetUnderlying, newPriceSource)
    );
    calls[1] = abi.encodeCall(
      ISpokeConfigurator.updatePaused,
      (spokeAddr, hubAddr, targetUnderlying, true)
    );
    calls[2] = abi.encodeCall(
      ISpokeConfigurator.updateFrozen,
      (spokeAddr, hubAddr, targetUnderlying, true)
    );
    calls[3] = abi.encodeCall(
      ISpokeConfigurator.updateBorrowable,
      (spokeAddr, hubAddr, targetUnderlying, false)
    );
    calls[4] = abi.encodeCall(
      ISpokeConfigurator.updateReceiveSharesEnabled,
      (spokeAddr, hubAddr, targetUnderlying, false)
    );
    calls[5] = abi.encodeCall(
      ISpokeConfigurator.updateCollateralRisk,
      (spokeAddr, hubAddr, targetUnderlying, 50_00)
    );
    calls[6] = abi.encodeCall(
      ISpokeConfigurator.addCollateralFactor,
      (spokeAddr, hubAddr, targetUnderlying, 75_00)
    );
    calls[7] = abi.encodeCall(
      ISpokeConfigurator.updateCollateralFactor,
      (spokeAddr, hubAddr, targetUnderlying, 0, 70_00)
    );
    calls[8] = abi.encodeCall(
      ISpokeConfigurator.addMaxLiquidationBonus,
      (spokeAddr, hubAddr, targetUnderlying, 115_00)
    );
    calls[9] = abi.encodeCall(
      ISpokeConfigurator.updateMaxLiquidationBonus,
      (spokeAddr, hubAddr, targetUnderlying, 0, 112_00)
    );
    calls[10] = abi.encodeCall(
      ISpokeConfigurator.addLiquidationFee,
      (spokeAddr, hubAddr, targetUnderlying, 8_00)
    );
    calls[11] = abi.encodeCall(
      ISpokeConfigurator.updateLiquidationFee,
      (spokeAddr, hubAddr, targetUnderlying, 0, 6_00)
    );
    calls[12] = abi.encodeCall(
      ISpokeConfigurator.addDynamicReserveConfig,
      (spokeAddr, hubAddr, targetUnderlying, dynamicConfig)
    );
    calls[13] = abi.encodeCall(
      ISpokeConfigurator.updateDynamicReserveConfig,
      (spokeAddr, hubAddr, targetUnderlying, 0, dynamicConfig)
    );
    calls[14] = abi.encodeCall(
      ISpokeConfigurator.pauseReserve,
      (spokeAddr, hubAddr, targetUnderlying)
    );
    calls[15] = abi.encodeCall(
      ISpokeConfigurator.pauseReserveAndZeroCF,
      (spokeAddr, hubAddr, targetUnderlying)
    );
    calls[16] = abi.encodeCall(
      ISpokeConfigurator.freezeReserve,
      (spokeAddr, hubAddr, targetUnderlying)
    );
    calls[17] = abi.encodeCall(
      ISpokeConfigurator.unfreezeReserve,
      (spokeAddr, hubAddr, targetUnderlying)
    );
    calls[18] = abi.encodeCall(
      ISpokeConfigurator.zeroCollateralFactor,
      (spokeAddr, hubAddr, targetUnderlying)
    );
    calls[19] = abi.encodeCall(
      ISpokeConfigurator.restoreCollateralFactor,
      (spokeAddr, hubAddr, targetUnderlying)
    );
    calls[20] = abi.encodeCall(
      ISpokeConfigurator.disableBorrowing,
      (spokeAddr, hubAddr, targetUnderlying)
    );
  }
}
