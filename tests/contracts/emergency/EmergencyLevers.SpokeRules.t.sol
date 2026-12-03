// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import 'tests/contracts/spoke/configurator/SpokeConfigurator.t.sol';

/// @dev Checks the emergency lever rules in every reachable state of a reserve. Each walk replays the shortest path
/// to every state it finds and tries every action from there. The model walk compares the Spoke against a model of
/// the rules, not of the implementation: a brake holds a field at its safe value until every brake holding it is
/// released or the field is decided, and a release returns the field to its value before the first of them.
/// Every violation is listed with the shortest path that shows it, so one run reports every broken rule.
contract EmergencyLeversSpokeRulesTest is SpokeConfiguratorBaseTest {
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

  enum Effect {
    None,
    Brake,
    OneWay,
    Release,
    Decide
  }

  enum Walk {
    Model,
    Fields,
    Order,
    Reverts,
    Events,
    Undo,
    RiskSteward
  }

  /// @dev What the rules say a reserve looks like. Holds are sets of brake scopes.
  struct Rules {
    bool paused;
    bool pauseHeld;
    bool pausedOneWay;
    bool frozen;
    uint8 freezeHolds;
    uint8 cfHolds;
    ISpoke.DynamicReserveConfig latest;
    ISpoke.DynamicReserveConfig back;
  }

  struct Observed {
    ISpoke.ReserveConfig config;
    uint32 latestKey;
    ISpoke.DynamicReserveConfig latest;
    bool pauseRecord;
    uint8 freezeRecord;
    uint8 cfRecord;
    uint32 savedKey;
    ISpoke.DynamicReserveConfig saved;
  }

  struct Tracked {
    ISpoke market;
    uint256 id;
    address asset;
    string label;
    Rules rules;
  }

  struct Prepared {
    address to;
    bytes data;
    bool atSavedKey;
    uint16 value;
    bool inapplicable;
  }

  struct Transition {
    Action action;
    Prepared call;
    Observed[] before;
    Rules[] next;
    bool ok;
    bytes reason;
    Vm.Log[] logs;
    Observed[] post;
  }

  struct Found {
    uint256 count;
    uint256[] rules;
    string[] keys;
    string[] details;
  }

  struct Finding {
    uint256 rule;
    string key;
    string detail;
    bytes path;
    uint256 count;
  }

  struct Report {
    uint256 count;
    Finding[] items;
    bytes32[] hashes;
  }

  struct Search {
    Walk walk;
    bytes[] paths;
    bytes32[] seen;
    uint256 states;
    Report report;
  }

  uint256 internal constant MAX_STATES = 16384;
  uint256 internal constant STATE_TABLE_SIZE = 65536;
  uint256 internal constant MAX_FINDINGS = 256;
  uint256 internal constant MAX_FOUND_PER_STEP = 32;
  uint8 internal constant ACTION_COUNT = 30;
  uint8 internal constant RISK_STEWARD_WRITES = 6;
  uint256 internal constant NOT_TRACKED = type(uint256).max;

  uint8 internal constant PAUSED = 0;
  uint8 internal constant FROZEN = 1;
  uint8 internal constant CF = 2;

  uint8 internal constant ASSET = 1;
  uint8 internal constant SPOKE = 2;
  uint8 internal constant RESERVE = 4;

  uint64 internal constant RISK_STEWARD_ROLE = 1001;

  address internal riskSteward = makeAddr('riskSteward');
  address internal positionManager = makeAddr('positionManager');
  address internal otherPositionManager = makeAddr('otherPositionManager');

  /// @dev The target reserve comes first. USDY is listed on spokes 1 and 2, and spoke 3 is outside every scope.
  Tracked[] internal _tracked;

  function setUp() public override {
    super.setUp();
    underlying = address(tokenList.usdy);
    reserveId = _usdyReserveId(spoke1);
    _track(spoke1, reserveId);
    for (uint256 id; id < spoke1.getReserveCount(); ++id) {
      if (id != reserveId) _track(spoke1, id);
    }
    _track(spoke2, _usdyReserveId(spoke2));
    _track(spoke2, _wethReserveId(spoke2));
    _track(spoke3, _wethReserveId(spoke3));
  }

  /// @dev Rules 1, 2, 3, 5, 6, 8, 10 and 12: fields and records follow the rules model in every reachable state.
  function test_rulesModel() public {
    (Report memory report, uint256 states) = _walk(Walk.Model);
    _assertNoFindings(report, states);
  }

  function test_rule04_leversWriteOnlyTheirFields() public {
    (Report memory report, uint256 states) = _walk(Walk.Fields);
    _assertNoFindings(report, states);
  }

  function test_rule07_orderDoesNotMatter() public {
    (Report memory report, uint256 states) = _walk(Walk.Order);
    _assertNoFindings(report, states);
  }

  /// @dev Oracles and tokens revert throughout, so a lever that reads one fails here.
  function test_rule09_leversNeverRevert() public {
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
    (Report memory report, uint256 states) = _walk(Walk.Reverts);
    _assertNoFindings(report, states);
  }

  function test_rule11_eventsListExactChanges() public {
    (Report memory report, uint256 states) = _walk(Walk.Events);
    _assertNoFindings(report, states);
  }

  function test_rule12_recordsSurviveUpgrade() public {
    ISpoke.DynamicReserveConfig memory original = _tracked[0].rules.latest;
    vm.startPrank(SPOKE_CONFIGURATOR_ADMIN);
    spokeConfigurator.zeroCollateralFactor(spokeAddr, hubAddr, underlying);
    emergencySteward.zeroAssetCollateralFactor(hubAddr, underlying);
    emergencySteward.freezeSpoke(spokeAddr);
    emergencySteward.freezeAsset(hubAddr, underlying);
    emergencySteward.pauseAllReserves(spokeAddr);
    vm.stopPrank();
    Observed memory held = _observe(_tracked[0]);
    assertTrue(held.pauseRecord, 'pause record');
    assertEq(held.freezeRecord, ASSET | SPOKE, 'freeze record');
    assertEq(held.cfRecord, ASSET | SPOKE | RESERVE, 'CF record');

    address proxyAdmin = _getProxyAdminAddress(address(spokeConfigurator));
    address newImplementation = deployCode(
      'src/spoke/instances/SpokeConfiguratorInstance.sol:SpokeConfiguratorInstance'
    );
    vm.prank(Ownable(proxyAdmin).owner());
    ProxyAdmin(proxyAdmin).upgradeAndCall(
      ITransparentUpgradeableProxy(address(spokeConfigurator)),
      newImplementation,
      ''
    );
    assertEq(_getImplementationAddress(address(spokeConfigurator)), newImplementation);

    Observed memory upgraded = _observe(_tracked[0]);
    assertEq(_stateKey(upgraded), _stateKey(held), 'records after upgrade');
    assertEq(upgraded.savedKey, held.savedKey, 'saved key after upgrade');

    vm.startPrank(SPOKE_CONFIGURATOR_ADMIN);
    emergencySteward.unpauseAllReserves(spokeAddr);
    emergencySteward.unfreezeAsset(hubAddr, underlying);
    emergencySteward.unfreezeSpoke(spokeAddr);
    emergencySteward.restoreAssetCollateralFactor(hubAddr, underlying);
    emergencySteward.restoreSpokeCollateralFactor(spokeAddr);
    spokeConfigurator.restoreCollateralFactor(spokeAddr, hubAddr, underlying);
    vm.stopPrank();
    Observed memory released = _observe(_tracked[0]);
    assertFalse(released.config.paused, 'paused');
    assertFalse(released.config.frozen, 'frozen');
    assertEq(released.latest, original);
    assertEq(released.cfRecord, 0, 'CF record');
  }

  function test_rule13_oneWayPauseUndoneFromEvents() public {
    (Report memory report, uint256 states) = _walk(Walk.Undo);
    _assertNoFindings(report, states);
  }

  /// @dev The Risk Steward holds a role with every setter it could use to raise a CF, which the DAO also holds.
  /// It may revert or leave the CF at zero, but it must not raise it or end a hold.
  function test_rule14_riskStewardCannotLiftBrakes() public {
    bytes4[] memory selectors = new bytes4[](RISK_STEWARD_WRITES);
    selectors[0] = ISpokeConfigurator.updateCollateralFactor.selector;
    selectors[1] = ISpokeConfigurator.updateDynamicReserveConfig.selector;
    selectors[2] = ISpokeConfigurator.addCollateralFactor.selector;
    selectors[3] = ISpokeConfigurator.addDynamicReserveConfig.selector;
    selectors[4] = ISpokeConfigurator.addMaxLiquidationBonus.selector;
    selectors[5] = ISpokeConfigurator.addLiquidationFee.selector;
    vm.startPrank(ADMIN);
    accessManager.setTargetFunctionRole(address(spokeConfigurator), selectors, RISK_STEWARD_ROLE);
    accessManager.grantRole(RISK_STEWARD_ROLE, riskSteward, 0);
    accessManager.grantRole(RISK_STEWARD_ROLE, SPOKE_CONFIGURATOR_ADMIN, 0);
    vm.stopPrank();
    (Report memory report, uint256 states) = _walk(Walk.RiskSteward);
    _assertNoFindings(report, states);
  }

  /// @dev Rules 1, 4, 8, 9, 10, 11 and 13 for `disableBorrowing` and `disableAssetBorrowing`, from every mix of
  /// borrowable flags on the target, the other USDY reserve and a reserve outside both scopes.
  function test_borrowingLevers() public {
    Report memory report = _newReport();
    uint256[3] memory reserves = [0, _indexOf(address(spoke2), underlying), 1];
    for (uint256 flags; flags < 8; ++flags) {
      uint256 initial = vm.snapshotState();
      for (uint256 k; k < reserves.length; ++k) _setBorrowable(reserves[k], (flags >> k) & 1 == 1);
      uint256 here = vm.snapshotState();
      for (uint8 lever; lever < 4; ++lever) {
        bytes memory found = this.pullBorrowingLever(lever);
        assertTrue(vm.revertToState(here));
        _record(report, found, abi.encodePacked(uint8(flags), lever));
      }
      assertTrue(vm.deleteStateSnapshot(here));
      assertTrue(vm.revertToState(initial));
    }
    _assertNoFindings(report, 8);
  }

  /// @dev Rules 1, 4, 8, 9, 10, 11 and 13 for `deactivatePositionManager`, from every mix of active flags on the
  /// three Spokes. A second position manager must not change.
  function test_positionManagerLever() public {
    Report memory report = _newReport();
    address[3] memory spokes = _threeSpokes();
    for (uint256 flags; flags < 8; ++flags) {
      uint256 initial = vm.snapshotState();
      vm.startPrank(SPOKE_CONFIGURATOR_ADMIN);
      for (uint256 k; k < spokes.length; ++k) {
        spokeConfigurator.updatePositionManager(spokes[k], positionManager, (flags >> k) & 1 == 1);
        spokeConfigurator.updatePositionManager(spokes[k], otherPositionManager, true);
      }
      vm.stopPrank();
      uint256 here = vm.snapshotState();
      for (uint8 lever; lever < 4; ++lever) {
        bytes memory found = this.pullPositionManagerLever(lever);
        assertTrue(vm.revertToState(here));
        _record(report, found, abi.encodePacked(uint8(flags), lever));
      }
      assertTrue(vm.deleteStateSnapshot(here));
      assertTrue(vm.revertToState(initial));
    }
    _assertNoFindings(report, 8);
  }

  function replay(bytes calldata path, Walk walk) external {
    for (uint256 j; j < path.length; ++j) {
      Action action = Action(uint8(path[j]));
      Prepared memory call = _prepare(action, path[:j + 1]);
      Rules[] memory next = _nextRules(action, call);
      vm.prank(SPOKE_CONFIGURATOR_ADMIN);
      (bool ok, ) = call.to.call(call.data);
      require(ok, 'replayed action reverted');
      if (walk == Walk.Model) {
        Observed[] memory post = _observeAll(_observedCount(action, walk));
        for (uint256 i; i < post.length; ++i) _resync(next[i], post[i]);
      }
      for (uint256 i; i < next.length; ++i) _tracked[i].rules = next[i];
    }
  }

  /// @dev Returns the next state's hash, or zero when the action does not apply or reverts, and the findings:
  /// in full, or only their key hashes.
  function step(
    uint8 choice,
    bytes calldata path,
    Walk walk,
    bool full
  ) external returns (bytes32, bytes memory) {
    Transition memory t;
    t.action = Action(choice);
    t.call = _prepare(t.action, bytes.concat(path, bytes1(choice)));
    if (t.call.inapplicable) return (bytes32(0), '');
    t.before = _observeAll(_observedCount(t.action, walk));
    t.next = _nextRules(t.action, t.call);
    vm.recordLogs();
    vm.prank(SPOKE_CONFIGURATOR_ADMIN);
    (t.ok, t.reason) = t.call.to.call(t.call.data);
    t.logs = vm.getRecordedLogs();
    Found memory found = _newFound();
    if (!t.ok) {
      _checkRevert(t, walk, found);
      return (bytes32(0), _encode(found, full));
    }
    t.post = _observeAll(t.before.length);
    if (walk == Walk.Model) {
      _checkModel(t, path, found);
      for (uint256 i; i < t.post.length; ++i) _resync(t.next[i], t.post[i]);
    } else if (walk == Walk.Fields) {
      _checkFields(t, found);
    } else if (walk == Walk.Events) {
      _checkEvents(t, found);
    }
    return (_stateHash(walk, t.next[0], t.post[0]), _encode(found, full));
  }

  function runInOrder(uint8 first, uint8 second) external returns (bytes32, string memory) {
    _pull(Action(first));
    _pull(Action(second));
    Observed[] memory all = _observeAll(_tracked.length);
    bytes memory digest;
    for (uint256 i; i < all.length; ++i) digest = bytes.concat(digest, _stateKey(all[i]));
    return (keccak256(digest), _describe(all[0]));
  }

  /// @dev Undoes the one-way pause with `updatePaused(oldPaused)` for each change its events list.
  function undoOneWayPause(uint8 choice) external returns (string memory) {
    bool[] memory pausedBefore = new bool[](_tracked.length);
    for (uint256 i; i < _tracked.length; ++i) {
      pausedBefore[i] = _tracked[i].market.getReserveConfig(_tracked[i].id).paused;
    }
    vm.recordLogs();
    if (!_pull(Action(choice))) return '';
    Vm.Log[] memory logs = vm.getRecordedLogs();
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
    for (uint256 i; i < _tracked.length; ++i) {
      bool paused = _tracked[i].market.getReserveConfig(_tracked[i].id).paused;
      if (paused != pausedBefore[i]) {
        return string.concat(_tracked[i].label, paused ? ' stayed paused' : ' was unpaused');
      }
    }
    return '';
  }

  /// @dev Returns whether the write raised the CF or ended the hold, and what changed.
  function riskStewardWrite(uint8 write) external returns (bool raised, string memory) {
    Observed memory o = _observe(_tracked[0]);
    uint16 collateralFactor = _collateralFactorUpperBound(o.latest.maxLiquidationBonus) / 2;
    ISpoke.DynamicReserveConfig memory config = _copyConfig(o.latest);
    config.collateralFactor = collateralFactor;
    bytes memory data;
    if (write == 0) {
      data = abi.encodeCall(
        ISpokeConfigurator.updateCollateralFactor,
        (spokeAddr, hubAddr, underlying, o.latestKey, collateralFactor)
      );
    } else if (write == 1) {
      data = abi.encodeCall(
        ISpokeConfigurator.updateDynamicReserveConfig,
        (spokeAddr, hubAddr, underlying, o.latestKey, config)
      );
    } else if (write == 2) {
      data = abi.encodeCall(
        ISpokeConfigurator.addCollateralFactor,
        (spokeAddr, hubAddr, underlying, collateralFactor)
      );
    } else if (write == 3) {
      data = abi.encodeCall(
        ISpokeConfigurator.addDynamicReserveConfig,
        (spokeAddr, hubAddr, underlying, config)
      );
    } else if (write == 4) {
      data = abi.encodeCall(
        ISpokeConfigurator.addMaxLiquidationBonus,
        (spokeAddr, hubAddr, underlying, uint256(o.latest.maxLiquidationBonus) + 1)
      );
    } else {
      data = abi.encodeCall(
        ISpokeConfigurator.addLiquidationFee,
        (
          spokeAddr,
          hubAddr,
          underlying,
          (uint256(o.latest.liquidationFee) + 1) % PercentageMath.PERCENTAGE_FACTOR
        )
      );
    }
    vm.prank(riskSteward);
    (bool ok, ) = address(spokeConfigurator).call(data);
    if (!ok) return (false, '');
    Observed memory p = _observe(_tracked[0]);
    if (p.latest.collateralFactor != 0) {
      return (true, string.concat('CF went from 0 to ', vm.toString(p.latest.collateralFactor)));
    }
    if (p.cfRecord != o.cfRecord) {
      return (
        false,
        string.concat('CF stays 0, record went from', _heldBy(o.cfRecord), ' to none')
      );
    }
    return (false, '');
  }

  function _setBorrowable(uint256 i, bool borrowable) internal {
    vm.prank(SPOKE_CONFIGURATOR_ADMIN);
    spokeConfigurator.updateBorrowable(
      address(_tracked[i].market),
      hubAddr,
      _tracked[i].asset,
      borrowable
    );
  }

  function pullBorrowingLever(uint8 lever) external returns (bytes memory) {
    Found memory found = _newFound();
    string memory name = [
      string('disableBorrowing'),
      'disableAssetBorrowing',
      'updateBorrowable(true)',
      'updateBorrowable(false)'
    ][lever];
    Observed[] memory before = _observeAll(_tracked.length);
    (address to, bytes memory data) = _borrowingCall(lever);
    vm.recordLogs();
    vm.prank(SPOKE_CONFIGURATOR_ADMIN);
    (bool ok, bytes memory reason) = to.call(data);
    Vm.Log[] memory logs = vm.getRecordedLogs();
    if (!ok) {
      _addRevert(found, lever < 2 ? 9 : 1, name, reason);
      return _encode(found);
    }
    Observed[] memory post = _observeAll(_tracked.length);
    if (lever >= 2) {
      if (post[0].config.borrowable != (lever == 2)) {
        _add(found, 1, _ruleKey(1, string.concat(name, ' did not set borrowable')), '');
      }
      return _encode(found);
    }
    uint256[] memory events = _checkBorrowableEvents(found, name, logs, before, post);
    _checkBorrowableFlags(found, name, lever == 1, before, post, events);
    _undoBorrowable(found, name, logs, before);
    return _encode(found);
  }

  function pullPositionManagerLever(uint8 lever) external returns (bytes memory) {
    Found memory found = _newFound();
    string memory name = [
      string('deactivatePositionManager(spoke1, spoke2)'),
      'deactivatePositionManager(every Spoke)',
      'updatePositionManager(true)',
      'updatePositionManager(false)'
    ][lever];
    bool[6] memory before = _positionManagerFlags();
    bytes memory data = _positionManagerCalldata(lever);
    vm.recordLogs();
    vm.prank(SPOKE_CONFIGURATOR_ADMIN);
    (bool ok, bytes memory reason) = address(spokeConfigurator).call(data);
    Vm.Log[] memory logs = vm.getRecordedLogs();
    if (!ok) {
      _addRevert(found, lever < 2 ? 9 : 1, name, reason);
      return _encode(found);
    }
    bool[6] memory post = _positionManagerFlags();
    if (lever >= 2) {
      if (post[0] != (lever == 2)) {
        _add(found, 1, _ruleKey(1, string.concat(name, ' did not set the flag')), '');
      }
      return _encode(found);
    }
    uint256[3] memory events = _checkPositionManagerEvents(found, name, logs, before, post);
    _checkPositionManagerFlags(found, name, lever == 1, before, post, events);
    _undoPositionManager(found, name, logs, before);
    return _encode(found);
  }

  function _borrowingCall(uint8 lever) internal view returns (address, bytes memory) {
    if (lever == 0) {
      return (
        address(spokeConfigurator),
        abi.encodeCall(ISpokeConfigurator.disableBorrowing, (spokeAddr, hubAddr, underlying))
      );
    }
    if (lever == 1) {
      return (
        address(emergencySteward),
        abi.encodeCall(IEmergencySteward.disableAssetBorrowing, (hubAddr, underlying))
      );
    }
    return (
      address(spokeConfigurator),
      abi.encodeCall(
        ISpokeConfigurator.updateBorrowable,
        (spokeAddr, hubAddr, underlying, lever == 2)
      )
    );
  }

  function _checkBorrowableEvents(
    Found memory found,
    string memory name,
    Vm.Log[] memory logs,
    Observed[] memory before,
    Observed[] memory post
  ) internal view returns (uint256[] memory events) {
    events = new uint256[](_tracked.length);
    for (uint256 k; k < logs.length; ++k) {
      if (logs[k].emitter != address(spokeConfigurator)) continue;
      uint256 i = _indexOf(_topicAddress(logs[k].topics[1]), _topicAddress(logs[k].topics[3]));
      if (
        logs[k].topics[0] != ISpokeConfigurator.ReserveBorrowableUpdated.selector ||
        i == NOT_TRACKED
      ) {
        _addEvent(found, name, 'emitted an unexpected event', '');
        continue;
      }
      ++events[i];
      (, bool oldFlag, bool newFlag) = abi.decode(logs[k].data, (uint256, bool, bool));
      if (oldFlag == newFlag) {
        _addEvent(
          found,
          name,
          'emitted ReserveBorrowableUpdated for an unchanged flag',
          _tracked[i].label
        );
      } else if (oldFlag != before[i].config.borrowable || newFlag != post[i].config.borrowable) {
        _addEvent(
          found,
          name,
          'ReserveBorrowableUpdated does not match the change',
          _tracked[i].label
        );
      }
    }
  }

  function _checkBorrowableFlags(
    Found memory found,
    string memory name,
    bool assetScope,
    Observed[] memory before,
    Observed[] memory post,
    uint256[] memory events
  ) internal view {
    for (uint256 i; i < _tracked.length; ++i) {
      bool inScope = assetScope ? _tracked[i].asset == underlying : i == 0;
      bool changed = before[i].config.borrowable != post[i].config.borrowable;
      if (post[i].config.borrowable && !before[i].config.borrowable) {
        _add(found, 8, _ruleKey(8, string.concat(name, ' enabled borrowing')), _tracked[i].label);
      } else if (inScope && post[i].config.borrowable) {
        _add(
          found,
          10,
          _ruleKey(10, string.concat(name, ' left borrowing on for a reserve in scope')),
          _tracked[i].label
        );
      } else if (!inScope && changed) {
        _add(
          found,
          4,
          _ruleKey(4, string.concat(name, ' changed a reserve outside its scope')),
          _tracked[i].label
        );
      }
      if (_otherReserveFieldsChanged(before[i], post[i])) {
        _add(
          found,
          4,
          _ruleKey(4, string.concat(name, ' changed a field it is not named for')),
          _tracked[i].label
        );
      }
      if (changed && events[i] != 1) {
        _addEvent(found, name, 'changed borrowable without exactly one event', _tracked[i].label);
      }
    }
  }

  function _otherReserveFieldsChanged(
    Observed memory o,
    Observed memory p
  ) internal pure returns (bool) {
    return
      o.config.paused != p.config.paused ||
      o.config.frozen != p.config.frozen ||
      o.config.receiveSharesEnabled != p.config.receiveSharesEnabled ||
      o.config.collateralRisk != p.config.collateralRisk ||
      o.latestKey != p.latestKey;
  }

  function _undoBorrowable(
    Found memory found,
    string memory name,
    Vm.Log[] memory logs,
    Observed[] memory before
  ) internal {
    for (uint256 k; k < logs.length; ++k) {
      if (logs[k].topics[0] != ISpokeConfigurator.ReserveBorrowableUpdated.selector) continue;
      (, bool oldFlag, bool newFlag) = abi.decode(logs[k].data, (uint256, bool, bool));
      if (oldFlag == newFlag) continue;
      vm.prank(SPOKE_CONFIGURATOR_ADMIN);
      spokeConfigurator.updateBorrowable(
        _topicAddress(logs[k].topics[1]),
        _topicAddress(logs[k].topics[2]),
        _topicAddress(logs[k].topics[3]),
        oldFlag
      );
    }
    for (uint256 i; i < _tracked.length; ++i) {
      if (
        _tracked[i].market.getReserveConfig(_tracked[i].id).borrowable !=
        before[i].config.borrowable
      ) {
        _add(
          found,
          13,
          _ruleKey(13, string.concat('decisions built from the ', name, ' events did not undo it')),
          _tracked[i].label
        );
      }
    }
  }

  function _positionManagerCalldata(uint8 lever) internal view returns (bytes memory) {
    if (lever >= 2) {
      return
        abi.encodeCall(
          ISpokeConfigurator.updatePositionManager,
          (address(spoke1), positionManager, lever == 2)
        );
    }
    address[3] memory spokes = _threeSpokes();
    address[] memory scope = new address[](lever == 0 ? 2 : 3);
    for (uint256 j; j < scope.length; ++j) scope[j] = spokes[j];
    return abi.encodeCall(ISpokeConfigurator.deactivatePositionManager, (scope, positionManager));
  }

  function _checkPositionManagerEvents(
    Found memory found,
    string memory name,
    Vm.Log[] memory logs,
    bool[6] memory before,
    bool[6] memory post
  ) internal view returns (uint256[3] memory events) {
    for (uint256 k; k < logs.length; ++k) {
      if (logs[k].emitter != address(spokeConfigurator)) continue;
      if (
        logs[k].topics[0] != ISpokeConfigurator.PositionManagerUpdated.selector ||
        _topicAddress(logs[k].topics[2]) != positionManager
      ) {
        _addEvent(found, name, 'emitted an unexpected event', '');
        continue;
      }
      uint256 j = _spokeIndex(_topicAddress(logs[k].topics[1]));
      ++events[j];
      (bool oldActive, bool newActive) = abi.decode(logs[k].data, (bool, bool));
      if (oldActive == newActive) {
        _addEvent(found, name, 'emitted PositionManagerUpdated for an unchanged flag', '');
      } else if (oldActive != before[j] || newActive != post[j]) {
        _addEvent(found, name, 'PositionManagerUpdated does not match the change', '');
      }
    }
  }

  function _checkPositionManagerFlags(
    Found memory found,
    string memory name,
    bool everySpoke,
    bool[6] memory before,
    bool[6] memory post,
    uint256[3] memory events
  ) internal pure {
    for (uint256 j; j < 3; ++j) {
      bool inScope = everySpoke || j < 2;
      if (post[j] && !before[j]) {
        _add(found, 8, _ruleKey(8, string.concat(name, ' activated a position manager')), '');
      } else if (inScope && post[j]) {
        _add(found, 10, _ruleKey(10, string.concat(name, ' left a Spoke in scope active')), '');
      } else if (!inScope && post[j] != before[j]) {
        _add(found, 4, _ruleKey(4, string.concat(name, ' changed a Spoke outside its scope')), '');
      }
      if (post[j + 3] != before[j + 3]) {
        _add(found, 4, _ruleKey(4, string.concat(name, ' changed another position manager')), '');
      }
      if (post[j] != before[j] && events[j] != 1) {
        _addEvent(found, name, 'changed a flag without exactly one event', '');
      }
    }
  }

  function _undoPositionManager(
    Found memory found,
    string memory name,
    Vm.Log[] memory logs,
    bool[6] memory before
  ) internal {
    for (uint256 k; k < logs.length; ++k) {
      if (logs[k].topics[0] != ISpokeConfigurator.PositionManagerUpdated.selector) continue;
      (bool oldActive, bool newActive) = abi.decode(logs[k].data, (bool, bool));
      if (oldActive == newActive) continue;
      vm.prank(SPOKE_CONFIGURATOR_ADMIN);
      spokeConfigurator.updatePositionManager(
        _topicAddress(logs[k].topics[1]),
        _topicAddress(logs[k].topics[2]),
        oldActive
      );
    }
    bool[6] memory undone = _positionManagerFlags();
    for (uint256 j; j < 3; ++j) {
      if (undone[j] != before[j]) {
        _add(
          found,
          13,
          _ruleKey(13, string.concat('decisions built from the ', name, ' events did not undo it')),
          ''
        );
      }
    }
  }

  function _addRevert(
    Found memory found,
    uint256 rule,
    string memory name,
    bytes memory reason
  ) internal pure {
    _add(
      found,
      rule,
      _ruleKey(rule, string.concat(name, ' reverted with ', _errorName(reason))),
      ''
    );
  }

  function _walk(Walk walk) internal returns (Report memory, uint256) {
    Search memory search = Search(
      walk,
      new bytes[](MAX_STATES),
      new bytes32[](STATE_TABLE_SIZE),
      1,
      _newReport()
    );
    _insert(search.seen, _stateHash(walk, _tracked[0].rules, _observe(_tracked[0])));
    uint256 initial = vm.snapshotState();
    for (uint256 i; i < search.states; ++i) {
      this.replay(search.paths[i], walk);
      _expand(search, search.paths[i]);
      assertTrue(vm.revertToState(initial));
    }
    return (search.report, search.states);
  }

  function _expand(Search memory search, bytes memory path) internal {
    uint256 here = vm.snapshotState();
    if (search.walk == Walk.Order) _checkOrders(path, here, search.report);
    else if (search.walk == Walk.Undo) _checkUndo(path, here, search.report);
    else if (search.walk == Walk.RiskSteward) _checkRiskSteward(path, here, search.report);
    for (uint8 choice; choice < ACTION_COUNT; ++choice) {
      uint256 freeMemory = _freeMemoryPointer();
      (bytes32 next, bytes memory hashes) = this.step(choice, path, search.walk, false);
      assertTrue(vm.revertToState(here));
      bool isNew = next != bytes32(0) && _insert(search.seen, next);
      if (_countKnown(search.report, hashes)) {
        _recordNewFindings(search, path, choice, here);
      } else if (!isNew) {
        _setFreeMemoryPointer(freeMemory);
        continue;
      }
      if (isNew) {
        require(search.states < MAX_STATES, 'too many states');
        search.paths[search.states++] = bytes.concat(path, bytes1(choice));
      }
    }
    assertTrue(vm.deleteStateSnapshot(here));
  }

  function _recordNewFindings(
    Search memory search,
    bytes memory path,
    uint8 choice,
    uint256 here
  ) internal {
    (, bytes memory found) = this.step(choice, path, search.walk, true);
    assertTrue(vm.revertToState(here));
    bytes memory nextPath = bytes.concat(path, bytes1(choice));
    (uint256[] memory rules, string[] memory keys, string[] memory details) = abi.decode(
      found,
      (uint256[], string[], string[])
    );
    for (uint256 k; k < keys.length; ++k) {
      if (_findingIndex(search.report, keccak256(bytes(keys[k]))) == NOT_TRACKED) {
        _recordOne(search.report, rules[k], keys[k], details[k], nextPath);
      }
    }
  }

  /// @dev Counts the findings already reported and returns true if any is new.
  function _countKnown(
    Report memory report,
    bytes memory hashes
  ) internal pure returns (bool anyNew) {
    if (hashes.length == 0) return false;
    bytes32[] memory keyHashes = abi.decode(hashes, (bytes32[]));
    for (uint256 k; k < keyHashes.length; ++k) {
      uint256 j = _findingIndex(report, keyHashes[k]);
      if (j == NOT_TRACKED) anyNew = true;
      else ++report.items[j].count;
    }
  }

  /// @dev The walk takes hundreds of thousands of steps, so it frees what a step without news allocated.
  function _freeMemoryPointer() internal pure returns (uint256 pointer) {
    assembly ('memory-safe') {
      pointer := mload(0x40)
    }
  }

  function _setFreeMemoryPointer(uint256 pointer) internal pure {
    assembly ('memory-safe') {
      mstore(0x40, pointer)
    }
  }

  function _checkOrders(bytes memory path, uint256 here, Report memory report) internal {
    Action[9] memory brakes = [
      Action.FreezeAsset,
      Action.ZeroAssetCF,
      Action.FreezeSpoke,
      Action.PauseSpoke,
      Action.PauseSpokeAndZeroCF,
      Action.FreezeReserve,
      Action.PauseReserve,
      Action.PauseReserveAndZeroCF,
      Action.ZeroReserveCF
    ];
    Action[7] memory releases = [
      Action.UnfreezeAsset,
      Action.RestoreAssetCF,
      Action.UnfreezeSpoke,
      Action.UnpauseSpoke,
      Action.RestoreSpokeCF,
      Action.UnfreezeReserve,
      Action.RestoreReserveCF
    ];
    for (uint256 i; i < brakes.length; ++i) {
      for (uint256 j = i + 1; j < brakes.length; ++j) {
        _compareOrders(brakes[i], brakes[j], path, here, report);
      }
    }
    for (uint256 i; i < releases.length; ++i) {
      for (uint256 j = i + 1; j < releases.length; ++j) {
        _compareOrders(releases[i], releases[j], path, here, report);
      }
    }
  }

  function _compareOrders(
    Action x,
    Action y,
    bytes memory path,
    uint256 here,
    Report memory report
  ) internal {
    (bytes32 xFirst, string memory xFirstState) = this.runInOrder(uint8(x), uint8(y));
    assertTrue(vm.revertToState(here));
    (bytes32 yFirst, string memory yFirstState) = this.runInOrder(uint8(y), uint8(x));
    assertTrue(vm.revertToState(here));
    if (xFirst == yFirst) return;
    string memory pair = string.concat(_name(x), ' and ', _name(y));
    _recordOne(
      report,
      7,
      _ruleKey(7, string.concat(pair, ' end in different states')),
      _orderDetail(x, xFirstState, y, yFirstState),
      path
    );
  }

  function _orderDetail(
    Action x,
    string memory xFirstState,
    Action y,
    string memory yFirstState
  ) internal pure returns (string memory) {
    return
      string.concat(_name(x), ' first: ', xFirstState, ' | ', _name(y), ' first: ', yFirstState);
  }

  function _checkUndo(bytes memory path, uint256 here, Report memory report) internal {
    Action[2] memory oneWay = [Action.PauseReserve, Action.PauseReserveAndZeroCF];
    for (uint256 k; k < oneWay.length; ++k) {
      string memory failure = this.undoOneWayPause(uint8(oneWay[k]));
      assertTrue(vm.revertToState(here));
      if (bytes(failure).length == 0) continue;
      _recordOne(
        report,
        13,
        _ruleKey(
          13,
          string.concat('decisions built from the ', _name(oneWay[k]), ' events did not undo it')
        ),
        failure,
        bytes.concat(path, bytes1(uint8(oneWay[k])))
      );
    }
  }

  function _checkRiskSteward(bytes memory path, uint256 here, Report memory report) internal {
    Observed memory o = _observe(_tracked[0]);
    if (o.latest.collateralFactor != 0) return;
    string[6] memory names = [
      string('updateCollateralFactor'),
      'updateDynamicReserveConfig',
      'addCollateralFactor',
      'addDynamicReserveConfig',
      'addMaxLiquidationBonus',
      'addLiquidationFee'
    ];
    for (uint8 write; write < RISK_STEWARD_WRITES; ++write) {
      (bool raised, string memory failure) = this.riskStewardWrite(write);
      assertTrue(vm.revertToState(here));
      if (bytes(failure).length == 0) continue;
      string memory what = o.cfRecord == 0
        ? ' raised a CF the DAO set to zero'
        : raised
          ? ' raised a CF a brake holds'
          : " ended a brake's hold on the CF";
      _recordOne(
        report,
        14,
        _ruleKey(14, string.concat('Risk Steward ', names[write], what)),
        failure,
        path
      );
    }
  }

  function _checkRevert(Transition memory t, Walk walk, Found memory found) internal pure {
    bool decision = t.action >= Action.DaoFreeze;
    if (decision ? walk != Walk.Model : walk != Walk.Reverts) return;
    uint256 rule = decision ? 1 : 9;
    _add(
      found,
      rule,
      _ruleKey(rule, string.concat(_name(t.action), ' reverted with ', _errorName(t.reason))),
      string.concat('target before: ', _describe(t.before[0]))
    );
  }

  function _checkModel(Transition memory t, bytes memory path, Found memory found) internal view {
    for (uint256 i; i < t.before.length; ++i) {
      for (uint8 group; group < 3; ++group) _checkGroup(t, path, found, i, group);
    }
    if ((t.next[0].freezeHolds & RESERVE) != 0 && (_tracked[0].rules.freezeHolds & RESERVE) == 0) {
      _add(
        found,
        12,
        _ruleKey(
          12,
          string.concat('freeze hold is not recorded [', _name(t.action), ', frozen record]')
        ),
        'getFrozenByBulkLevers has no single-reserve flag'
      );
    }
  }

  function _checkGroup(
    Transition memory t,
    bytes memory path,
    Found memory found,
    uint256 i,
    uint8 group
  ) internal view {
    bool record;
    {
      Rules memory rules = _tracked[i].rules;
      if (!_valueMatches(rules, t.before[i], group)) return;
      if (_valueMatches(t.next[i], t.post[i], group)) {
        if (
          !_recordMatches(rules, t.before[i], group) || _recordMatches(t.next[i], t.post[i], group)
        ) return;
        record = true;
      }
    }
    (uint256 rule, string memory key) = _divergenceKey(t, path, i, group, record);
    _add(found, rule, key, _modelDetail(t, i, group));
  }

  function _divergenceKey(
    Transition memory t,
    bytes memory path,
    uint256 i,
    uint8 group,
    bool record
  ) internal view returns (uint256 rule, string memory) {
    string memory why;
    if (_inScope(t.action, i)) {
      (rule, why) = _classify(
        t.action,
        group,
        _tracked[i].rules,
        _recordOf(t.post[i], group),
        path,
        record
      );
    } else {
      (rule, why) = (_isBulk(t.action) ? 10 : 4, 'changed a reserve outside its scope');
    }
    string memory where = string.concat(
      _name(t.action),
      ', ',
      _groupName(group),
      record ? ' record' : '',
      ', ',
      _role(i)
    );
    return (rule, _ruleKey(rule, string.concat(why, ' [', where, ']')));
  }

  function _modelDetail(
    Transition memory t,
    uint256 i,
    uint8 group
  ) internal view returns (string memory) {
    string memory head = string.concat(
      _tracked[i].label,
      ' ',
      _groupName(group),
      ': before ',
      _describeRules(_tracked[i].rules, group)
    );
    return
      string.concat(
        head,
        '; the rules say ',
        _describeRules(t.next[i], group),
        '; got ',
        _describeObserved(t.post[i], group)
      );
  }

  /// @dev Names the rule a divergence breaks, from the action's effect on the field and the field's holds before.
  function _classify(
    Action action,
    uint8 group,
    Rules memory before,
    uint8 postRecord,
    bytes memory path,
    bool record
  ) internal pure returns (uint256, string memory) {
    Effect effect = _effect(action, group);
    if (effect == Effect.Decide) {
      return (1, record ? 'decision did not end the holds' : 'decision did not set the field');
    }
    if (effect == Effect.None) {
      if (action >= Action.DaoFreeze) {
        return (
          1,
          record ? 'decision changed the holds on another field' : 'decision changed another field'
        );
      }
      if (_isRelease(action)) return (6, 'release changed a field it does not release');
      return (4, 'brake changed a field it is not named for');
    }
    if (effect == Effect.OneWay) {
      return (
        8,
        record ? 'one-way brake left a releasable hold' : 'one-way brake did not set the field'
      );
    }
    uint8 holds = _holdsOf(before, group);
    uint8 tag = _scope(action);
    if (effect == Effect.Brake) {
      if (_isSafe(before, group) && holds == 0) {
        return (
          group == PAUSED && before.pausedOneWay ? 8 : 2,
          'brake recorded a hold on a field already at its safe value'
        );
      }
      if (!record) return (_isBulk(action) ? 10 : 4, 'brake did not set the safe value');
      if ((holds & ~postRecord & ~RESERVE) != 0) return (5, "brake dropped another brake's hold");
      return (12, 'brake did not record its hold');
    }
    if ((holds & tag) == 0) {
      if (!_isSafe(before, group) || holds != 0) {
        return (
          6,
          record
            ? 'release changed holds it does not own'
            : 'release changed a field it does not hold'
        );
      }
      if (group == PAUSED && before.pausedOneWay) return (8, 'release lifted a one-way brake');
      return (
        _brakedSinceDecision(path, group) ? 2 : 1,
        record ? 'release changed the holds on a decided field' : 'release lifted a decided field'
      );
    }
    if (record) {
      if ((postRecord & tag) != 0) return (3, 'release kept its own hold');
      return (5, "release dropped another brake's hold");
    }
    if (holds != tag) return (5, 'release lifted a field another brake still holds');
    return (3, 'last release did not return the field to its value before the brakes');
  }

  /// @dev True if a brake reached the field after its last decision, so the release loosened a field the brake
  /// found already safe (rule 2) rather than one a decision should have freed from every hold (rule 1).
  function _brakedSinceDecision(bytes memory path, uint8 group) internal pure returns (bool) {
    for (uint256 j = path.length; j > 0; --j) {
      Effect effect = _effect(Action(uint8(path[j - 1])), group);
      if (effect == Effect.Decide) return false;
      if (effect == Effect.Brake || effect == Effect.OneWay) return true;
    }
    return true;
  }

  function _checkFields(Transition memory t, Found memory found) internal view {
    if (t.action >= Action.DaoFreeze) return;
    for (uint256 i; i < t.before.length; ++i) {
      Observed memory o = t.before[i];
      Observed memory p = t.post[i];
      bool inScope = _inScope(t.action, i);
      if (
        p.config.borrowable != o.config.borrowable ||
        p.config.receiveSharesEnabled != o.config.receiveSharesEnabled ||
        p.config.collateralRisk != o.config.collateralRisk
      ) _addField(found, t.action, i, 'changed a reserve config field it is not named for');
      if (
        (!inScope || _effect(t.action, PAUSED) == Effect.None) && p.config.paused != o.config.paused
      ) _addField(found, t.action, i, 'changed paused');
      if (
        (!inScope || _effect(t.action, FROZEN) == Effect.None) && p.config.frozen != o.config.frozen
      ) _addField(found, t.action, i, 'changed frozen');
      bool newKey = p.latestKey != o.latestKey;
      if (
        (!inScope || _effect(t.action, CF) == Effect.None) && (newKey || !_eq(p.latest, o.latest))
      ) {
        _addField(found, t.action, i, 'changed the dynamic config');
      }
      if (newKey && p.latestKey != o.latestKey + 1) {
        _addField(found, t.action, i, 'added more than one dynamic config');
      }
      if (!_eq(_configAt(i, o.latestKey), o.latest)) {
        _addField(found, t.action, i, 'rewrote the config at the previous latest key');
      }
      if (o.cfRecord != 0 && !_eq(_configAt(i, o.savedKey), o.saved)) {
        _addField(found, t.action, i, 'rewrote the saved config');
      }
      if (
        inScope &&
        newKey &&
        _effect(t.action, CF) == Effect.Brake &&
        (p.latest.collateralFactor != 0 ||
          p.latest.maxLiquidationBonus != o.latest.maxLiquidationBonus ||
          p.latest.liquidationFee != o.latest.liquidationFee)
      ) _addField(found, t.action, i, 'zeroing the CF changed more than the CF');
    }
  }

  function _addField(
    Found memory found,
    Action action,
    uint256 i,
    string memory what
  ) internal view {
    _add(
      found,
      4,
      _ruleKey(4, string.concat(_name(action), ' ', what, ' [', _role(i), ']')),
      _tracked[i].label
    );
  }

  function _checkEvents(Transition memory t, Found memory found) internal view {
    if (t.action >= Action.DaoFreeze) return;
    string memory name = _name(t.action);
    uint256[] memory events = new uint256[](_tracked.length * 5);
    for (uint256 k; k < t.logs.length; ++k) {
      if (t.logs[k].emitter != address(spokeConfigurator)) continue;
      _checkEvent(t, found, name, events, t.logs[k]);
    }
    for (uint256 i; i < t.before.length; ++i) {
      bool[5] memory changed = _changedFields(t.before[i], t.post[i]);
      for (uint256 field; field < 5; ++field) {
        if (!changed[field] || events[i * 5 + field] == 1) continue;
        _addEvent(
          found,
          name,
          string.concat('changed ', _fieldName(field), ' without exactly one event'),
          _tracked[i].label
        );
      }
    }
  }

  function _checkEvent(
    Transition memory t,
    Found memory found,
    string memory name,
    uint256[] memory events,
    Vm.Log memory log
  ) internal view {
    uint256 i = _indexOf(_topicAddress(log.topics[1]), _topicAddress(log.topics[3]));
    if (i == NOT_TRACKED) {
      _addEvent(found, name, 'emitted an event for a reserve outside its scope', '');
      return;
    }
    bytes32 signature = log.topics[0];
    uint256 field = _eventField(signature);
    string memory problem;
    if (field == PAUSED || field == FROZEN) {
      ++events[i * 5 + field];
      problem = _flagEventProblem(t.before[i], t.post[i], field, log.data);
    } else if (field != NOT_TRACKED) {
      ++events[i * 5 + field];
      problem = _dynamicEventProblem(t.before[i], t.post[i], field, log.data);
    } else if (signature == ISpokeConfigurator.SavedDynamicConfigKeyUpdated.selector) {
      (, , uint32 newSavedKey) = abi.decode(log.data, (uint256, uint32, uint32));
      if (newSavedKey != t.post[i].savedKey) {
        problem = 'SavedDynamicConfigKeyUpdated does not match the record';
      }
    } else {
      problem = 'emitted an unexpected event';
    }
    if (bytes(problem).length != 0) _addEvent(found, name, problem, _tracked[i].label);
  }

  function _flagEventProblem(
    Observed memory o,
    Observed memory p,
    uint256 field,
    bytes memory data
  ) internal pure returns (string memory) {
    string memory eventName = field == PAUSED ? 'ReservePausedUpdated' : 'ReserveFrozenUpdated';
    (, bool oldFlag, bool newFlag) = abi.decode(data, (uint256, bool, bool));
    if (oldFlag == newFlag) {
      return string.concat('emitted ', eventName, ' for a flag it left unchanged');
    }
    bool wasSet = field == PAUSED ? o.config.paused : o.config.frozen;
    bool isSet = field == PAUSED ? p.config.paused : p.config.frozen;
    if (oldFlag != wasSet || newFlag != isSet) {
      return string.concat(eventName, ' does not match the change');
    }
    return '';
  }

  /// @dev Adding a dynamic config emits an event for every field, so unchanged values are expected.
  function _dynamicEventProblem(
    Observed memory o,
    Observed memory p,
    uint256 field,
    bytes memory data
  ) internal pure returns (string memory) {
    (, uint32 oldKey, uint32 newKey, uint256 oldValue, uint256 newValue) = abi.decode(
      data,
      (uint256, uint32, uint32, uint256, uint256)
    );
    if (
      oldKey != o.latestKey ||
      newKey != p.latestKey ||
      oldValue != _dynamicValue(o.latest, field) ||
      newValue != _dynamicValue(p.latest, field)
    ) return string.concat(_dynamicEventName(field), ' does not match the change');
    return '';
  }

  function _changedFields(
    Observed memory o,
    Observed memory p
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

  function _fieldName(uint256 field) internal pure returns (string memory) {
    return
      [string('paused'), 'frozen', 'the CF', 'the max liquidation bonus', 'the liquidation fee'][
        field
      ];
  }

  function _addEvent(
    Found memory found,
    string memory name,
    string memory what,
    string memory where
  ) internal pure {
    _add(found, 11, _ruleKey(11, string.concat(name, ' ', what)), where);
  }

  /// @dev Index of the field the event reports, in the order of `_changedFields`.
  function _eventField(bytes32 signature) internal pure returns (uint256) {
    if (signature == ISpokeConfigurator.ReservePausedUpdated.selector) return PAUSED;
    if (signature == ISpokeConfigurator.ReserveFrozenUpdated.selector) return FROZEN;
    if (signature == ISpokeConfigurator.CollateralFactorUpdated.selector) return 2;
    if (signature == ISpokeConfigurator.MaxLiquidationBonusUpdated.selector) return 3;
    if (signature == ISpokeConfigurator.LiquidationFeeUpdated.selector) return 4;
    return NOT_TRACKED;
  }

  function _dynamicEventName(uint256 field) internal pure returns (string memory) {
    if (field == 2) return 'CollateralFactorUpdated';
    if (field == 3) return 'MaxLiquidationBonusUpdated';
    return 'LiquidationFeeUpdated';
  }

  function _dynamicValue(
    ISpoke.DynamicReserveConfig memory config,
    uint256 field
  ) internal pure returns (uint256) {
    if (field == 2) return config.collateralFactor;
    if (field == 3) return config.maxLiquidationBonus;
    return config.liquidationFee;
  }

  /// @dev The rules for one action on one reserve in its scope.
  function _next(
    Rules memory m,
    Action action,
    uint16 value,
    bool atSavedKey
  ) internal pure returns (Rules memory) {
    uint8 tag = _scope(action);
    Effect pause = _effect(action, PAUSED);
    if (pause == Effect.Brake && !m.paused) {
      (m.paused, m.pauseHeld) = (true, true);
    } else if (pause == Effect.OneWay) {
      (m.paused, m.pauseHeld, m.pausedOneWay) = (true, false, true);
    } else if (pause == Effect.Release && m.pauseHeld) {
      (m.paused, m.pauseHeld) = (false, false);
    } else if (pause == Effect.Decide) {
      (m.paused, m.pauseHeld, m.pausedOneWay) = (action == Action.DaoPause, false, false);
    }

    Effect freeze = _effect(action, FROZEN);
    if (freeze == Effect.Brake) {
      if (!m.frozen) (m.frozen, m.freezeHolds) = (true, tag);
      else if (m.freezeHolds != 0) m.freezeHolds |= tag;
    } else if (freeze == Effect.Release && (m.freezeHolds & tag) != 0) {
      m.freezeHolds &= ~tag;
      m.frozen = m.freezeHolds != 0;
    } else if (freeze == Effect.Decide) {
      (m.frozen, m.freezeHolds) = (action == Action.DaoFreeze, 0);
    }

    Effect collateralFactor = _effect(action, CF);
    if (collateralFactor == Effect.Brake) {
      if (m.latest.collateralFactor != 0) {
        m.back = _copyConfig(m.latest);
        m.latest.collateralFactor = 0;
        m.cfHolds = tag;
      } else if (m.cfHolds != 0) {
        m.cfHolds |= tag;
      }
    } else if (collateralFactor == Effect.Release && (m.cfHolds & tag) != 0) {
      m.cfHolds &= ~tag;
      if (m.cfHolds == 0) m.latest = _copyConfig(m.back);
    } else if (collateralFactor == Effect.Decide) {
      if (atSavedKey) {
        if (m.cfHolds != 0) _write(m.back, action, value);
      } else {
        _write(m.latest, action, value);
        m.cfHolds = 0;
      }
    }
    if (m.cfHolds == 0) m.back = ISpoke.DynamicReserveConfig(0, 0, 0);
    return m;
  }

  /// @dev Adopts the Spoke's value and record for each field whose value left the rules, so later steps check
  /// the rules from where the Spoke is. Keeps what the Spoke cannot show: a one-way pause and a single-reserve
  /// freeze hold.
  function _resync(Rules memory m, Observed memory o) internal pure {
    if (!_valueMatches(m, o, PAUSED)) {
      m.pausedOneWay = o.config.paused && !o.pauseRecord && m.pausedOneWay;
      (m.paused, m.pauseHeld) = (o.config.paused, o.pauseRecord);
    }
    if (!_valueMatches(m, o, FROZEN)) {
      m.freezeHolds = o.freezeRecord | (o.config.frozen ? m.freezeHolds & RESERVE : 0);
      m.frozen = o.config.frozen;
    }
    if (!_valueMatches(m, o, CF)) {
      m.latest = _copyConfig(o.latest);
      m.cfHolds = o.cfRecord;
      m.back = o.cfRecord != 0 ? _copyConfig(o.saved) : ISpoke.DynamicReserveConfig(0, 0, 0);
    }
  }

  function _write(
    ISpoke.DynamicReserveConfig memory config,
    Action action,
    uint16 value
  ) internal pure {
    if (action == Action.DaoAddFee || action == Action.DaoUpdateFeeAtKey) {
      config.liquidationFee = value;
    } else if (action == Action.DaoAddBonus) {
      config.maxLiquidationBonus = value;
    } else {
      config.collateralFactor = value;
    }
  }

  function _effect(Action action, uint8 group) internal pure returns (Effect) {
    if (action >= Action.DaoFreeze) {
      if (group == FROZEN) {
        return action <= Action.DaoUnfreeze ? Effect.Decide : Effect.None;
      }
      if (group == PAUSED) {
        return
          action == Action.DaoPause || action == Action.DaoUnpause ? Effect.Decide : Effect.None;
      }
      return action >= Action.DaoZeroCF ? Effect.Decide : Effect.None;
    }
    if (group == PAUSED) {
      if (action == Action.PauseSpoke || action == Action.PauseSpokeAndZeroCF) return Effect.Brake;
      if (action == Action.PauseReserve || action == Action.PauseReserveAndZeroCF) {
        return Effect.OneWay;
      }
      return action == Action.UnpauseSpoke ? Effect.Release : Effect.None;
    }
    if (group == FROZEN) {
      if (
        action == Action.FreezeAsset ||
        action == Action.FreezeSpoke ||
        action == Action.FreezeReserve
      ) return Effect.Brake;
      if (
        action == Action.UnfreezeAsset ||
        action == Action.UnfreezeSpoke ||
        action == Action.UnfreezeReserve
      ) return Effect.Release;
      return Effect.None;
    }
    if (
      action == Action.FreezeAsset ||
      action == Action.ZeroAssetCF ||
      action == Action.FreezeSpoke ||
      action == Action.PauseSpokeAndZeroCF ||
      action == Action.FreezeReserve ||
      action == Action.PauseReserveAndZeroCF ||
      action == Action.ZeroReserveCF
    ) return Effect.Brake;
    if (
      action == Action.RestoreAssetCF ||
      action == Action.RestoreSpokeCF ||
      action == Action.RestoreReserveCF
    ) return Effect.Release;
    return Effect.None;
  }

  function _scope(Action action) internal pure returns (uint8) {
    if (action <= Action.RestoreAssetCF) return ASSET;
    if (action <= Action.RestoreSpokeCF) return SPOKE;
    return RESERVE;
  }

  /// @dev The model walk observes only the target after a single-reserve action, which leaves the others alone.
  function _observedCount(Action action, Walk walk) internal view returns (uint256) {
    if (walk == Walk.Fields || walk == Walk.Events || (walk == Walk.Model && _isBulk(action))) {
      return _tracked.length;
    }
    return 1;
  }

  function _isBulk(Action action) internal pure returns (bool) {
    return action <= Action.RestoreSpokeCF;
  }

  function _isRelease(Action action) internal pure returns (bool) {
    return
      _effect(action, PAUSED) == Effect.Release ||
      _effect(action, FROZEN) == Effect.Release ||
      _effect(action, CF) == Effect.Release;
  }

  function _inScope(Action action, uint256 i) internal view returns (bool) {
    uint8 scope = _scope(action);
    if (scope == ASSET) return _tracked[i].asset == underlying;
    if (scope == SPOKE) return address(_tracked[i].market) == spokeAddr;
    return i == 0;
  }

  function _isSafe(Rules memory m, uint8 group) internal pure returns (bool) {
    if (group == PAUSED) return m.paused;
    if (group == FROZEN) return m.frozen;
    return m.latest.collateralFactor == 0;
  }

  function _holdsOf(Rules memory m, uint8 group) internal pure returns (uint8) {
    if (group == PAUSED) return m.pauseHeld ? SPOKE : 0;
    if (group == FROZEN) return m.freezeHolds;
    return m.cfHolds;
  }

  function _valueMatches(
    Rules memory m,
    Observed memory o,
    uint8 group
  ) internal pure returns (bool) {
    if (group == PAUSED) return o.config.paused == m.paused;
    if (group == FROZEN) return o.config.frozen == m.frozen;
    return _eq(o.latest, m.latest);
  }

  /// @dev Leaves out single-reserve freeze holds, which the Spoke has no flag for. `_checkModel` reports that once.
  function _recordMatches(
    Rules memory m,
    Observed memory o,
    uint8 group
  ) internal pure returns (bool) {
    if (group == PAUSED) return o.pauseRecord == m.pauseHeld;
    if (group == FROZEN) return o.freezeRecord == (m.freezeHolds & ~RESERVE);
    return o.cfRecord == m.cfHolds && (m.cfHolds == 0 || _eq(o.saved, m.back));
  }

  function _recordOf(Observed memory o, uint8 group) internal pure returns (uint8) {
    if (group == PAUSED) return o.pauseRecord ? SPOKE : 0;
    if (group == FROZEN) return o.freezeRecord;
    return o.cfRecord;
  }

  function _nextRules(
    Action action,
    Prepared memory call
  ) internal view returns (Rules[] memory next) {
    next = new Rules[](_tracked.length);
    for (uint256 i; i < next.length; ++i) {
      next[i] = _tracked[i].rules;
      if (_inScope(action, i))
        next[i] = _next(next[i], action, call.value, i == 0 && call.atSavedKey);
    }
  }

  /// @dev DAO values come from the reserve's current configs, so every decision is valid. The `AtKey` updates
  /// target the saved key while the Spoke records a CF hold, else the latest key.
  function _prepare(
    Action action,
    bytes memory seedPath
  ) internal view returns (Prepared memory p) {
    Observed memory o = _observe(_tracked[0]);
    p.atSavedKey =
      (action == Action.DaoUpdateFeeAtKey ||
        action == Action.DaoUpdateCFAtKey ||
        action == Action.DaoUpdateConfigAtKey) && o.cfRecord != 0;
    ISpoke.DynamicReserveConfig memory config = p.atSavedKey ? o.saved : o.latest;
    if (action >= Action.DaoFreeze) p.value = _value(action, config, uint256(keccak256(seedPath)));
    p.inapplicable = action == Action.DaoUpdateFeeAtKey && config.collateralFactor == 0;
    if (_isBulk(action)) {
      (p.to, p.data) = (address(emergencySteward), _stewardCalldata(action));
    } else {
      (p.to, p.data) = (address(spokeConfigurator), _configuratorCalldata(action, o, p));
    }
  }

  function _value(
    Action action,
    ISpoke.DynamicReserveConfig memory config,
    uint256 seed
  ) internal pure returns (uint16) {
    if (action <= Action.DaoZeroCF) return 0;
    if (action == Action.DaoAddFee || action == Action.DaoUpdateFeeAtKey) {
      return uint16(bound(seed, 0, PercentageMath.PERCENTAGE_FACTOR));
    }
    if (action == Action.DaoAddBonus) {
      uint256 upper = config.collateralFactor == 0
        ? MAX_LIQUIDATION_BONUS
        : _maxLiquidationBonusUpperBound(config.collateralFactor);
      if (upper > MAX_LIQUIDATION_BONUS) upper = MAX_LIQUIDATION_BONUS;
      return uint16(bound(seed, MIN_LIQUIDATION_BONUS, upper));
    }
    return uint16(bound(seed, 1, _collateralFactorUpperBound(config.maxLiquidationBonus)));
  }

  function _stewardCalldata(Action action) internal view returns (bytes memory) {
    if (action == Action.FreezeAsset) {
      return abi.encodeCall(IEmergencySteward.freezeAsset, (hubAddr, underlying));
    }
    if (action == Action.UnfreezeAsset) {
      return abi.encodeCall(IEmergencySteward.unfreezeAsset, (hubAddr, underlying));
    }
    if (action == Action.ZeroAssetCF) {
      return abi.encodeCall(IEmergencySteward.zeroAssetCollateralFactor, (hubAddr, underlying));
    }
    if (action == Action.RestoreAssetCF) {
      return abi.encodeCall(IEmergencySteward.restoreAssetCollateralFactor, (hubAddr, underlying));
    }
    if (action == Action.FreezeSpoke)
      return abi.encodeCall(IEmergencySteward.freezeSpoke, (spokeAddr));
    if (action == Action.UnfreezeSpoke) {
      return abi.encodeCall(IEmergencySteward.unfreezeSpoke, (spokeAddr));
    }
    if (action == Action.PauseSpoke) {
      return abi.encodeCall(IEmergencySteward.pauseAllReserves, (spokeAddr));
    }
    if (action == Action.PauseSpokeAndZeroCF) {
      return abi.encodeCall(IEmergencySteward.pauseAllReservesAndZeroCF, (spokeAddr));
    }
    if (action == Action.UnpauseSpoke) {
      return abi.encodeCall(IEmergencySteward.unpauseAllReserves, (spokeAddr));
    }
    return abi.encodeCall(IEmergencySteward.restoreSpokeCollateralFactor, (spokeAddr));
  }

  function _configuratorCalldata(
    Action action,
    Observed memory o,
    Prepared memory p
  ) internal view returns (bytes memory) {
    if (action == Action.FreezeReserve) {
      return abi.encodeCall(ISpokeConfigurator.freezeReserve, (spokeAddr, hubAddr, underlying));
    }
    if (action == Action.UnfreezeReserve) {
      return abi.encodeCall(ISpokeConfigurator.unfreezeReserve, (spokeAddr, hubAddr, underlying));
    }
    if (action == Action.PauseReserve) {
      return abi.encodeCall(ISpokeConfigurator.pauseReserve, (spokeAddr, hubAddr, underlying));
    }
    if (action == Action.PauseReserveAndZeroCF) {
      return
        abi.encodeCall(ISpokeConfigurator.pauseReserveAndZeroCF, (spokeAddr, hubAddr, underlying));
    }
    if (action == Action.ZeroReserveCF) {
      return
        abi.encodeCall(ISpokeConfigurator.zeroCollateralFactor, (spokeAddr, hubAddr, underlying));
    }
    if (action == Action.RestoreReserveCF) {
      return
        abi.encodeCall(
          ISpokeConfigurator.restoreCollateralFactor,
          (spokeAddr, hubAddr, underlying)
        );
    }
    if (action == Action.DaoFreeze || action == Action.DaoUnfreeze) {
      return
        abi.encodeCall(
          ISpokeConfigurator.updateFrozen,
          (spokeAddr, hubAddr, underlying, action == Action.DaoFreeze)
        );
    }
    if (action == Action.DaoPause || action == Action.DaoUnpause) {
      return
        abi.encodeCall(
          ISpokeConfigurator.updatePaused,
          (spokeAddr, hubAddr, underlying, action == Action.DaoPause)
        );
    }
    if (action == Action.DaoZeroCF || action == Action.DaoSetCF) {
      return
        abi.encodeCall(
          ISpokeConfigurator.addCollateralFactor,
          (spokeAddr, hubAddr, underlying, p.value)
        );
    }
    if (action == Action.DaoAddFee) {
      return
        abi.encodeCall(
          ISpokeConfigurator.addLiquidationFee,
          (spokeAddr, hubAddr, underlying, p.value)
        );
    }
    if (action == Action.DaoAddBonus) {
      return
        abi.encodeCall(
          ISpokeConfigurator.addMaxLiquidationBonus,
          (spokeAddr, hubAddr, underlying, p.value)
        );
    }
    uint32 key = p.atSavedKey ? o.savedKey : o.latestKey;
    if (action == Action.DaoUpdateFeeAtKey) {
      return
        abi.encodeCall(
          ISpokeConfigurator.updateLiquidationFee,
          (spokeAddr, hubAddr, underlying, key, p.value)
        );
    }
    if (action == Action.DaoUpdateCFAtLatestKey || action == Action.DaoUpdateCFAtKey) {
      return
        abi.encodeCall(
          ISpokeConfigurator.updateCollateralFactor,
          (spokeAddr, hubAddr, underlying, key, p.value)
        );
    }
    ISpoke.DynamicReserveConfig memory config = _copyConfig(p.atSavedKey ? o.saved : o.latest);
    config.collateralFactor = p.value;
    if (action == Action.DaoAddConfig) {
      return
        abi.encodeCall(
          ISpokeConfigurator.addDynamicReserveConfig,
          (spokeAddr, hubAddr, underlying, config)
        );
    }
    return
      abi.encodeCall(
        ISpokeConfigurator.updateDynamicReserveConfig,
        (spokeAddr, hubAddr, underlying, key, config)
      );
  }

  function _pull(Action action) internal returns (bool ok) {
    Prepared memory call = _prepare(action, '');
    vm.prank(SPOKE_CONFIGURATOR_ADMIN);
    (ok, ) = call.to.call(call.data);
  }

  function _track(ISpoke market, uint256 id) internal {
    Tracked storage t = _tracked.push();
    t.market = market;
    t.id = id;
    t.asset = market.getReserve(id).underlying;
    t.label = string.concat(_spokeName(market), ' ', IERC20Metadata(t.asset).symbol());
    Observed memory o = _observe(t);
    t.rules.paused = o.config.paused;
    t.rules.frozen = o.config.frozen;
    t.rules.latest = o.latest;
  }

  function _observe(Tracked storage t) internal view returns (Observed memory o) {
    address market = address(t.market);
    o.config = t.market.getReserveConfig(t.id);
    o.latestKey = t.market.getReserve(t.id).dynamicConfigKey;
    o.latest = t.market.getDynamicReserveConfig(t.id, o.latestKey);
    o.pauseRecord = spokeConfigurator.getPausedByBulkLevers(market, hubAddr, t.asset);
    (bool byAsset, bool bySpoke) = spokeConfigurator.getFrozenByBulkLevers(
      market,
      hubAddr,
      t.asset
    );
    o.freezeRecord = (byAsset ? ASSET : 0) | (bySpoke ? SPOKE : 0);
    bool byReserve;
    (o.savedKey, byAsset, bySpoke, byReserve) = spokeConfigurator.getSavedCollateralFactor(
      market,
      hubAddr,
      t.asset
    );
    o.cfRecord = (byAsset ? ASSET : 0) | (bySpoke ? SPOKE : 0) | (byReserve ? RESERVE : 0);
    if (o.cfRecord != 0) o.saved = t.market.getDynamicReserveConfig(t.id, o.savedKey);
  }

  function _observeAll(uint256 count) internal view returns (Observed[] memory all) {
    all = new Observed[](count);
    for (uint256 i; i < count; ++i) all[i] = _observe(_tracked[i]);
  }

  function _threeSpokes() internal view returns (address[3] memory) {
    return [address(spoke1), address(spoke2), address(spoke3)];
  }

  function _spokeIndex(address market) internal view returns (uint256) {
    if (market == address(spoke1)) return 0;
    return market == address(spoke2) ? 1 : 2;
  }

  function _positionManagerFlags() internal view returns (bool[6] memory flags) {
    address[3] memory spokes = _threeSpokes();
    for (uint256 j; j < spokes.length; ++j) {
      flags[j] = ISpoke(spokes[j]).isPositionManagerActive(positionManager);
      flags[j + 3] = ISpoke(spokes[j]).isPositionManagerActive(otherPositionManager);
    }
  }

  function _configAt(
    uint256 i,
    uint32 key
  ) internal view returns (ISpoke.DynamicReserveConfig memory) {
    return _tracked[i].market.getDynamicReserveConfig(_tracked[i].id, key);
  }

  function _indexOf(address market, address asset) internal view returns (uint256) {
    for (uint256 i; i < _tracked.length; ++i) {
      if (address(_tracked[i].market) == market && _tracked[i].asset == asset) return i;
    }
    return NOT_TRACKED;
  }

  /// @dev Everything a later action can depend on, without keys or values.
  function _implKey(Observed memory o) internal pure returns (bytes memory) {
    return
      abi.encode(
        o.config.paused,
        o.pauseRecord,
        o.config.frozen,
        o.freezeRecord,
        o.cfRecord,
        o.latest.collateralFactor == 0
      );
  }

  /// @dev The model walk tells states apart by rules and Spoke, the others by the Spoke alone.
  function _stateHash(
    Walk walk,
    Rules memory m,
    Observed memory o
  ) internal pure returns (bytes32) {
    return walk == Walk.Model ? _productHash(m, o) : keccak256(_implKey(o));
  }

  function _productHash(Rules memory m, Observed memory o) internal pure returns (bytes32) {
    return
      keccak256(
        abi.encode(
          m.paused,
          m.pauseHeld,
          m.pausedOneWay,
          m.frozen,
          m.freezeHolds,
          m.cfHolds,
          m.latest.collateralFactor == 0,
          _eq(m.latest, o.latest),
          m.cfHolds == 0 || _eq(m.back, o.saved),
          _implKey(o)
        )
      );
  }

  /// @dev Fields and records, without keys.
  function _stateKey(Observed memory o) internal pure returns (bytes memory) {
    return
      abi.encode(
        o.config,
        o.latest,
        o.pauseRecord,
        o.freezeRecord,
        o.cfRecord,
        o.cfRecord == 0 ? ISpoke.DynamicReserveConfig(0, 0, 0) : o.saved
      );
  }

  function _insert(bytes32[] memory table, bytes32 hash) internal pure returns (bool) {
    uint256 j = uint256(hash) % table.length;
    while (table[j] != bytes32(0)) {
      if (table[j] == hash) return false;
      j = (j + 1) % table.length;
    }
    table[j] = hash;
    return true;
  }

  function _newFound() internal pure returns (Found memory found) {
    found.rules = new uint256[](MAX_FOUND_PER_STEP);
    found.keys = new string[](MAX_FOUND_PER_STEP);
    found.details = new string[](MAX_FOUND_PER_STEP);
  }

  function _add(
    Found memory found,
    uint256 rule,
    string memory key,
    string memory detail
  ) internal pure {
    if (found.count == MAX_FOUND_PER_STEP) return;
    found.rules[found.count] = rule;
    found.keys[found.count] = key;
    found.details[found.count] = detail;
    ++found.count;
  }

  function _encode(Found memory found) internal pure returns (bytes memory) {
    return _encode(found, true);
  }

  function _encode(Found memory found, bool full) internal pure returns (bytes memory) {
    if (found.count == 0) return '';
    uint256 count = found.count;
    uint256[] memory rules = found.rules;
    string[] memory keys = found.keys;
    string[] memory details = found.details;
    assembly ('memory-safe') {
      mstore(rules, count)
      mstore(keys, count)
      mstore(details, count)
    }
    if (full) return abi.encode(rules, keys, details);
    bytes32[] memory hashes = new bytes32[](count);
    for (uint256 k; k < count; ++k) hashes[k] = keccak256(bytes(keys[k]));
    return abi.encode(hashes);
  }

  function _newReport() internal pure returns (Report memory report) {
    report.items = new Finding[](MAX_FINDINGS);
    report.hashes = new bytes32[](MAX_FINDINGS);
  }

  function _findingIndex(Report memory report, bytes32 hash) internal pure returns (uint256) {
    for (uint256 j; j < report.count; ++j) {
      if (report.hashes[j] == hash) return j;
    }
    return NOT_TRACKED;
  }

  function _record(Report memory report, bytes memory found, bytes memory path) internal pure {
    if (found.length == 0) return;
    (uint256[] memory rules, string[] memory keys, string[] memory details) = abi.decode(
      found,
      (uint256[], string[], string[])
    );
    for (uint256 k; k < keys.length; ++k) _recordOne(report, rules[k], keys[k], details[k], path);
  }

  /// @dev Keeps the first path for each finding, which is a shortest one since the walk is breadth first.
  function _recordOne(
    Report memory report,
    uint256 rule,
    string memory key,
    string memory detail,
    bytes memory path
  ) internal pure {
    bytes32 hash = keccak256(bytes(key));
    uint256 j = _findingIndex(report, hash);
    if (j != NOT_TRACKED) {
      ++report.items[j].count;
      return;
    }
    if (report.count == report.items.length) return;
    report.hashes[report.count] = hash;
    report.items[report.count++] = Finding(rule, key, detail, path, 1);
  }

  function _assertNoFindings(Report memory report, uint256 states) internal pure {
    console.log('states:', states);
    for (uint256 rule = 1; rule <= 16; ++rule) {
      for (uint256 j; j < report.count; ++j) {
        Finding memory item = report.items[j];
        if (item.rule != rule) continue;
        console.log(item.key);
        console.log(string.concat('  path: ', _pathName(item.path)));
        if (bytes(item.detail).length != 0) console.log(string.concat('  ', item.detail));
        console.log(string.concat('  seen ', vm.toString(item.count), ' times'));
      }
    }
    assertEq(report.count, 0, 'rule violations');
  }

  function _ruleKey(uint256 rule, string memory what) internal pure returns (string memory) {
    return string.concat(rule < 10 ? 'R0' : 'R', vm.toString(rule), ' ', what);
  }

  function _pathName(bytes memory path) internal pure returns (string memory name) {
    if (path.length == 0) return '(initial state)';
    for (uint256 j; j < path.length; ++j) {
      string memory step_ = uint8(path[j]) < ACTION_COUNT
        ? _name(Action(uint8(path[j])))
        : vm.toString(uint8(path[j]));
      name = j == 0 ? step_ : string.concat(name, ' > ', step_);
    }
  }

  function _name(Action action) internal pure returns (string memory) {
    return
      [
        string('freezeAsset'),
        'unfreezeAsset',
        'zeroAssetCollateralFactor',
        'restoreAssetCollateralFactor',
        'freezeSpoke',
        'unfreezeSpoke',
        'pauseAllReserves',
        'pauseAllReservesAndZeroCF',
        'unpauseAllReserves',
        'restoreSpokeCollateralFactor',
        'freezeReserve',
        'unfreezeReserve',
        'pauseReserve',
        'pauseReserveAndZeroCF',
        'zeroCollateralFactor',
        'restoreCollateralFactor',
        'updateFrozen(true)',
        'updateFrozen(false)',
        'updatePaused(true)',
        'updatePaused(false)',
        'addCollateralFactor(0)',
        'addCollateralFactor',
        'addLiquidationFee',
        'addMaxLiquidationBonus',
        'updateLiquidationFee',
        'addDynamicReserveConfig',
        'updateCollateralFactor(latest key)',
        'updateDynamicReserveConfig(latest key)',
        'updateCollateralFactor(saved key)',
        'updateDynamicReserveConfig(saved key)'
      ][uint8(action)];
  }

  function _groupName(uint8 group) internal pure returns (string memory) {
    if (group == PAUSED) return 'paused';
    if (group == FROZEN) return 'frozen';
    return 'CF';
  }

  function _role(uint256 i) internal view returns (string memory) {
    if (i == 0) return 'target reserve';
    if (address(_tracked[i].market) == spokeAddr) return 'same Spoke';
    if (_tracked[i].asset == underlying) return 'same asset';
    return 'unrelated reserve';
  }

  function _spokeName(ISpoke market) internal view returns (string memory) {
    if (market == spoke1) return 'spoke1';
    if (market == spoke2) return 'spoke2';
    return 'spoke3';
  }

  function _describe(Observed memory o) internal pure returns (string memory) {
    return
      string.concat(
        _describeObserved(o, PAUSED),
        ', ',
        _describeObserved(o, FROZEN),
        ', ',
        _describeObserved(o, CF)
      );
  }

  function _describeRules(Rules memory m, uint8 group) internal pure returns (string memory) {
    if (group == PAUSED) {
      return
        string.concat(
          m.paused ? 'paused' : 'not paused',
          m.pauseHeld ? ' held by {spoke}' : '',
          m.pausedOneWay ? ' one-way' : ''
        );
    }
    if (group == FROZEN)
      return string.concat(m.frozen ? 'frozen' : 'not frozen', _heldBy(m.freezeHolds));
    return
      string.concat(
        _configName(m.latest),
        _heldBy(m.cfHolds),
        m.cfHolds != 0 ? string.concat(', back to ', _configName(m.back)) : ''
      );
  }

  function _describeObserved(Observed memory o, uint8 group) internal pure returns (string memory) {
    if (group == PAUSED) {
      return
        string.concat(
          o.config.paused ? 'paused' : 'not paused',
          o.pauseRecord ? ' held by {spoke}' : ''
        );
    }
    if (group == FROZEN) {
      return string.concat(o.config.frozen ? 'frozen' : 'not frozen', _heldBy(o.freezeRecord));
    }
    return
      string.concat(
        _configName(o.latest),
        _heldBy(o.cfRecord),
        o.cfRecord != 0 ? string.concat(', back to ', _configName(o.saved)) : ''
      );
  }

  function _configName(ISpoke.DynamicReserveConfig memory c) internal pure returns (string memory) {
    return
      string.concat(
        'CF ',
        vm.toString(c.collateralFactor),
        ' bonus ',
        vm.toString(c.maxLiquidationBonus),
        ' fee ',
        vm.toString(c.liquidationFee)
      );
  }

  function _heldBy(uint8 bits) internal pure returns (string memory) {
    if (bits == 0) return '';
    string memory names;
    if ((bits & ASSET) != 0) names = 'asset';
    if ((bits & SPOKE) != 0)
      names = bytes(names).length == 0 ? 'spoke' : string.concat(names, ', spoke');
    if ((bits & RESERVE) != 0) {
      names = bytes(names).length == 0 ? 'reserve' : string.concat(names, ', reserve');
    }
    return string.concat(' held by {', names, '}');
  }

  function _errorName(bytes memory reason) internal pure returns (string memory) {
    if (reason.length < 4) return 'no reason';
    bytes4 selector = bytes4(reason);
    if (selector == ISpokeConfigurator.ReserveAlreadyFrozen.selector) return 'ReserveAlreadyFrozen';
    if (selector == ISpokeConfigurator.ReserveNotFrozen.selector) return 'ReserveNotFrozen';
    if (selector == ISpokeConfigurator.ReserveAlreadyPaused.selector) return 'ReserveAlreadyPaused';
    if (selector == ISpokeConfigurator.CollateralFactorAlreadyZero.selector) {
      return 'CollateralFactorAlreadyZero';
    }
    if (selector == ISpokeConfigurator.CannotRestoreFrozenReserve.selector) {
      return 'CannotRestoreFrozenReserve';
    }
    if (selector == ISpokeConfigurator.CannotRestorePausedReserve.selector) {
      return 'CannotRestorePausedReserve';
    }
    if (selector == ISpokeConfigurator.CollateralFactorNotZero.selector) {
      return 'CollateralFactorNotZero';
    }
    if (selector == ISpokeConfigurator.InvalidSavedCollateralFactor.selector) {
      return 'InvalidSavedCollateralFactor';
    }
    if (selector == ISpoke.InvalidCollateralFactor.selector) return 'InvalidCollateralFactor';
    if (selector == ISpoke.InvalidCollateralFactorAndMaxLiquidationBonus.selector) {
      return 'InvalidCollateralFactorAndMaxLiquidationBonus';
    }
    return vm.toString(abi.encodePacked(selector));
  }

  function _topicAddress(bytes32 topic) internal pure returns (address) {
    return address(uint160(uint256(topic)));
  }

  function _eq(
    ISpoke.DynamicReserveConfig memory x,
    ISpoke.DynamicReserveConfig memory y
  ) internal pure returns (bool) {
    return
      x.collateralFactor == y.collateralFactor &&
      x.maxLiquidationBonus == y.maxLiquidationBonus &&
      x.liquidationFee == y.liquidationFee;
  }

  function _copyConfig(
    ISpoke.DynamicReserveConfig memory config
  ) internal pure returns (ISpoke.DynamicReserveConfig memory) {
    return
      ISpoke.DynamicReserveConfig(
        config.collateralFactor,
        config.maxLiquidationBonus,
        config.liquidationFee
      );
  }
}
