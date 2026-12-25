// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import 'tests/contracts/spoke/configurator/SpokeConfigurator.t.sol';
import {ActionSequences} from 'tests/helpers/commons/ActionSequences.sol';

contract SpokeConfiguratorInvariantTest is SpokeConfiguratorBaseTest, ActionSequences {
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
    Dao,
    Reserve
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
    address hub;
    ReserveModel model;
  }

  struct LeverReserveSnapshot {
    ISpoke.ReserveConfig config;
    uint32 latestKey;
    ISpoke.DynamicReserveConfig latest;
    uint32 savedKey;
    ISpoke.DynamicReserveConfig saved;
    bool hasCFHold;
  }

  uint256 internal constant NOT_TRACKED = type(uint256).max;
  uint256 internal constant PAUSED = 0;
  uint256 internal constant FROZEN = 1;
  uint256 internal constant COLLATERAL_FACTOR = 2;
  uint256 internal constant LIQUIDATION_BONUS = 3;
  uint256 internal constant LIQUIDATION_FEE = 4;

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
        tracked.hub = address(reserve.hub);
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
    spokeConfigurator.unpauseAllReserves(spokeAddr);
    spokeConfigurator.unfreezeAsset(hubAddr, underlying);
    spokeConfigurator.unfreezeSpoke(spokeAddr);
    spokeConfigurator.restoreAssetCollateralFactor(hubAddr, underlying);
    spokeConfigurator.restoreSpokeCollateralFactor(spokeAddr);
    vm.stopPrank();

    for (uint256 i; i < reserves.length; ++i) {
      Reserve storage reserve = reserves[i];
      ReserveModel storage model = reserve.model;
      bool individuallyPaused = model.pause == Pause.Dao || model.pause == Pause.Reserve;
      bool restore = !individuallyPaused && !model.reserveCF && (model.assetCF || model.spokeCF);
      if (restore) _restore(model);
      if (!individuallyPaused) {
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
    // Three pause states, five freeze states, and nine collateral factor states.
    _checkActionSequences(
      _stateHash(reserves[targetReserveIndex].model, false),
      uint8(type(Action).max),
      3 * 5 * 9,
      this.replayAndCheckRecovery,
      this.checkLeverEffects
    );
  }

  function test_overlappingReserveStates_matchModel() public {
    // Include reserve-level pause provenance and holds across overlapping bulk scopes.
    _checkActionSequences(
      _overlappingStateHash(),
      uint8(type(Action).max),
      1575,
      this.replay,
      this.checkOverlappingTransition
    );
  }

  function test_spokeLevers_withUnavailableDependencies() public {
    address[3] memory oracles = [address(oracle1), address(oracle2), address(oracle3)];
    for (uint256 i; i < oracles.length; ++i)
      vm.mockCallRevert(oracles[i], bytes(''), bytes('oracle down'));
    address[6] memory tokens = [
      address(tokenList.weth),
      address(tokenList.usdx),
      address(tokenList.dai),
      address(tokenList.wbtc),
      address(tokenList.usdy),
      address(tokenList.usdz)
    ];
    for (uint256 i; i < tokens.length; ++i)
      vm.mockCallRevert(tokens[i], bytes(''), bytes('token down'));

    _checkActionSequences(
      _stateHash(reserves[targetReserveIndex].model, false),
      uint8(type(Action).max),
      3 * 5 * 9,
      this.replay,
      this.checkTransition
    );
  }

  function replay(bytes calldata path) public {
    for (uint256 i; i < path.length; ++i)
      assertTrue(_step(Action(uint8(path[i])), uint256(keccak256(path[:i + 1]))));
  }

  function replayAndCheckRecovery(bytes calldata path) external {
    replay(path);
    uint256 initial = vm.snapshotState();
    afterInvariant();
    assertTrue(vm.revertToState(initial));
    _checkReserveReleases();
    assertTrue(vm.revertToStateAndDelete(initial));
    _checkBulkLeverOrder();
  }

  function checkTransition(bytes calldata path) external returns (bytes32) {
    Action action = Action(uint8(path[path.length - 1]));
    if (!_step(action, uint256(keccak256(path)))) return bytes32(0);
    return _stateHash(reserves[targetReserveIndex].model, false);
  }

  function checkOverlappingTransition(bytes calldata path) external returns (bytes32) {
    Action action = Action(uint8(path[path.length - 1]));
    if (!_step(action, uint256(keccak256(path)))) return bytes32(0);
    if (action <= Action.RestoreSpokeCF) {
      invariant_reservesMatchLeverHistory();
    } else {
      _assertReserve(reserves[targetReserveIndex]);
    }
    return _overlappingStateHash();
  }

  function checkLeverEffects(bytes calldata path) external returns (bytes32) {
    Action action = Action(uint8(path[path.length - 1]));
    LeverReserveSnapshot[] memory before;
    if (action < Action.DaoFreeze) {
      before = _observeReserves();
      vm.recordLogs();
    }
    bool applied = _step(action, uint256(keccak256(path)));
    invariant_reservesMatchLeverHistory();
    if (!applied) return bytes32(0);
    bytes32 next = _stateHash(reserves[targetReserveIndex].model, false);
    if (action < Action.DaoFreeze) {
      Vm.Log[] memory logs = vm.getRecordedLogs();
      LeverReserveSnapshot[] memory afterReserves = _observeReserves();
      _assertReserveFields(before, afterReserves);
      _assertReserveEvents(before, afterReserves, logs);
      if (action == Action.PauseReserve || action == Action.PauseReserveAndZeroCF) {
        _undoPauseFromEvents(logs);
        for (uint256 i; i < reserves.length; ++i) {
          assertEq(
            reserves[i].market.getReserveConfig(reserves[i].id).paused,
            before[i].config.paused
          );
        }
      }
    }
    return next;
  }

  function _checkReserveReleases() internal {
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

  function _stateHash(
    ReserveModel storage model,
    bool distinguishReservePause
  ) internal view returns (bytes32) {
    return
      keccak256(
        abi.encode(
          !distinguishReservePause && model.pause == Pause.Reserve ? Pause.Dao : model.pause,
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

  /// @dev Includes the other reserves that asset- and Spoke-wide levers can reach.
  function _overlappingStateHash() internal view returns (bytes32) {
    bytes32[] memory states = new bytes32[](reserves.length);
    for (uint256 i; i < reserves.length; ++i) states[i] = _stateHash(reserves[i].model, true);
    return keccak256(abi.encode(states));
  }

  function _step(Action action, uint256 seed) internal returns (bool) {
    ReserveModel storage model = reserves[targetReserveIndex].model;
    uint16 value;
    if (action == Action.DaoSetCF || action >= Action.DaoAddConfig) {
      uint32 bonus = _atSavedKey(model, action)
        ? model.saved.maxLiquidationBonus
        : model.latest.maxLiquidationBonus;
      value = uint16(bound(seed, 1, _collateralFactorUpperBound(bonus)));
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
    if (expectedError != bytes4(0)) return false;

    if (action > Action.RestoreSpokeCF) {
      _advance(model, action, value);
    } else {
      for (uint256 i; i < reserves.length; ++i) {
        Reserve storage reserve = reserves[i];
        if (_inBulkScope(reserve, action)) _advance(reserve.model, action, value);
      }
    }
    return true;
  }

  function _inBulkScope(Reserve storage reserve, Action action) internal view returns (bool) {
    return
      action <= Action.RestoreAssetCF
        ? reserve.asset == underlying && reserve.hub == hubAddr
        : reserve.market == spoke;
  }

  function _callLever(Action action, uint16 value) internal {
    if (action == Action.FreezeAsset) spokeConfigurator.freezeAsset(hubAddr, underlying);
    else if (action == Action.UnfreezeAsset) spokeConfigurator.unfreezeAsset(hubAddr, underlying);
    else if (action == Action.ZeroAssetCF)
      spokeConfigurator.zeroAssetCollateralFactor(hubAddr, underlying);
    else if (action == Action.RestoreAssetCF)
      spokeConfigurator.restoreAssetCollateralFactor(hubAddr, underlying);
    else if (action == Action.FreezeSpoke) spokeConfigurator.freezeSpoke(spokeAddr);
    else if (action == Action.UnfreezeSpoke) spokeConfigurator.unfreezeSpoke(spokeAddr);
    else if (action == Action.PauseSpoke) spokeConfigurator.pauseAllReserves(spokeAddr);
    else if (action == Action.PauseSpokeAndZeroCF)
      spokeConfigurator.pauseAllReservesAndZeroCF(spokeAddr);
    else if (action == Action.UnpauseSpoke) spokeConfigurator.unpauseAllReserves(spokeAddr);
    else if (action == Action.RestoreSpokeCF)
      spokeConfigurator.restoreSpokeCollateralFactor(spokeAddr);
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
    if (
      action == Action.FreezeReserve &&
      model.daoFrozen &&
      zero &&
      (model.reserveCF || !_hasCFHold(model))
    ) return ISpokeConfigurator.ReserveAlreadyFrozen.selector;
    if (action == Action.UnfreezeReserve && !frozen)
      return ISpokeConfigurator.ReserveNotFrozen.selector;
    if (action == Action.PauseReserveAndZeroCF && model.pause != Pause.None && zero)
      return ISpokeConfigurator.ReserveAlreadyPaused.selector;
    if (action == Action.ZeroReserveCF && zero && (model.reserveCF || !_hasCFHold(model)))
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
    } else if (action == Action.PauseReserve || action == Action.PauseReserveAndZeroCF) {
      model.pause = Pause.Reserve;
    } else if (action == Action.DaoPause) model.pause = Pause.Dao;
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
      spokeConfigurator.getPausedByBulkLevers(address(reserve.market), reserve.hub, reserve.asset),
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

  function _observeReserves() internal view returns (LeverReserveSnapshot[] memory snapshots) {
    snapshots = new LeverReserveSnapshot[](reserves.length);
    for (uint256 i; i < reserves.length; ++i) {
      Reserve storage reserve = reserves[i];
      ReserveModel storage model = reserve.model;
      snapshots[i] = LeverReserveSnapshot(
        reserve.market.getReserveConfig(reserve.id),
        model.latestKey,
        model.latest,
        model.savedKey,
        model.saved,
        _hasCFHold(model)
      );
    }
  }

  function _assertReserveFields(
    LeverReserveSnapshot[] memory before,
    LeverReserveSnapshot[] memory afterReserves
  ) internal view {
    for (uint256 i; i < reserves.length; ++i) {
      ISpoke.ReserveConfig memory actual = afterReserves[i].config;
      ISpoke.ReserveConfig memory expected = before[i].config;
      assertEq(actual.borrowable, expected.borrowable, 'borrowable');
      assertEq(actual.receiveSharesEnabled, expected.receiveSharesEnabled, 'receive shares');
      assertEq(actual.collateralRisk, expected.collateralRisk, 'collateral risk');

      Reserve storage reserve = reserves[i];
      // a restore writes the saved config over the zero config at the same key
      assertEq(
        reserve.market.getDynamicReserveConfig(reserve.id, before[i].latestKey),
        afterReserves[i].latestKey == before[i].latestKey
          ? afterReserves[i].latest
          : before[i].latest
      );
      if (before[i].hasCFHold) {
        assertEq(
          reserve.market.getDynamicReserveConfig(reserve.id, before[i].savedKey),
          before[i].saved
        );
      }
    }
  }

  function _checkBulkLeverOrder() internal {
    uint256 initial = vm.snapshotState();
    for (uint8 i; i < uint8(Action.RestoreSpokeCF); ++i) {
      for (uint8 j = i + 1; j <= uint8(Action.RestoreSpokeCF); ++j) {
        Action first = Action(i);
        Action second = Action(j);
        if (_orderGroup(first) != _orderGroup(second)) continue;
        bytes32 firstOrder = _applyInOrder(first, second);
        assertTrue(vm.revertToState(initial));
        assertEq(_applyInOrder(second, first), firstOrder, 'bulk lever order');
        assertTrue(vm.revertToState(initial));
      }
    }
    assertTrue(vm.deleteStateSnapshot(initial));
  }

  function _orderGroup(Action action) internal pure returns (uint8) {
    // A CF restore can be blocked by a pause or freeze that the other release would lift.
    if (action == Action.RestoreAssetCF || action == Action.RestoreSpokeCF) return 2;
    if (
      action == Action.UnfreezeAsset ||
      action == Action.UnfreezeSpoke ||
      action == Action.UnpauseSpoke
    ) return 1;
    return 0;
  }

  function _applyInOrder(Action first, Action second) internal returns (bytes32) {
    _step(first, 0);
    _step(second, 0);
    bytes32[] memory states = new bytes32[](reserves.length);
    for (uint256 i; i < reserves.length; ++i) {
      Reserve storage reserve = reserves[i];
      ReserveModel storage model = reserve.model;
      _assertReserve(reserve);
      states[i] = keccak256(
        abi.encode(
          reserve.market.getReserveConfig(reserve.id),
          _stateHash(model, false),
          model.latest,
          _hasCFHold(model) ? model.saved : ISpoke.DynamicReserveConfig(0, 0, 0)
        )
      );
    }
    return keccak256(abi.encode(states));
  }

  function _assertReserveEvents(
    LeverReserveSnapshot[] memory before,
    LeverReserveSnapshot[] memory afterReserves,
    Vm.Log[] memory logs
  ) internal view {
    uint256[5][] memory counts = new uint256[5][](reserves.length);
    for (uint256 k; k < logs.length; ++k) {
      Vm.Log memory entry = logs[k];
      if (entry.emitter != address(spokeConfigurator)) continue;
      uint256 i = _eventReserve(entry);
      if (entry.topics[0] == ISpokeConfigurator.SavedDynamicConfigKeyUpdated.selector) {
        (, , uint32 savedKey) = abi.decode(entry.data, (uint256, uint32, uint32));
        assertEq(savedKey, afterReserves[i].savedKey, 'saved key in event');
        continue;
      }
      uint256 field = _eventField(entry.topics[0]);
      assertNotEq(field, NOT_TRACKED, 'unexpected SpokeConfigurator event');
      ++counts[i][field];
      _assertEventValues(before[i], afterReserves[i], field, entry.data);
    }
    for (uint256 i; i < before.length; ++i) {
      bool[5] memory changed = _changedFields(before[i], afterReserves[i]);
      for (uint256 field; field < changed.length; ++field) {
        // Adding a dynamic config emits an event for every field, so an unchanged field may have one.
        if (changed[field]) assertEq(counts[i][field], 1, 'field event count');
      }
    }
  }

  function _assertEventValues(
    LeverReserveSnapshot memory before,
    LeverReserveSnapshot memory afterReserve,
    uint256 field,
    bytes memory data
  ) internal pure {
    if (field == PAUSED || field == FROZEN) {
      (, bool oldFlag, bool newFlag) = abi.decode(data, (uint256, bool, bool));
      assertNotEq(oldFlag, newFlag, 'unchanged flag emitted an event');
      assertEq(oldFlag, field == PAUSED ? before.config.paused : before.config.frozen, 'old flag');
      assertEq(
        newFlag,
        field == PAUSED ? afterReserve.config.paused : afterReserve.config.frozen,
        'new flag'
      );
      return;
    }
    (, uint32 oldKey, uint32 newKey, uint256 oldValue, uint256 newValue) = abi.decode(
      data,
      (uint256, uint32, uint32, uint256, uint256)
    );
    assertEq(oldKey, before.latestKey, 'old key');
    assertEq(newKey, afterReserve.latestKey, 'new key');
    assertEq(oldValue, _dynamicValue(before.latest, field), 'old value');
    assertEq(newValue, _dynamicValue(afterReserve.latest, field), 'new value');
  }

  function _changedFields(
    LeverReserveSnapshot memory o,
    LeverReserveSnapshot memory p
  ) internal pure returns (bool[5] memory) {
    return
      [
        o.config.paused != p.config.paused,
        o.config.frozen != p.config.frozen,
        o.latest.collateralFactor != p.latest.collateralFactor,
        o.latest.maxLiquidationBonus != p.latest.maxLiquidationBonus,
        o.latest.liquidationFee != p.latest.liquidationFee
      ];
  }

  /// @dev Index of the field the event reports, in the order of `_changedFields`.
  function _eventField(bytes32 signature) internal pure returns (uint256) {
    if (signature == ISpokeConfigurator.ReservePausedUpdated.selector) return PAUSED;
    if (signature == ISpokeConfigurator.ReserveFrozenUpdated.selector) return FROZEN;
    if (signature == ISpokeConfigurator.CollateralFactorUpdated.selector) return COLLATERAL_FACTOR;
    if (signature == ISpokeConfigurator.MaxLiquidationBonusUpdated.selector)
      return LIQUIDATION_BONUS;
    if (signature == ISpokeConfigurator.LiquidationFeeUpdated.selector) return LIQUIDATION_FEE;
    return NOT_TRACKED;
  }

  function _dynamicValue(
    ISpoke.DynamicReserveConfig memory config,
    uint256 field
  ) internal pure returns (uint256) {
    if (field == COLLATERAL_FACTOR) return config.collateralFactor;
    if (field == LIQUIDATION_BONUS) return config.maxLiquidationBonus;
    return config.liquidationFee;
  }

  function _undoPauseFromEvents(Vm.Log[] memory logs) internal {
    for (uint256 k; k < logs.length; ++k) {
      if (
        logs[k].emitter != address(spokeConfigurator) ||
        logs[k].topics[0] != ISpokeConfigurator.ReservePausedUpdated.selector
      ) continue;
      (, bool oldPaused, bool newPaused) = abi.decode(logs[k].data, (uint256, bool, bool));
      if (oldPaused == newPaused) continue;
      vm.prank(SPOKE_CONFIGURATOR_ADMIN);
      spokeConfigurator.updatePaused(
        _topicAddress(logs[k].topics[1]),
        _topicAddress(logs[k].topics[2]),
        _topicAddress(logs[k].topics[3]),
        oldPaused
      );
    }
  }

  function _eventReserve(Vm.Log memory entry) internal view returns (uint256) {
    address market = _topicAddress(entry.topics[1]);
    address hub = _topicAddress(entry.topics[2]);
    address asset = _topicAddress(entry.topics[3]);
    uint256 id = abi.decode(entry.data, (uint256));
    for (uint256 i; i < reserves.length; ++i) {
      Reserve storage reserve = reserves[i];
      if (address(reserve.market) == market && reserve.hub == hub && reserve.asset == asset) {
        assertEq(id, reserve.id, 'event reserve id');
        return i;
      }
    }
    revert('unexpected reserve');
  }

  function _topicAddress(bytes32 topic) internal pure returns (address) {
    return address(uint160(uint256(topic)));
  }
}
