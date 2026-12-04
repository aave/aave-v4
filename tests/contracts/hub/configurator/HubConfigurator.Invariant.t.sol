// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import 'tests/setup/Base.t.sol';
import {ActionSequences} from 'tests/helpers/commons/ActionSequences.sol';

/// @dev Checks the Hub levers, which are all one-way, in every reachable state of hub1's (asset, Spoke) pairs.
/// The levers and cap resets target USDY and spoke1, and the other decisions the USDY pair of spoke1.
contract HubConfiguratorInvariantTest is Base, ActionSequences {
  enum Action {
    HaltAsset,
    HaltSpoke,
    HaltHub,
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

  struct Pair {
    uint256 assetId;
    address underlying;
    address spoke;
  }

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

  function test_hubLevers_matchModel() public {
    _checkPairSequences(this.checkSpokeConfigs);
  }

  function checkSpokeConfigs(bytes calldata path) external returns (bytes32) {
    Action action = Action(uint8(path[path.length - 1]));
    IHub.SpokeConfig[] memory before = _observeAll();
    if (!_pull(action)) {
      assertTrue(_isLever(action), 'DAO action reverted');
      return bytes32(0);
    }
    IHub.SpokeConfig[] memory afterConfigs = _observeAll();
    for (uint256 i; i < _pairs.length; ++i) {
      assertEq(afterConfigs[i], _expected(action, i, before[i]));
    }
    return _stateHash(afterConfigs, false);
  }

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

  function test_hubLevers_orderDoesNotMatter() public {
    // Every mix of the target pair's four flags: halted, active, zero add cap and zero draw cap.
    _checkActionSequences(
      _stateHash(_observeAll(), true),
      uint8(type(Action).max),
      2 ** 4,
      this.replay,
      this.checkLeverOrder
    );
  }

  function checkLeverOrder(bytes calldata path) external returns (bytes32) {
    uint8 first = uint8(path[path.length - 1]);
    for (uint8 second = first + 1; second <= uint8(Action.DeactivateSpoke); ++second) {
      uint256 initial = vm.snapshotState();
      _pull(Action(first));
      _pull(Action(second));
      bytes memory firstOrder = abi.encode(_observeAll());
      assertTrue(vm.revertToState(initial));
      _pull(Action(second));
      _pull(Action(first));
      assertEq(
        abi.encode(_observeAll()),
        firstOrder,
        string.concat('lever order with action ', vm.toString(second))
      );
      assertTrue(vm.revertToStateAndDelete(initial));
    }
    return _pull(Action(first)) ? _stateHash(_observeAll(), true) : bytes32(0);
  }

  function test_hubLevers_neverRevert() public {
    address[3] memory oracles = [address(oracle1), address(oracle2), address(oracle3)];
    for (uint256 i; i < oracles.length; ++i) {
      vm.mockCallRevert(oracles[i], bytes(''), bytes('oracle down'));
    }
    for (uint256 i; i < _pairs.length; ++i) {
      vm.mockCallRevert(_pairs[i].underlying, bytes(''), bytes('token down'));
    }
    _checkPairSequences(this.checkLeverSucceeds);
  }

  function checkLeverSucceeds(bytes calldata path) external returns (bytes32) {
    Action action = Action(uint8(path[path.length - 1]));
    assertTrue(_pull(action), _isLever(action) ? 'lever reverted' : 'DAO action reverted');
    return _stateHash(_observeAll(), false);
  }

  function _checkPairSequences(function(bytes memory) external returns (bytes32) check) internal {
    // 16 target pair states times 80 for the other pairs: five halt combinations (none, asset, Spoke, both
    // or Hub) times whether the other USDY pairs and the other spoke1 pairs are deactivated or have reset caps.
    _checkActionSequences(
      _stateHash(_observeAll(), false),
      uint8(type(Action).max),
      16 * 5 * 2 ** 4,
      this.replay,
      check
    );
  }

  function replay(bytes calldata path) external {
    for (uint256 i; i < path.length; ++i) {
      assertTrue(_pull(Action(uint8(path[i]))), 'replayed action reverted');
    }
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
      action == Action.DeactivateAsset ||
      action == Action.DaoResetAssetCaps
    ) return _pairs[i].underlying == targetAsset;
    if (
      action == Action.HaltSpoke ||
      action == Action.DeactivateSpoke ||
      action == Action.DaoResetSpokeCaps
    ) return _pairs[i].spoke == targetSpoke;
    if (action == Action.HaltHub) return true;
    return i == 0;
  }

  function _track(uint256 assetId, address spoke) internal {
    (address underlying, ) = hub1.getAssetUnderlyingAndDecimals(assetId);
    _pairs.push(Pair(assetId, underlying, spoke));
  }

  function _observeAll() internal view returns (IHub.SpokeConfig[] memory all) {
    all = new IHub.SpokeConfig[](_pairs.length);
    for (uint256 i; i < all.length; ++i) {
      all[i] = hub1.getSpokeConfig(_pairs[i].assetId, _pairs[i].spoke);
    }
  }

  function _stateHash(
    IHub.SpokeConfig[] memory all,
    bool targetOnly
  ) internal pure returns (bytes32) {
    uint256 count = targetOnly ? 1 : all.length;
    bytes memory key;
    for (uint256 i; i < count; ++i) {
      key = bytes.concat(
        key,
        abi.encodePacked(all[i].halted, all[i].active, all[i].addCap == 0, all[i].drawCap == 0)
      );
    }
    return keccak256(key);
  }
}
