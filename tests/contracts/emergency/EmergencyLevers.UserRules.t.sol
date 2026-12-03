// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import 'tests/setup/Base.t.sol';

/// @dev Rule 16: every brake other than pause, halt and deactivation keeps repay, liquidation and deficit reporting
/// working for existing positions. bob has WETH collateral and DAI debt on spoke1. Every mix of the brakes below
/// is pulled, smallest mixes first, and each failure is reported with the first mix that shows it.
contract EmergencyLeversUserRulesTest is Base {
  struct Finding {
    string key;
    string brakes;
    uint256 count;
  }

  uint256 internal constant BRAKE_COUNT = 9;
  uint256 internal constant MAX_FINDINGS = 64;

  uint256 internal weth;
  uint256 internal dai;

  function setUp() public override {
    super.setUp();
    _grantSpokeConfiguratorRole(spoke1, address(spokeConfigurator));
    _grantHubConfiguratorRole(hub1, address(hubConfigurator));
    weth = _wethReserveId(spoke1);
    dai = _daiReserveId(spoke1);
    SpokeActions.supply({
      spoke: spoke1,
      reserveId: dai,
      caller: alice,
      amount: 100_000e18,
      onBehalfOf: alice
    });
    SpokeActions.supplyCollateral({
      spoke: spoke1,
      reserveId: weth,
      caller: bob,
      amount: 10e18,
      onBehalfOf: bob
    });
    SpokeActions.borrow({
      spoke: spoke1,
      reserveId: dai,
      caller: bob,
      amount: 5_000e18,
      onBehalfOf: bob
    });
    skip(30 days);
    deal(address(tokenList.dai), derl, 100_000e18);
    vm.prank(derl);
    tokenList.dai.approve(address(spoke1), type(uint256).max);
  }

  function test_rule16_brakesKeepRepayLiquidationAndDeficitReporting() public {
    Finding[] memory findings = new Finding[](MAX_FINDINGS);
    uint256 count;
    uint256 initial = vm.snapshotState();
    for (uint256 size = 1; size <= BRAKE_COUNT; ++size) {
      for (uint256 brakes = 1; brakes < 1 << BRAKE_COUNT; ++brakes) {
        if (_bitCount(brakes) != size || _redundant(brakes)) continue;
        string[3] memory failures = _tryActions(brakes);
        assertTrue(vm.revertToState(initial));
        for (uint256 k; k < failures.length; ++k) {
          if (bytes(failures[k]).length == 0) continue;
          string memory key = string.concat(
            'R16 ',
            ['repay', 'liquidation', 'deficit liquidation'][k],
            ' failed: ',
            failures[k]
          );
          count = _record(findings, count, key, _brakeNames(brakes));
        }
      }
    }
    for (uint256 j; j < count; ++j) {
      console.log(findings[j].key);
      console.log(string.concat('  brakes: ', findings[j].brakes));
      console.log(string.concat('  seen ', vm.toString(findings[j].count), ' times'));
    }
    assertEq(count, 0, 'rule violations');
  }

  function _tryActions(uint256 brakes) internal returns (string[3] memory failures) {
    _pullBrakes(brakes);
    uint256 here = vm.snapshotState();
    failures[0] = _repay();
    assertTrue(vm.revertToState(here));
    failures[1] = _liquidate(28_00, 500e18);
    assertTrue(vm.revertToState(here));
    failures[2] = _liquidate(10_00, type(uint256).max);
    if (
      bytes(failures[2]).length == 0 && hub1.getSpokeDeficitRay(daiAssetId, address(spoke1)) == 0
    ) {
      failures[2] = 'no deficit reported';
    }
    assertTrue(vm.deleteStateSnapshot(here));
  }

  function _repay() internal returns (string memory) {
    vm.prank(bob);
    try spoke1.repay(dai, 1_000e18, bob) {} catch (bytes memory reason) {
      return _errorName(reason);
    }
    return '';
  }

  function _liquidate(uint256 pricePercent, uint256 debtToCover) internal returns (string memory) {
    _mockReservePriceByPercent(spoke1, weth, pricePercent);
    vm.prank(derl);
    try spoke1.liquidationCall(weth, dai, bob, debtToCover, false) {} catch (bytes memory reason) {
      return _errorName(reason);
    }
    return '';
  }

  function _pullBrakes(uint256 brakes) internal {
    for (uint256 b; b < BRAKE_COUNT; ++b) {
      if ((brakes >> b) & 1 == 0) continue;
      (address target, bytes memory data, address caller) = _brake(b);
      vm.prank(caller);
      (bool ok, ) = target.call(data);
      require(ok, string.concat(_brakeName(b), ' reverted'));
    }
  }

  function _brake(uint256 b) internal view returns (address, bytes memory, address) {
    address spoke = address(spoke1);
    address hub = address(hub1);
    address collateral = address(tokenList.weth);
    address debt = address(tokenList.dai);
    address configurator = address(spokeConfigurator);
    if (b == 0) {
      return (
        configurator,
        abi.encodeCall(ISpokeConfigurator.freezeReserve, (spoke, hub, collateral)),
        SPOKE_CONFIGURATOR_ADMIN
      );
    }
    if (b == 1) {
      return (
        configurator,
        abi.encodeCall(ISpokeConfigurator.zeroCollateralFactor, (spoke, hub, collateral)),
        SPOKE_CONFIGURATOR_ADMIN
      );
    }
    if (b == 2) {
      return (
        configurator,
        abi.encodeCall(ISpokeConfigurator.disableBorrowing, (spoke, hub, collateral)),
        SPOKE_CONFIGURATOR_ADMIN
      );
    }
    if (b == 4) {
      return (
        configurator,
        abi.encodeCall(ISpokeConfigurator.freezeReserve, (spoke, hub, debt)),
        SPOKE_CONFIGURATOR_ADMIN
      );
    }
    if (b == 5) {
      return (
        configurator,
        abi.encodeCall(ISpokeConfigurator.disableBorrowing, (spoke, hub, debt)),
        SPOKE_CONFIGURATOR_ADMIN
      );
    }
    configurator = address(hubConfigurator);
    if (b == 3) {
      return (
        configurator,
        abi.encodeCall(IHubConfigurator.zeroAssetCaps, (hub, collateral)),
        HUB_CONFIGURATOR_ADMIN
      );
    }
    if (b == 6) {
      return (
        configurator,
        abi.encodeCall(IHubConfigurator.zeroAssetCaps, (hub, debt)),
        HUB_CONFIGURATOR_ADMIN
      );
    }
    if (b == 7) {
      return (
        configurator,
        abi.encodeCall(IHubConfigurator.zeroSpokeCaps, (hub, spoke)),
        HUB_CONFIGURATOR_ADMIN
      );
    }
    return (
      configurator,
      abi.encodeCall(IHubConfigurator.updateSpokeRiskPremiumThreshold, (hub, debt, spoke, 0)),
      HUB_CONFIGURATOR_ADMIN
    );
  }

  /// @dev Freezing the collateral already zeroes its CF, so adding `zeroCollateralFactor` is the same mix.
  function _redundant(uint256 brakes) internal pure returns (bool) {
    return brakes & 3 == 3;
  }

  function _brakeName(uint256 b) internal pure returns (string memory) {
    return
      [
        string('freezeReserve(WETH)'),
        'zeroCollateralFactor(WETH)',
        'disableBorrowing(WETH)',
        'zeroAssetCaps(WETH)',
        'freezeReserve(DAI)',
        'disableBorrowing(DAI)',
        'zeroAssetCaps(DAI)',
        'zeroSpokeCaps(spoke1)',
        'zero DAI risk premium threshold'
      ][b];
  }

  function _brakeNames(uint256 brakes) internal pure returns (string memory names) {
    for (uint256 b; b < BRAKE_COUNT; ++b) {
      if ((brakes >> b) & 1 == 0) continue;
      names = bytes(names).length == 0 ? _brakeName(b) : string.concat(names, ', ', _brakeName(b));
    }
  }

  function _record(
    Finding[] memory findings,
    uint256 count,
    string memory key,
    string memory brakes
  ) internal pure returns (uint256) {
    bytes32 hash = keccak256(bytes(key));
    for (uint256 j; j < count; ++j) {
      if (keccak256(bytes(findings[j].key)) == hash) {
        ++findings[j].count;
        return count;
      }
    }
    if (count == findings.length) return count;
    findings[count] = Finding(key, brakes, 1);
    return count + 1;
  }

  function _bitCount(uint256 x) internal pure returns (uint256 bits) {
    for (; x != 0; x >>= 1) bits += x & 1;
  }

  function _errorName(bytes memory reason) internal pure returns (string memory) {
    if (reason.length < 4) return 'no reason';
    bytes4 selector = bytes4(reason);
    if (selector == IHub.InvalidPremiumChange.selector) return 'InvalidPremiumChange';
    if (selector == IHub.AddCapExceeded.selector) return 'AddCapExceeded';
    if (selector == IHub.DrawCapExceeded.selector) return 'DrawCapExceeded';
    if (selector == IHub.SpokeHalted.selector) return 'SpokeHalted';
    if (selector == IHub.SpokeNotActive.selector) return 'SpokeNotActive';
    if (selector == ISpoke.ReserveFrozen.selector) return 'ReserveFrozen';
    if (selector == ISpoke.ReservePaused.selector) return 'ReservePaused';
    if (selector == ISpoke.ReserveNotBorrowable.selector) return 'ReserveNotBorrowable';
    if (selector == ISpoke.HealthFactorNotBelowThreshold.selector) {
      return 'HealthFactorNotBelowThreshold';
    }
    if (selector == ISpoke.InvalidDebtToCover.selector) return 'InvalidDebtToCover';
    if (selector == ISpoke.MustNotLeaveDust.selector) return 'MustNotLeaveDust';
    return vm.toString(abi.encodePacked(selector));
  }
}
