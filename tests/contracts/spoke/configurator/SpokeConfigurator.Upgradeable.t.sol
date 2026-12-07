// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import 'tests/contracts/spoke/configurator/SpokeConfigurator.t.sol';
import {MockSpokeConfiguratorInstance} from 'tests/helpers/mocks/MockSpokeConfiguratorInstance.sol';

contract SpokeConfiguratorUpgradeableTest is SpokeConfiguratorBaseTest {
  ITransparentUpgradeableProxy internal proxy;
  address internal authority;

  function setUp() public override {
    super.setUp();
    proxy = ITransparentUpgradeableProxy(address(spokeConfigurator));
    authority = IAccessManaged(address(spokeConfigurator)).authority();
  }

  function test_proxy_reinitialization_fuzz(uint64 revision) public {
    revision = uint64(
      bound(revision, _getProxyInitializedVersion(address(proxy)) + 1, type(uint64).max)
    );
    uint32 savedKey = _latestKey(spoke, reserveId);
    vm.prank(SPOKE_CONFIGURATOR_ADMIN);
    spokeConfigurator.freezeReserve(spokeAddr, hubAddr, underlying);
    _assertSavedCollateralFactor(spoke, reserveId, savedKey, false, false, true);

    address impl = address(new MockSpokeConfiguratorInstance(revision));

    vm.expectEmit(address(proxy));
    emit IAccessManaged.AuthorityUpdated(authority);
    vm.prank(_getProxyAdminAddress(address(proxy)));
    proxy.upgradeToAndCall(impl, _getInitializeCalldata(authority));

    assertEq(_getProxyInitializedVersion(address(proxy)), revision);
    assertEq(_getImplementationAddress(address(proxy)), impl);
    assertEq(IAccessManaged(address(proxy)).authority(), authority);
    _assertSavedCollateralFactor(spoke, reserveId, savedKey, false, false, true);

    vm.expectRevert(Initializable.InvalidInitialization.selector);
    ISpokeConfiguratorInstance(address(proxy)).initialize(authority);
  }

  function test_proxy_reinitialization_revertsWith_InvalidInitialization() public {
    uint64 currentRevision = _getProxyInitializedVersion(address(proxy));

    for (uint64 revision; revision <= currentRevision; ++revision) {
      address impl = address(new MockSpokeConfiguratorInstance(revision));
      vm.expectRevert(Initializable.InvalidInitialization.selector);
      vm.prank(_getProxyAdminAddress(address(proxy)));
      proxy.upgradeToAndCall(impl, _getInitializeCalldata(authority));
    }
  }

  function test_proxy_reinitialization_revertsWith_InvalidAddress() public {
    address impl = address(new MockSpokeConfiguratorInstance(2));

    vm.expectRevert(ISpokeConfigurator.InvalidAddress.selector);
    vm.prank(_getProxyAdminAddress(address(proxy)));
    proxy.upgradeToAndCall(impl, _getInitializeCalldata(address(0)));
  }

  function test_proxy_reinitialization_revertsWith_CallerNotProxyAdmin() public {
    address impl = address(new MockSpokeConfiguratorInstance(2));

    vm.expectRevert();
    vm.prank(_makeUser());
    proxy.upgradeToAndCall(impl, _getInitializeCalldata(authority));
  }

  function _getInitializeCalldata(address authority_) internal pure returns (bytes memory) {
    return abi.encodeCall(ISpokeConfiguratorInstance.initialize, (authority_));
  }
}
