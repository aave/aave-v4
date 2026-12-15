// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import 'tests/deployments/procedures/ProceduresBase.t.sol';

contract AaveV4HubProxyDeployProcedureTest is ProceduresBase {
  AaveV4HubProxyDeployProcedureWrapper public wrapper;
  address public hubImplementation;

  function setUp() public override {
    super.setUp();
    wrapper = new AaveV4HubProxyDeployProcedureWrapper();
    hubImplementation = AaveV4HubImplementationDeployProcedure.deployHubImplementation({
      hubBytecode: hubBytecode,
      salt: salt
    });
  }

  function test_deployHubProxy() public {
    address hubProxy = wrapper.deployHubProxy(
      admin,
      accessManager,
      hubImplementation,
      AaveV4HubImplementationDeployProcedure.getHubInstanceInitCodeHash(hubBytecode),
      salt
    );
    assertNotEq(hubProxy, address(0));
    assertNotEq(hubProxy, hubImplementation);
    assertEq(ProxyHelper.getImplementation(hubProxy), hubImplementation);
    assertEq(Ownable(ProxyHelper.getProxyAdmin(hubProxy)).owner(), admin);
    assertEq(IHub(hubProxy).authority(), accessManager);
  }

  function test_deployHubProxy_reverts_invalidAuthority() public {
    vm.expectRevert('invalid authority');
    wrapper.deployHubProxy({
      proxyAdminOwner: admin,
      authority: address(0),
      hubImplementation: hubImplementation,
      hubInitCodeHash: AaveV4HubImplementationDeployProcedure.getHubInstanceInitCodeHash(
        hubBytecode
      ),
      salt: salt
    });
  }

  function test_deployHubProxy_reverts_invalidProxyAdminOwner() public {
    vm.expectRevert('invalid proxy admin owner');
    wrapper.deployHubProxy({
      proxyAdminOwner: address(0),
      authority: accessManager,
      hubImplementation: hubImplementation,
      hubInitCodeHash: AaveV4HubImplementationDeployProcedure.getHubInstanceInitCodeHash(
        hubBytecode
      ),
      salt: salt
    });
  }

  function test_deployHubProxy_reverts_invalidHubImplementation() public {
    vm.expectRevert('invalid hub implementation');
    wrapper.deployHubProxy({
      proxyAdminOwner: admin,
      authority: accessManager,
      hubImplementation: makeAddr('noCode'),
      hubInitCodeHash: AaveV4HubImplementationDeployProcedure.getHubInstanceInitCodeHash(
        hubBytecode
      ),
      salt: salt
    });
  }

  function test_deployHubProxy_reverts_undeployedHubImplementation() public {
    bytes32 otherSalt = keccak256('undeployedSalt');
    bytes32 initCodeHash = AaveV4HubImplementationDeployProcedure.getHubInstanceInitCodeHash(
      hubBytecode
    );
    vm.expectRevert('invalid hub implementation');
    wrapper.deployHubProxy({
      proxyAdminOwner: admin,
      authority: accessManager,
      hubImplementation: Create2Utils.computeCreate2Address(otherSalt, initCodeHash),
      hubInitCodeHash: initCodeHash,
      salt: otherSalt
    });
  }

  function test_deployHubProxy_reverts_hubImplementationCodeMismatch() public {
    vm.expectRevert('invalid hub implementation');
    wrapper.deployHubProxy({
      proxyAdminOwner: admin,
      authority: accessManager,
      hubImplementation: hubImplementation,
      hubInitCodeHash: keccak256('otherBytecode'),
      salt: salt
    });
  }
}
