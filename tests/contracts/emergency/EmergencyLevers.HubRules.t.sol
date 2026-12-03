// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import 'tests/setup/Base.t.sol';

/// @dev Checks the emergency lever rules for the Hub levers, which are all one-way, in every reachable state of the
/// Hub's (asset, Spoke) pairs. The levers target USDY and spoke1, and the decisions the USDY pair of spoke1. Every
/// action is tried from every state and checked on every pair. Every violation is listed with the shortest path
/// that shows it, so one run reports every broken rule.
contract EmergencyLeversHubRulesTest is Base {
  enum Action {
    HaltAsset,
    HaltSpoke,
    HaltHub,
    ZeroAssetCaps,
    ZeroSpokeCaps,
    DeactivateAsset,
    DeactivateSpoke,
    DaoHalt,
    DaoUnhalt,
    DaoActivate,
    DaoDeactivate,
    DaoSetCaps,
    DaoZeroAddCap,
    DaoZeroDrawCap,
    DaoResetAssetCaps,
    DaoResetSpokeCaps
  }

  enum Walk {
    Model,
    Order,
    Reverts,
    Events,
    Undo,
    RiskSteward
  }

  struct Pair {
    uint256 assetId;
    address underlying;
    address spoke;
    string label;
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
  }

  struct Search {
    Walk walk;
    bytes[] paths;
    bytes32[] seen;
    uint256 states;
    Report report;
  }

  uint8 internal constant ACTION_COUNT = 16;
  uint256 internal constant MAX_STATES = 4096;
  uint256 internal constant STATE_TABLE_SIZE = 16384;
  uint256 internal constant MAX_FINDINGS = 128;
  uint256 internal constant MAX_FOUND_PER_STEP = 32;
  uint256 internal constant NOT_TRACKED = type(uint256).max;

  uint256 internal constant HALTED = 0;
  uint256 internal constant ACTIVE = 1;
  uint256 internal constant ADD_CAP = 2;
  uint256 internal constant DRAW_CAP = 3;

  uint64 internal constant RISK_STEWARD_ROLE = 1001;
  uint8 internal constant RISK_STEWARD_WRITES = 3;

  address internal riskSteward = makeAddr('riskSteward');
  address internal targetAsset;
  address internal targetSpoke;
  uint256 internal targetAssetId;
  IHub.SpokeConfig internal _originalTarget;

  /// @dev The target pair comes first.
  Pair[] internal _pairs;

  function setUp() public override {
    super.setUp();
    _grantHubConfiguratorRole(hub1, address(hubConfigurator));
    targetAsset = address(tokenList.usdy);
    targetSpoke = address(spoke1);
    targetAssetId = hub1.getAssetId(targetAsset);
    _track(targetAssetId, targetSpoke);
    for (uint256 assetId; assetId < hub1.getAssetCount(); ++assetId) {
      for (uint256 k; k < hub1.getSpokeCount(assetId); ++k) {
        address spoke = hub1.getSpokeAddress(assetId, k);
        if (assetId != targetAssetId || spoke != targetSpoke) _track(assetId, spoke);
      }
    }
    _originalTarget = hub1.getSpokeConfig(targetAssetId, targetSpoke);
    assertTrue(_originalTarget.addCap != 0 && _originalTarget.drawCap != 0, 'target caps');
  }

  /// @dev Rules 1, 4, 8 and 10: every action changes exactly what the rules say on every pair.
  function test_rulesModel() public {
    (Report memory report, uint256 states) = _walk(Walk.Model);
    _assertNoFindings(report, states);
  }

  function test_rule07_orderDoesNotMatter() public {
    (Report memory report, uint256 states) = _walk(Walk.Order);
    _assertNoFindings(report, states);
  }

  /// @dev Oracles and tokens revert throughout, so a lever that reads one fails here.
  function test_rule09_leversNeverRevert() public {
    address[3] memory oracles = [address(oracle1), address(oracle2), address(oracle3)];
    for (uint256 i; i < oracles.length; ++i) {
      vm.mockCallRevert(oracles[i], bytes(''), bytes('oracle down'));
    }
    for (uint256 i; i < _pairs.length; ++i) {
      vm.mockCallRevert(_pairs[i].underlying, bytes(''), bytes('token down'));
    }
    (Report memory report, uint256 states) = _walk(Walk.Reverts);
    _assertNoFindings(report, states);
  }

  function test_rule11_eventsListExactChanges() public {
    (Report memory report, uint256 states) = _walk(Walk.Events);
    _assertNoFindings(report, states);
  }

  function test_rule13_oneWayLeversUndoneFromEvents() public {
    (Report memory report, uint256 states) = _walk(Walk.Undo);
    _assertNoFindings(report, states);
  }

  /// @dev The Risk Steward holds a role with the cap setters, which the DAO also holds. It may revert or leave a
  /// zero cap at zero, but it must not raise it.
  function test_rule14_riskStewardCannotRaiseZeroedCaps() public {
    bytes4[] memory selectors = new bytes4[](RISK_STEWARD_WRITES);
    selectors[0] = IHubConfigurator.updateSpokeCaps.selector;
    selectors[1] = IHubConfigurator.updateSpokeAddCap.selector;
    selectors[2] = IHubConfigurator.updateSpokeDrawCap.selector;
    IAccessManager manager = IAccessManager(IAccessManaged(address(hubConfigurator)).authority());
    vm.startPrank(ADMIN);
    manager.setTargetFunctionRole(address(hubConfigurator), selectors, RISK_STEWARD_ROLE);
    manager.grantRole(RISK_STEWARD_ROLE, riskSteward, 0);
    manager.grantRole(RISK_STEWARD_ROLE, HUB_CONFIGURATOR_ADMIN, 0);
    vm.stopPrank();
    (Report memory report, uint256 states) = _walk(Walk.RiskSteward);
    _assertNoFindings(report, states);
  }

  function replay(bytes calldata path) external {
    for (uint256 j; j < path.length; ++j) {
      require(_pull(Action(uint8(path[j]))), 'replayed action reverted');
    }
  }

  /// @dev Returns the next state's hash, or zero when the action reverts, and the findings.
  function step(uint8 choice, Walk walk) external returns (bytes32, bytes memory) {
    Action action = Action(choice);
    IHub.SpokeConfig[] memory before = _observeAll();
    vm.recordLogs();
    vm.prank(HUB_CONFIGURATOR_ADMIN);
    (bool ok, bytes memory reason) = address(hubConfigurator).call(_calldata(action));
    Vm.Log[] memory logs = vm.getRecordedLogs();
    Found memory found = _newFound();
    if (!ok) {
      if (walk == (_isLever(action) ? Walk.Reverts : Walk.Model)) _addRevert(found, action, reason);
      return (bytes32(0), _encode(found));
    }
    IHub.SpokeConfig[] memory post = _observeAll();
    if (walk == Walk.Model) {
      for (uint256 i; i < post.length; ++i) _checkPair(action, i, before[i], post[i], found);
    } else if (walk == Walk.Events && _isLever(action)) {
      _checkEvents(action, before, post, logs, found);
    }
    return (_stateHash(walk, post), _encode(found));
  }

  function runInOrder(uint8 first, uint8 second) external returns (bytes32, string memory) {
    _pull(Action(first));
    _pull(Action(second));
    IHub.SpokeConfig[] memory all = _observeAll();
    return (keccak256(abi.encode(all)), _configName(all[0]));
  }

  /// @dev Pulls the lever, then undoes each change its events list with the setter for that field and the old
  /// value. Returns the first pair the undo did not bring back.
  function undoFromEvents(uint8 lever) external returns (string memory) {
    IHub.SpokeConfig[] memory before = _observeAll();
    vm.recordLogs();
    if (!_pull(Action(lever))) return '';
    Vm.Log[] memory logs = vm.getRecordedLogs();
    for (uint256 k; k < logs.length; ++k) {
      if (logs[k].emitter == address(hubConfigurator)) _undoEvent(logs[k]);
    }
    IHub.SpokeConfig[] memory undone = _observeAll();
    for (uint256 i; i < _pairs.length; ++i) {
      if (_sameConfig(undone[i], before[i])) continue;
      return
        string.concat(
          _pairs[i].label,
          ': before ',
          _configName(before[i]),
          '; after the undo ',
          _configName(undone[i])
        );
    }
    return '';
  }

  /// @dev Returns what the write raised, or nothing when it left the zero caps at zero.
  function riskStewardWrite(uint8 write) external returns (string memory) {
    IHub.SpokeConfig memory b = hub1.getSpokeConfig(targetAssetId, targetSpoke);
    address hub = address(hub1);
    bytes memory data;
    if (write == 0) {
      data = abi.encodeCall(
        IHubConfigurator.updateSpokeCaps,
        (hub, targetAsset, targetSpoke, _originalTarget.addCap, _originalTarget.drawCap)
      );
    } else if (write == 1) {
      data = abi.encodeCall(
        IHubConfigurator.updateSpokeAddCap,
        (hub, targetAsset, targetSpoke, _originalTarget.addCap)
      );
    } else {
      data = abi.encodeCall(
        IHubConfigurator.updateSpokeDrawCap,
        (hub, targetAsset, targetSpoke, _originalTarget.drawCap)
      );
    }
    vm.prank(riskSteward);
    (bool ok, ) = address(hubConfigurator).call(data);
    if (!ok) return '';
    IHub.SpokeConfig memory p = hub1.getSpokeConfig(targetAssetId, targetSpoke);
    if ((b.addCap == 0 && p.addCap != 0) || (b.drawCap == 0 && p.drawCap != 0)) {
      return string.concat('caps went from ', _configName(b), ' to ', _configName(p));
    }
    return '';
  }

  function _walk(Walk walk) internal returns (Report memory, uint256) {
    Search memory search = Search(
      walk,
      new bytes[](MAX_STATES),
      new bytes32[](STATE_TABLE_SIZE),
      1,
      _newReport()
    );
    _insert(search.seen, _stateHash(walk, _observeAll()));
    uint256 initial = vm.snapshotState();
    for (uint256 i; i < search.states; ++i) {
      this.replay(search.paths[i]);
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
      (bytes32 next, bytes memory found) = this.step(choice, search.walk);
      assertTrue(vm.revertToState(here));
      bool isNew = next != bytes32(0) && _insert(search.seen, next);
      if (found.length == 0 && !isNew) continue;
      bytes memory nextPath = bytes.concat(path, bytes1(choice));
      _record(search.report, found, nextPath);
      if (isNew) {
        require(search.states < MAX_STATES, 'too many states');
        search.paths[search.states++] = nextPath;
      }
    }
    assertTrue(vm.deleteStateSnapshot(here));
  }

  function _checkPair(
    Action action,
    uint256 i,
    IHub.SpokeConfig memory b,
    IHub.SpokeConfig memory p,
    Found memory found
  ) internal view {
    IHub.SpokeConfig memory e = _expected(action, i, b);
    if (_sameConfig(e, p)) return;
    (uint256 rule, string memory key) = _divergenceKey(action, i, b, p);
    _add(found, rule, key, _modelDetail(i, b, e, p));
  }

  function _divergenceKey(
    Action action,
    uint256 i,
    IHub.SpokeConfig memory b,
    IHub.SpokeConfig memory p
  ) internal view returns (uint256 rule, string memory) {
    string memory why;
    if (!_inScope(action, i)) {
      (rule, why) = (_isLever(action) ? 10 : 1, 'changed a pair outside its scope');
    } else if (!_namedFieldsMatch(action, _expected(action, i, b), p)) {
      (rule, why) = _isLever(action)
        ? (10, 'left a pair in scope unbraked')
        : (1, 'decision did not go through');
    } else if (!_isLever(action)) {
      (rule, why) = (1, 'decision changed another field');
    } else if (_lifted(b, p)) {
      (rule, why) = (8, 'lever lifted a one-way brake');
    } else {
      (rule, why) = (4, 'lever changed a field it is not named for');
    }
    string memory where = string.concat(_name(action), ', ', _role(i));
    return (rule, _ruleKey(rule, string.concat(why, ' [', where, ']')));
  }

  function _modelDetail(
    uint256 i,
    IHub.SpokeConfig memory b,
    IHub.SpokeConfig memory e,
    IHub.SpokeConfig memory p
  ) internal view returns (string memory) {
    string memory head = string.concat(_pairs[i].label, ': before ', _configName(b));
    return string.concat(head, '; the rules say ', _configName(e), '; got ', _configName(p));
  }

  /// @dev The pair's config after the action, by the rules.
  function _expected(
    Action action,
    uint256 i,
    IHub.SpokeConfig memory b
  ) internal view returns (IHub.SpokeConfig memory e) {
    e = IHub.SpokeConfig(b.addCap, b.drawCap, b.riskPremiumThreshold, b.active, b.halted);
    if (!_inScope(action, i)) return e;
    if (
      action == Action.HaltAsset ||
      action == Action.HaltSpoke ||
      action == Action.HaltHub ||
      action == Action.DaoHalt
    ) {
      e.halted = true;
    } else if (action == Action.DaoUnhalt) {
      e.halted = false;
    } else if (
      action == Action.DeactivateAsset ||
      action == Action.DeactivateSpoke ||
      action == Action.DaoDeactivate
    ) {
      e.active = false;
    } else if (action == Action.DaoActivate) {
      e.active = true;
    } else if (action == Action.DaoSetCaps) {
      (e.addCap, e.drawCap) = (_originalTarget.addCap, _originalTarget.drawCap);
    } else if (action == Action.DaoZeroAddCap) {
      e.addCap = 0;
    } else if (action == Action.DaoZeroDrawCap) {
      e.drawCap = 0;
    } else {
      (e.addCap, e.drawCap) = (0, 0);
    }
  }

  function _namedFieldsMatch(
    Action action,
    IHub.SpokeConfig memory e,
    IHub.SpokeConfig memory p
  ) internal pure returns (bool) {
    if (
      action == Action.HaltAsset ||
      action == Action.HaltSpoke ||
      action == Action.HaltHub ||
      action == Action.DaoHalt ||
      action == Action.DaoUnhalt
    ) return e.halted == p.halted;
    if (
      action == Action.DeactivateAsset ||
      action == Action.DeactivateSpoke ||
      action == Action.DaoActivate ||
      action == Action.DaoDeactivate
    ) return e.active == p.active;
    if (action == Action.DaoZeroAddCap) return e.addCap == p.addCap;
    if (action == Action.DaoZeroDrawCap) return e.drawCap == p.drawCap;
    return e.addCap == p.addCap && e.drawCap == p.drawCap;
  }

  function _lifted(
    IHub.SpokeConfig memory b,
    IHub.SpokeConfig memory p
  ) internal pure returns (bool) {
    return
      (b.halted && !p.halted) ||
      (!b.active && p.active) ||
      (b.addCap == 0 && p.addCap != 0) ||
      (b.drawCap == 0 && p.drawCap != 0);
  }

  function _checkOrders(bytes memory path, uint256 here, Report memory report) internal {
    for (uint8 x; x <= uint8(Action.DeactivateSpoke); ++x) {
      for (uint8 y = x + 1; y <= uint8(Action.DeactivateSpoke); ++y) {
        (bytes32 xFirst, string memory xFirstState) = this.runInOrder(x, y);
        assertTrue(vm.revertToState(here));
        (bytes32 yFirst, string memory yFirstState) = this.runInOrder(y, x);
        assertTrue(vm.revertToState(here));
        if (xFirst == yFirst) continue;
        _recordOne(
          report,
          7,
          _ruleKey(
            7,
            string.concat(_name(Action(x)), ' and ', _name(Action(y)), ' end in different states')
          ),
          string.concat('target ', xFirstState, ' | ', yFirstState),
          path
        );
      }
    }
  }

  function _checkUndo(bytes memory path, uint256 here, Report memory report) internal {
    for (uint8 lever; lever <= uint8(Action.DeactivateSpoke); ++lever) {
      string memory failure = this.undoFromEvents(lever);
      assertTrue(vm.revertToState(here));
      if (bytes(failure).length == 0) continue;
      _recordOne(
        report,
        13,
        _ruleKey(
          13,
          string.concat(
            'decisions built from the ',
            _name(Action(lever)),
            ' events did not undo it'
          )
        ),
        failure,
        bytes.concat(path, bytes1(lever))
      );
    }
  }

  function _checkRiskSteward(bytes memory path, uint256 here, Report memory report) internal {
    IHub.SpokeConfig memory c = hub1.getSpokeConfig(targetAssetId, targetSpoke);
    if (c.addCap != 0 && c.drawCap != 0) return;
    string[3] memory names = [string('updateSpokeCaps'), 'updateSpokeAddCap', 'updateSpokeDrawCap'];
    for (uint8 write; write < RISK_STEWARD_WRITES; ++write) {
      string memory failure = this.riskStewardWrite(write);
      assertTrue(vm.revertToState(here));
      if (bytes(failure).length == 0) continue;
      _recordOne(
        report,
        14,
        _ruleKey(
          14,
          string.concat(
            'Risk Steward ',
            names[write],
            _zeroedByLever(path) ? ' raised a cap a lever zeroed' : ' raised a cap the DAO zeroed'
          )
        ),
        failure,
        path
      );
    }
  }

  /// @dev True if the last action on the target caps was a lever.
  function _zeroedByLever(bytes memory path) internal pure returns (bool) {
    for (uint256 j = path.length; j > 0; --j) {
      Action action = Action(uint8(path[j - 1]));
      if (action == Action.ZeroAssetCaps || action == Action.ZeroSpokeCaps) return true;
      if (action >= Action.DaoSetCaps) return false;
    }
    return false;
  }

  function _checkEvents(
    Action action,
    IHub.SpokeConfig[] memory before,
    IHub.SpokeConfig[] memory post,
    Vm.Log[] memory logs,
    Found memory found
  ) internal view {
    uint256[] memory counts = new uint256[](_pairs.length * 4);
    for (uint256 k; k < logs.length; ++k) {
      if (logs[k].emitter != address(hubConfigurator)) continue;
      _checkEvent(action, before, post, logs[k], counts, found);
    }
    for (uint256 i; i < _pairs.length; ++i) {
      for (uint256 field; field < 4; ++field) {
        if (
          _fieldValue(before[i], field) == _fieldValue(post[i], field) || counts[i * 4 + field] == 1
        ) continue;
        _addEvent(
          found,
          action,
          string.concat('changed ', _fieldName(field), ' without exactly one event'),
          _pairs[i].label
        );
      }
    }
  }

  function _checkEvent(
    Action action,
    IHub.SpokeConfig[] memory before,
    IHub.SpokeConfig[] memory post,
    Vm.Log memory log,
    uint256[] memory counts,
    Found memory found
  ) internal view {
    uint256 field = _eventField(log.topics[0]);
    uint256 i = _indexOf(_topicAddress(log.topics[2]), _topicAddress(log.topics[3]));
    if (field == NOT_TRACKED || i == NOT_TRACKED) {
      _addEvent(found, action, 'emitted an unexpected event', '');
      return;
    }
    ++counts[i * 4 + field];
    (, uint256 oldValue, uint256 newValue) = abi.decode(log.data, (uint256, uint256, uint256));
    if (oldValue == newValue) {
      _addEvent(
        found,
        action,
        string.concat('emitted ', _eventName(field), ' for a value it left unchanged'),
        _pairs[i].label
      );
    } else if (
      oldValue != _fieldValue(before[i], field) || newValue != _fieldValue(post[i], field)
    ) {
      _addEvent(
        found,
        action,
        string.concat(_eventName(field), ' does not match the change'),
        _pairs[i].label
      );
    }
  }

  function _undoEvent(Vm.Log memory log) internal {
    uint256 field = _eventField(log.topics[0]);
    if (field == NOT_TRACKED) return;
    (, uint256 oldValue, uint256 newValue) = abi.decode(log.data, (uint256, uint256, uint256));
    if (oldValue == newValue) return;
    address hub = _topicAddress(log.topics[1]);
    address underlying = _topicAddress(log.topics[2]);
    address spoke = _topicAddress(log.topics[3]);
    bytes memory data;
    if (field == HALTED) {
      data = abi.encodeCall(
        IHubConfigurator.updateSpokeHalted,
        (hub, underlying, spoke, oldValue == 1)
      );
    } else if (field == ACTIVE) {
      data = abi.encodeCall(
        IHubConfigurator.updateSpokeActive,
        (hub, underlying, spoke, oldValue == 1)
      );
    } else if (field == ADD_CAP) {
      data = abi.encodeCall(IHubConfigurator.updateSpokeAddCap, (hub, underlying, spoke, oldValue));
    } else {
      data = abi.encodeCall(
        IHubConfigurator.updateSpokeDrawCap,
        (hub, underlying, spoke, oldValue)
      );
    }
    vm.prank(HUB_CONFIGURATOR_ADMIN);
    (bool ok, ) = address(hubConfigurator).call(data);
    require(ok, 'undo reverted');
  }

  function _eventField(bytes32 signature) internal pure returns (uint256) {
    if (signature == IHubConfigurator.SpokeHaltedUpdated.selector) return HALTED;
    if (signature == IHubConfigurator.SpokeActiveUpdated.selector) return ACTIVE;
    if (signature == IHubConfigurator.SpokeAddCapUpdated.selector) return ADD_CAP;
    if (signature == IHubConfigurator.SpokeDrawCapUpdated.selector) return DRAW_CAP;
    return NOT_TRACKED;
  }

  function _eventName(uint256 field) internal pure returns (string memory) {
    return
      [
        string('SpokeHaltedUpdated'),
        'SpokeActiveUpdated',
        'SpokeAddCapUpdated',
        'SpokeDrawCapUpdated'
      ][field];
  }

  function _fieldName(uint256 field) internal pure returns (string memory) {
    return [string('halted'), 'active', 'the add cap', 'the draw cap'][field];
  }

  function _fieldValue(IHub.SpokeConfig memory c, uint256 field) internal pure returns (uint256) {
    if (field == HALTED) return c.halted ? 1 : 0;
    if (field == ACTIVE) return c.active ? 1 : 0;
    if (field == ADD_CAP) return c.addCap;
    return c.drawCap;
  }

  function _calldata(Action action) internal view returns (bytes memory) {
    address hub = address(hub1);
    if (action == Action.HaltAsset) {
      return abi.encodeCall(IHubConfigurator.haltAsset, (hub, targetAsset));
    }
    if (action == Action.HaltSpoke) {
      return abi.encodeCall(IHubConfigurator.haltSpoke, (hub, targetSpoke));
    }
    if (action == Action.HaltHub) return abi.encodeCall(IHubConfigurator.haltHub, (hub));
    if (action == Action.ZeroAssetCaps) {
      return abi.encodeCall(IHubConfigurator.zeroAssetCaps, (hub, targetAsset));
    }
    if (action == Action.ZeroSpokeCaps) {
      return abi.encodeCall(IHubConfigurator.zeroSpokeCaps, (hub, targetSpoke));
    }
    if (action == Action.DeactivateAsset) {
      return abi.encodeCall(IHubConfigurator.deactivateAsset, (hub, targetAsset));
    }
    if (action == Action.DeactivateSpoke) {
      return abi.encodeCall(IHubConfigurator.deactivateSpoke, (hub, targetSpoke));
    }
    if (action == Action.DaoHalt || action == Action.DaoUnhalt) {
      return
        abi.encodeCall(
          IHubConfigurator.updateSpokeHalted,
          (hub, targetAsset, targetSpoke, action == Action.DaoHalt)
        );
    }
    if (action == Action.DaoActivate || action == Action.DaoDeactivate) {
      return
        abi.encodeCall(
          IHubConfigurator.updateSpokeActive,
          (hub, targetAsset, targetSpoke, action == Action.DaoActivate)
        );
    }
    if (action == Action.DaoSetCaps) {
      return
        abi.encodeCall(
          IHubConfigurator.updateSpokeCaps,
          (hub, targetAsset, targetSpoke, _originalTarget.addCap, _originalTarget.drawCap)
        );
    }
    if (action == Action.DaoZeroAddCap) {
      return abi.encodeCall(IHubConfigurator.updateSpokeAddCap, (hub, targetAsset, targetSpoke, 0));
    }
    if (action == Action.DaoZeroDrawCap) {
      return
        abi.encodeCall(IHubConfigurator.updateSpokeDrawCap, (hub, targetAsset, targetSpoke, 0));
    }
    if (action == Action.DaoResetAssetCaps) {
      return abi.encodeCall(IHubConfigurator.resetAssetCaps, (hub, targetAsset));
    }
    return abi.encodeCall(IHubConfigurator.resetSpokeCaps, (hub, targetSpoke));
  }

  function _pull(Action action) internal returns (bool ok) {
    vm.prank(HUB_CONFIGURATOR_ADMIN);
    (ok, ) = address(hubConfigurator).call(_calldata(action));
  }

  function _isLever(Action action) internal pure returns (bool) {
    return action <= Action.DeactivateSpoke;
  }

  function _inScope(Action action, uint256 i) internal view returns (bool) {
    if (
      action == Action.HaltAsset ||
      action == Action.ZeroAssetCaps ||
      action == Action.DeactivateAsset ||
      action == Action.DaoResetAssetCaps
    ) return _pairs[i].underlying == targetAsset;
    if (
      action == Action.HaltSpoke ||
      action == Action.ZeroSpokeCaps ||
      action == Action.DeactivateSpoke ||
      action == Action.DaoResetSpokeCaps
    ) return _pairs[i].spoke == targetSpoke;
    if (action == Action.HaltHub) return true;
    return i == 0;
  }

  function _track(uint256 assetId, address spoke) internal {
    (address underlying, ) = hub1.getAssetUnderlyingAndDecimals(assetId);
    _pairs.push(
      Pair({
        assetId: assetId,
        underlying: underlying,
        spoke: spoke,
        label: string.concat(_spokeName(spoke), ' ', IERC20Metadata(underlying).symbol())
      })
    );
  }

  function _observeAll() internal view returns (IHub.SpokeConfig[] memory all) {
    all = new IHub.SpokeConfig[](_pairs.length);
    for (uint256 i; i < all.length; ++i) {
      all[i] = hub1.getSpokeConfig(_pairs[i].assetId, _pairs[i].spoke);
    }
  }

  function _indexOf(address underlying, address spoke) internal view returns (uint256) {
    for (uint256 i; i < _pairs.length; ++i) {
      if (_pairs[i].underlying == underlying && _pairs[i].spoke == spoke) return i;
    }
    return NOT_TRACKED;
  }

  /// @dev The order and Risk Steward checks depend only on the target pair, the others on every pair.
  function _stateHash(Walk walk, IHub.SpokeConfig[] memory all) internal pure returns (bytes32) {
    uint256 count = walk == Walk.Order || walk == Walk.RiskSteward ? 1 : all.length;
    bytes memory key;
    for (uint256 i; i < count; ++i) {
      key = bytes.concat(
        key,
        abi.encodePacked(all[i].halted, all[i].active, all[i].addCap == 0, all[i].drawCap == 0)
      );
    }
    return keccak256(key);
  }

  function _sameConfig(
    IHub.SpokeConfig memory x,
    IHub.SpokeConfig memory y
  ) internal pure returns (bool) {
    return
      x.addCap == y.addCap &&
      x.drawCap == y.drawCap &&
      x.riskPremiumThreshold == y.riskPremiumThreshold &&
      x.active == y.active &&
      x.halted == y.halted;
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

  function _addEvent(
    Found memory found,
    Action action,
    string memory what,
    string memory where
  ) internal pure {
    _add(found, 11, _ruleKey(11, string.concat(_name(action), ' ', what)), where);
  }

  function _addRevert(Found memory found, Action action, bytes memory reason) internal pure {
    uint256 rule = _isLever(action) ? 9 : 1;
    _add(
      found,
      rule,
      _ruleKey(rule, string.concat(_name(action), ' reverted with ', _errorName(reason))),
      ''
    );
  }

  function _encode(Found memory found) internal pure returns (bytes memory) {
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
    return abi.encode(rules, keys, details);
  }

  function _newReport() internal pure returns (Report memory report) {
    report.items = new Finding[](MAX_FINDINGS);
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
    for (uint256 j; j < report.count; ++j) {
      if (keccak256(bytes(report.items[j].key)) == hash) {
        ++report.items[j].count;
        return;
      }
    }
    if (report.count == report.items.length) return;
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
      string memory action = _name(Action(uint8(path[j])));
      name = j == 0 ? action : string.concat(name, ' > ', action);
    }
  }

  function _name(Action action) internal pure returns (string memory) {
    return
      [
        string('haltAsset'),
        'haltSpoke',
        'haltHub',
        'zeroAssetCaps',
        'zeroSpokeCaps',
        'deactivateAsset',
        'deactivateSpoke',
        'updateSpokeHalted(true)',
        'updateSpokeHalted(false)',
        'updateSpokeActive(true)',
        'updateSpokeActive(false)',
        'updateSpokeCaps',
        'updateSpokeAddCap(0)',
        'updateSpokeDrawCap(0)',
        'resetAssetCaps',
        'resetSpokeCaps'
      ][uint8(action)];
  }

  function _role(uint256 i) internal view returns (string memory) {
    if (i == 0) return 'target pair';
    if (_pairs[i].spoke == targetSpoke) return 'same Spoke';
    if (_pairs[i].underlying == targetAsset) return 'same asset';
    return 'unrelated pair';
  }

  function _spokeName(address spoke) internal view returns (string memory) {
    if (spoke == address(spoke1)) return 'spoke1';
    if (spoke == address(spoke2)) return 'spoke2';
    if (spoke == address(spoke3)) return 'spoke3';
    if (spoke == address(treasurySpoke)) return 'treasurySpoke';
    return vm.toString(spoke);
  }

  function _configName(IHub.SpokeConfig memory c) internal pure returns (string memory) {
    return
      string.concat(
        c.halted ? 'halted, ' : 'not halted, ',
        c.active ? 'active, ' : 'inactive, ',
        'add cap ',
        vm.toString(c.addCap),
        ', draw cap ',
        vm.toString(c.drawCap),
        ', RP threshold ',
        vm.toString(c.riskPremiumThreshold)
      );
  }

  function _errorName(bytes memory reason) internal pure returns (string memory) {
    if (reason.length < 4) return 'no reason';
    return vm.toString(abi.encodePacked(bytes4(reason)));
  }

  function _topicAddress(bytes32 topic) internal pure returns (address) {
    return address(uint160(uint256(topic)));
  }
}
