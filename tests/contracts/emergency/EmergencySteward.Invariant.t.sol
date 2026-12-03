// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import 'tests/contracts/spoke/configurator/SpokeConfigurator.t.sol';

contract EmergencyStewardInvariantTest is SpokeConfiguratorBaseTest {
  error TransitionFailed(bytes actions, bytes reason);
  error RecoveryFailed(bytes actions, bytes reason);

  enum Action {
    FreezeAsset,
    UnfreezeAsset,
    ZeroAssetCF,
    RestoreAssetCF,
    FreezeSpoke,
    UnfreezeSpoke,
    PauseSpoke,
    PauseSpokeAndZeroCF,
    UnpauseSpoke,
    RestoreSpokeCF,
    FreezeReserve,
    UnfreezeReserve,
    PauseReserve,
    PauseReserveAndZeroCF,
    ZeroReserveCF,
    RestoreReserveCF,
    DaoFreeze,
    DaoUnfreeze,
    DaoPause,
    DaoUnpause,
    DaoZeroCF,
    DaoSetCF,
    DaoAddFee,
    DaoAddBonus,
    DaoUpdateFeeAtKey,
    DaoAddConfig,
    DaoUpdateCFAtLatestKey,
    DaoUpdateConfigAtLatestKey,
    DaoUpdateCFAtKey,
    DaoUpdateConfigAtKey
  }

  enum Pause {
    None,
    Spoke,
    Dao
  }

  struct ReserveModel {
    Pause pause;
    bool daoFrozen;
    bool assetFrozen;
    bool spokeFrozen;
    bool assetCF;
    bool spokeCF;
    bool reserveCF;
    uint32 latestKey;
    uint32 savedKey;
    ISpoke.DynamicReserveConfig latest;
    ISpoke.DynamicReserveConfig saved;
  }

  struct Reserve {
    ISpoke market;
    uint256 id;
    address asset;
    ReserveModel model;
  }

  Reserve[] internal reserves;
  uint256 internal targetReserveIndex;

  function setUp() public override {
    super.setUp();
    // This asset is listed on spokes 1 and 2. Spoke 3 is outside both bulk scopes.
    underlying = address(tokenList.usdy);
    ISpoke[3] memory markets = [spoke1, spoke2, spoke3];
    _grantSpokeConfiguratorRole(spoke2, address(spokeConfigurator));
    for (uint256 i; i < markets.length; ++i) {
      for (uint256 id; id < markets[i].getReserveCount(); ++id) {
        Reserve storage tracked = reserves.push();
        tracked.market = markets[i];
        tracked.id = id;
        ISpoke.Reserve memory reserve = tracked.market.getReserve(id);
        tracked.asset = reserve.underlying;
        tracked.model.latestKey = reserve.dynamicConfigKey;
        tracked.model.latest = tracked.market.getDynamicReserveConfig(id, reserve.dynamicConfigKey);
        if (tracked.market == spoke && tracked.asset == underlying)
          targetReserveIndex = reserves.length - 1;
      }
    }
    assertEq(reserves[targetReserveIndex].asset, underlying);
    bytes4[] memory selectors = new bytes4[](1);
    selectors[0] = this.pullLever.selector;
    targetContract(address(this));
    targetSelector(FuzzSelector(address(this), selectors));
  }

  function pullLever(uint8 choice, uint16 value) public {
    _step(Action(choice % (uint8(type(Action).max) + 1)), value);
  }

  /// forge-config: default.invariant.fail-on-revert = true
  /// forge-config: default.invariant.runs = 64
  /// forge-config: default.invariant.depth = 64
  function invariant_reservesMatchLeverHistory() public view {
    for (uint256 i; i < reserves.length; ++i) _assertReserve(reserves[i]);
  }

  function afterInvariant() public {
    vm.startPrank(SPOKE_CONFIGURATOR_ADMIN);
    emergencySteward.unpauseAllReserves(spokeAddr);
    emergencySteward.unfreezeAsset(hubAddr, underlying);
    emergencySteward.unfreezeSpoke(spokeAddr);
    emergencySteward.restoreAssetCollateralFactor(hubAddr, underlying);
    emergencySteward.restoreSpokeCollateralFactor(spokeAddr);
    vm.stopPrank();

    for (uint256 i; i < reserves.length; ++i) {
      Reserve storage reserve = reserves[i];
      ReserveModel storage model = reserve.model;
      bool daoPaused = model.pause == Pause.Dao;
      bool restore = !daoPaused && !model.reserveCF && (model.assetCF || model.spokeCF);
      if (restore) _restore(model);
      if (!daoPaused) {
        model.pause = Pause.None;
        model.assetCF = false;
        model.spokeCF = false;
      }
      model.assetFrozen = false;
      model.spokeFrozen = false;
      _assertReserve(reserve);
    }
  }

  function test_allReachableReserveStates() public {
    // Three pause owners, five freeze ownership combinations, and nine CF states
    // (seven nonempty holder sets, DAO zero, or positive CF).
    bytes[] memory paths = new bytes[](3 * 5 * 9);
    bytes32[] memory states = new bytes32[](paths.length);
    states[0] = _stateHash();
    uint256 count = 1;
    uint256 initial = vm.snapshotState();
    for (uint256 i; i < count; ++i) {
      bytes memory path = paths[i];
      for (uint256 j; j < path.length; ++j) pullLever(uint8(path[j]), 1);
      uint256 beforeAction = vm.snapshotState();
      try this.afterInvariant() {} catch (bytes memory reason) {
        revert RecoveryFailed(path, reason);
      }
      assertTrue(vm.revertToState(beforeAction));
      try this.checkReserveReleases() {} catch (bytes memory reason) {
        revert RecoveryFailed(path, reason);
      }
      assertTrue(vm.revertToState(beforeAction));
      for (uint8 choice; choice <= uint8(type(Action).max); ++choice) {
        bytes32 state;
        try this.checkTransition(choice) returns (bytes32 nextState) {
          state = nextState;
        } catch (bytes memory reason) {
          revert TransitionFailed(bytes.concat(path, bytes1(choice)), reason);
        }
        uint256 j;
        while (j < count && states[j] != state) ++j;
        if (j == count) {
          states[count] = state;
          paths[count++] = bytes.concat(path, bytes1(choice));
        }
        assertTrue(vm.revertToState(beforeAction));
      }
      assertTrue(vm.deleteStateSnapshot(beforeAction));
      assertTrue(vm.revertToState(initial));
    }
    assertEq(count, paths.length, 'reachable reserve states');
  }

  function checkTransition(uint8 choice) external returns (bytes32) {
    pullLever(choice, 1);
    _assertReserve(reserves[targetReserveIndex]);
    return _stateHash();
  }

  function checkReserveReleases() external {
    Reserve storage reserve = reserves[targetReserveIndex];
    ReserveModel storage model = reserve.model;
    _step(Action.DaoUnpause, 0);
    if (model.daoFrozen || model.assetFrozen || model.spokeFrozen) _step(Action.UnfreezeReserve, 0);
    if (_hasCFHold(model)) _step(Action.RestoreReserveCF, 0);

    ISpoke.ReserveConfig memory config = reserve.market.getReserveConfig(reserve.id);
    assertFalse(config.paused, 'paused');
    assertFalse(config.frozen, 'frozen');
    _assertPausedByBulkLevers(reserve.id, false);
    _assertFrozenByBulkLevers(reserve.market, reserve.id, false, false);
    _assertSavedCollateralFactor(reserve.market, reserve.id, model.savedKey, false, false, false);
  }

  function _stateHash() internal view returns (bytes32) {
    ReserveModel storage model = reserves[targetReserveIndex].model;
    return
      keccak256(
        abi.encode(
          model.pause,
          model.daoFrozen,
          model.assetFrozen,
          model.spokeFrozen,
          model.assetCF,
          model.spokeCF,
          model.reserveCF,
          model.latest.collateralFactor == 0
        )
      );
  }

  function _step(Action action, uint16 seed) internal {
    ReserveModel storage model = reserves[targetReserveIndex].model;
    uint16 value;
    if (action == Action.DaoSetCF || action >= Action.DaoAddConfig) {
      value = uint16(bound(seed, 1, _collateralFactorUpperBound(model.latest.maxLiquidationBonus)));
    } else if (action == Action.DaoAddBonus) {
      uint256 upperBound = model.latest.collateralFactor == 0
        ? MAX_LIQUIDATION_BONUS
        : _maxLiquidationBonusUpperBound(model.latest.collateralFactor);
      value = uint16(
        bound(
          seed,
          MIN_LIQUIDATION_BONUS,
          upperBound < MAX_LIQUIDATION_BONUS ? upperBound : MAX_LIQUIDATION_BONUS
        )
      );
    } else {
      value = uint16(bound(seed, 0, PercentageMath.PERCENTAGE_FACTOR));
    }
    bytes4 expectedError = _expectedError(model, action);
    if (expectedError != bytes4(0)) vm.expectRevert(expectedError);
    vm.prank(SPOKE_CONFIGURATOR_ADMIN);
    _callLever(action, value);
    if (expectedError != bytes4(0)) return;

    if (action > Action.RestoreSpokeCF) {
      _advance(model, action, value);
      return;
    }
    bool assetScope = action <= Action.RestoreAssetCF;
    for (uint256 i; i < reserves.length; ++i) {
      Reserve storage reserve = reserves[i];
      if (assetScope ? reserve.asset == underlying : reserve.market == spoke) {
        _advance(reserve.model, action, value);
      }
    }
  }

  function _callLever(Action action, uint16 value) internal {
    if (action == Action.FreezeAsset) emergencySteward.freezeAsset(hubAddr, underlying);
    else if (action == Action.UnfreezeAsset) emergencySteward.unfreezeAsset(hubAddr, underlying);
    else if (action == Action.ZeroAssetCF)
      emergencySteward.zeroAssetCollateralFactor(hubAddr, underlying);
    else if (action == Action.RestoreAssetCF)
      emergencySteward.restoreAssetCollateralFactor(hubAddr, underlying);
    else if (action == Action.FreezeSpoke) emergencySteward.freezeSpoke(spokeAddr);
    else if (action == Action.UnfreezeSpoke) emergencySteward.unfreezeSpoke(spokeAddr);
    else if (action == Action.PauseSpoke) emergencySteward.pauseAllReserves(spokeAddr);
    else if (action == Action.PauseSpokeAndZeroCF)
      emergencySteward.pauseAllReservesAndZeroCF(spokeAddr);
    else if (action == Action.UnpauseSpoke) emergencySteward.unpauseAllReserves(spokeAddr);
    else if (action == Action.RestoreSpokeCF)
      emergencySteward.restoreSpokeCollateralFactor(spokeAddr);
    else if (action == Action.FreezeReserve)
      spokeConfigurator.freezeReserve(spokeAddr, hubAddr, underlying);
    else if (action == Action.UnfreezeReserve)
      spokeConfigurator.unfreezeReserve(spokeAddr, hubAddr, underlying);
    else if (action == Action.PauseReserve)
      spokeConfigurator.pauseReserve(spokeAddr, hubAddr, underlying);
    else if (action == Action.PauseReserveAndZeroCF)
      spokeConfigurator.pauseReserveAndZeroCF(spokeAddr, hubAddr, underlying);
    else if (action == Action.ZeroReserveCF)
      spokeConfigurator.zeroCollateralFactor(spokeAddr, hubAddr, underlying);
    else if (action == Action.RestoreReserveCF)
      spokeConfigurator.restoreCollateralFactor(spokeAddr, hubAddr, underlying);
    else if (action == Action.DaoFreeze || action == Action.DaoUnfreeze)
      spokeConfigurator.updateFrozen(spokeAddr, hubAddr, underlying, action == Action.DaoFreeze);
    else if (action == Action.DaoPause || action == Action.DaoUnpause)
      spokeConfigurator.updatePaused(spokeAddr, hubAddr, underlying, action == Action.DaoPause);
    else if (action == Action.DaoUpdateFeeAtKey) {
      ReserveModel storage model = reserves[targetReserveIndex].model;
      uint32 key = _hasCFHold(model) ? model.savedKey : model.latestKey;
      spokeConfigurator.updateLiquidationFee(spokeAddr, hubAddr, underlying, key, value);
    } else if (action == Action.DaoAddFee)
      spokeConfigurator.addLiquidationFee(spokeAddr, hubAddr, underlying, value);
    else if (action == Action.DaoAddBonus)
      spokeConfigurator.addMaxLiquidationBonus(spokeAddr, hubAddr, underlying, value);
    else if (action == Action.DaoZeroCF || action == Action.DaoSetCF)
      spokeConfigurator.addCollateralFactor(
        spokeAddr,
        hubAddr,
        underlying,
        action == Action.DaoZeroCF ? 0 : value
      );
    else {
      ReserveModel storage model = reserves[targetReserveIndex].model;
      bool atSavedKey = _atSavedKey(model, action);
      uint32 key = atSavedKey ? model.savedKey : model.latestKey;
      ISpoke.DynamicReserveConfig memory config = atSavedKey ? model.saved : model.latest;
      config.collateralFactor = value;
      if (action == Action.DaoAddConfig)
        spokeConfigurator.addDynamicReserveConfig(spokeAddr, hubAddr, underlying, config);
      else if (action == Action.DaoUpdateCFAtLatestKey || action == Action.DaoUpdateCFAtKey)
        spokeConfigurator.updateCollateralFactor(spokeAddr, hubAddr, underlying, key, value);
      else
        spokeConfigurator.updateDynamicReserveConfig(spokeAddr, hubAddr, underlying, key, config);
    }
  }

  function _expectedError(
    ReserveModel storage model,
    Action action
  ) internal view returns (bytes4) {
    bool frozen = model.daoFrozen || model.assetFrozen || model.spokeFrozen;
    bool zero = model.latest.collateralFactor == 0;
    if (action == Action.FreezeReserve && frozen && zero)
      return ISpokeConfigurator.ReserveAlreadyFrozen.selector;
    if (action == Action.UnfreezeReserve && !frozen)
      return ISpokeConfigurator.ReserveNotFrozen.selector;
    if (action == Action.PauseReserveAndZeroCF && model.pause != Pause.None && zero)
      return ISpokeConfigurator.ReserveAlreadyPaused.selector;
    if (action == Action.ZeroReserveCF && zero)
      return ISpokeConfigurator.CollateralFactorAlreadyZero.selector;
    if (action == Action.DaoUpdateFeeAtKey && zero && !_hasCFHold(model))
      return ISpoke.InvalidCollateralFactor.selector;
    if (action == Action.RestoreReserveCF) {
      if (frozen) return ISpokeConfigurator.CannotRestoreFrozenReserve.selector;
      if (model.pause != Pause.None) return ISpokeConfigurator.CannotRestorePausedReserve.selector;
      if (!zero) return ISpokeConfigurator.CollateralFactorNotZero.selector;
      if (!_hasCFHold(model)) return ISpokeConfigurator.InvalidSavedCollateralFactor.selector;
    }
    return bytes4(0);
  }

  function _advance(ReserveModel storage model, Action action, uint16 value) internal {
    if (action == Action.PauseSpoke || action == Action.PauseSpokeAndZeroCF) {
      if (model.pause == Pause.None) model.pause = Pause.Spoke;
    } else if (action == Action.UnpauseSpoke) {
      if (model.pause == Pause.Spoke) model.pause = Pause.None;
    } else if (
      action == Action.DaoPause ||
      action == Action.PauseReserve ||
      action == Action.PauseReserveAndZeroCF
    ) model.pause = Pause.Dao;
    else if (action == Action.DaoUnpause) model.pause = Pause.None;

    if (action == Action.FreezeAsset && !model.daoFrozen) model.assetFrozen = true;
    if (action == Action.FreezeSpoke && !model.daoFrozen) model.spokeFrozen = true;
    if (action == Action.UnfreezeAsset) model.assetFrozen = false;
    if (action == Action.UnfreezeSpoke) model.spokeFrozen = false;
    if (
      action == Action.FreezeReserve ||
      action == Action.UnfreezeReserve ||
      action == Action.DaoFreeze ||
      action == Action.DaoUnfreeze
    ) {
      model.daoFrozen = action == Action.FreezeReserve || action == Action.DaoFreeze;
      model.assetFrozen = false;
      model.spokeFrozen = false;
      if (action == Action.DaoFreeze && _hasCFHold(model)) model.reserveCF = true;
    }

    if (
      action == Action.FreezeAsset ||
      action == Action.ZeroAssetCF ||
      action == Action.FreezeSpoke ||
      action == Action.PauseSpokeAndZeroCF ||
      action == Action.FreezeReserve ||
      action == Action.PauseReserveAndZeroCF ||
      action == Action.ZeroReserveCF
    ) {
      if (model.latest.collateralFactor != 0) {
        model.saved = model.latest;
        model.savedKey = model.latestKey;
        model.latest.collateralFactor = 0;
        ++model.latestKey;
      } else if (!_hasCFHold(model)) return;
      if (action == Action.FreezeAsset || action == Action.ZeroAssetCF) model.assetCF = true;
      else if (action == Action.FreezeSpoke || action == Action.PauseSpokeAndZeroCF)
        model.spokeCF = true;
      else model.reserveCF = true;
    } else if (action == Action.RestoreSpokeCF || action == Action.RestoreAssetCF) {
      if (model.pause != Pause.None || model.assetFrozen || model.spokeFrozen) return;
      if (action == Action.RestoreSpokeCF && model.spokeCF) model.spokeCF = false;
      else if (action == Action.RestoreAssetCF && model.assetCF) model.assetCF = false;
      else return;
      if (!_hasCFHold(model)) _restore(model);
    } else if (action == Action.RestoreReserveCF) _restore(model);
    else if (
      action == Action.DaoSetCF || action == Action.DaoZeroCF || action == Action.DaoAddConfig
    ) {
      if (action == Action.DaoZeroCF && model.latest.collateralFactor != 0) {
        model.saved = model.latest;
        model.savedKey = model.latestKey;
      }
      model.latest.collateralFactor = action == Action.DaoZeroCF ? 0 : value;
      ++model.latestKey;
      _clearRecord(model);
    } else if (action == Action.DaoUpdateFeeAtKey) {
      if (_hasCFHold(model)) model.saved.liquidationFee = value;
      else model.latest.liquidationFee = value;
    } else if (action == Action.DaoAddFee || action == Action.DaoAddBonus) {
      if (action == Action.DaoAddFee) model.latest.liquidationFee = value;
      else model.latest.maxLiquidationBonus = value;
      ++model.latestKey;
      _clearRecord(model);
    } else if (_atSavedKey(model, action)) model.saved.collateralFactor = value;
    else if (action >= Action.DaoUpdateCFAtLatestKey) {
      model.latest.collateralFactor = value;
      _clearRecord(model);
    }
  }

  function _restore(ReserveModel storage model) internal {
    model.latest = model.saved;
    ++model.latestKey;
    _clearRecord(model);
  }

  function _clearRecord(ReserveModel storage model) internal {
    model.assetCF = false;
    model.spokeCF = false;
    model.reserveCF = false;
  }

  function _hasCFHold(ReserveModel storage model) internal view returns (bool) {
    return model.assetCF || model.spokeCF || model.reserveCF;
  }

  /// @dev The `AtKey` updates target the saved key while a lever holds the collateral factor, else the latest key.
  function _atSavedKey(ReserveModel storage model, Action action) internal view returns (bool) {
    return action >= Action.DaoUpdateCFAtKey && _hasCFHold(model);
  }

  function _assertReserve(Reserve storage reserve) internal view {
    ReserveModel storage model = reserve.model;
    ISpoke.ReserveConfig memory config = reserve.market.getReserveConfig(reserve.id);
    assertEq(config.paused, model.pause != Pause.None, 'paused');
    assertEq(config.frozen, model.daoFrozen || model.assetFrozen || model.spokeFrozen, 'frozen');
    assertEq(
      spokeConfigurator.getPausedByBulkLevers(address(reserve.market), hubAddr, reserve.asset),
      model.pause == Pause.Spoke,
      'bulk pause'
    );
    _assertFrozenByBulkLevers(reserve.market, reserve.id, model.assetFrozen, model.spokeFrozen);
    _assertSavedCollateralFactor(
      reserve.market,
      reserve.id,
      model.savedKey,
      model.assetCF,
      model.spokeCF,
      model.reserveCF
    );
    assertEq(_latestKey(reserve.market, reserve.id), model.latestKey, 'latest key');
    assertEq(reserve.market.getDynamicReserveConfig(reserve.id, model.latestKey), model.latest);
    if (_hasCFHold(model))
      assertEq(reserve.market.getDynamicReserveConfig(reserve.id, model.savedKey), model.saved);
  }
}
