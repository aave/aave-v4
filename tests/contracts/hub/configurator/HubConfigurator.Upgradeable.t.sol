// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import 'tests/setup/Base.t.sol';
import {MockHubConfiguratorInstance} from 'tests/helpers/mocks/MockHubConfiguratorInstance.sol';

contract HubConfiguratorUpgradeableTest is Base {
  ITransparentUpgradeableProxy internal proxy;
  address internal authority;

  function setUp() public override {
    super.setUp();
    proxy = ITransparentUpgradeableProxy(address(hubConfigurator));
    authority = IAccessManaged(address(hubConfigurator)).authority();
  }

  function test_proxy_reinitialization_fuzz(uint64 revision) public {
    revision = uint64(
      bound(revision, _getProxyInitializedVersion(address(proxy)) + 1, type(uint64).max)
    );
    address impl = address(new MockHubConfiguratorInstance(revision));

    vm.expectEmit(address(proxy));
    emit IAccessManaged.AuthorityUpdated(authority);
    vm.prank(_getProxyAdminAddress(address(proxy)));
    proxy.upgradeToAndCall(impl, _getInitializeCalldata(authority));

    assertEq(_getProxyInitializedVersion(address(proxy)), revision);
    assertEq(_getImplementationAddress(address(proxy)), impl);
    assertEq(IAccessManaged(address(proxy)).authority(), authority);

    vm.expectRevert(Initializable.InvalidInitialization.selector);
    IHubConfiguratorInstance(address(proxy)).initialize(authority);
  }

  function test_proxy_reinitialization_revertsWith_InvalidInitialization() public {
    uint64 currentRevision = _getProxyInitializedVersion(address(proxy));

    for (uint64 revision; revision <= currentRevision; ++revision) {
      address impl = address(new MockHubConfiguratorInstance(revision));
      vm.expectRevert(Initializable.InvalidInitialization.selector);
      vm.prank(_getProxyAdminAddress(address(proxy)));
      proxy.upgradeToAndCall(impl, _getInitializeCalldata(authority));
    }
  }

  function test_proxy_reinitialization_revertsWith_InvalidAddress() public {
    address impl = address(new MockHubConfiguratorInstance(2));

    vm.expectRevert(IHubConfigurator.InvalidAddress.selector);
    vm.prank(_getProxyAdminAddress(address(proxy)));
    proxy.upgradeToAndCall(impl, _getInitializeCalldata(address(0)));
  }

  function test_proxy_reinitialization_revertsWith_CallerNotProxyAdmin() public {
    address impl = address(new MockHubConfiguratorInstance(2));

    vm.expectRevert();
    vm.prank(_makeUser());
    proxy.upgradeToAndCall(impl, _getInitializeCalldata(authority));
  }

  function _getInitializeCalldata(address authority_) internal pure returns (bytes memory) {
    return abi.encodeCall(IHubConfiguratorInstance.initialize, (authority_));
  }
}
