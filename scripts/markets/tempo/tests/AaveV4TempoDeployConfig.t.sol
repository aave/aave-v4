// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {Test} from 'forge-std/Test.sol';
import {AaveV4DeployTempoMarket} from 'scripts/markets/tempo/AaveV4DeployTempoMarket.s.sol';
import {AaveV4TempoAddresses} from 'scripts/markets/tempo/libraries/AaveV4TempoAddresses.sol';
import {AaveV4TempoLiquidationLogic} from 'scripts/markets/tempo/libraries/AaveV4TempoLiquidationLogic.sol';
import {BytecodeHelper} from 'src/deployments/utils/libraries/BytecodeHelper.sol';
import {InputUtils} from 'src/deployments/utils/libraries/InputUtils.sol';

/// @title AaveV4TempoDeployConfigTest
/// @author Aave Labs
/// @notice Pins scripts/markets/tempo/config/deploy.json, the build it is deployed from and the addresses
///         that follow from both. Needs `FOUNDRY_LIBRARIES` set as `make tempo-test` sets it.
contract AaveV4TempoDeployConfigTest is Test, AaveV4DeployTempoMarket {
  address internal constant DEPLOYER = 0x26D595DdDbAd81Bf976eF6f24686a12A800b141F;
  address internal constant LIQUIDATION_LOGIC = 0x818E84198224535FAeaEc1b583d3Ff6b812A5AF3;
  bytes32 internal constant LIQUIDATION_LOGIC_CODE_HASH =
    0x48b67534611a119431dd2cd2060671a571cd7e466645d506aef33bb90c9dd75b;

  function test_expectedChainId() public pure {
    assertEq(_expectedChainId(), 4217);
  }

  function test_deployInputs() public view {
    string memory json = vm.readFile(DEPLOY_CONFIG_PATH);
    InputUtils.FullDeployInputs memory inputs = _getDeployInputs();

    assertEq(vm.parseJsonAddress(json, '.deployer'), DEPLOYER, 'deployer');
    assertEq(inputs.salt, keccak256('tempo 4217_version 1'), 'salt');

    assertEq(inputs.hubLabels.length, 1, 'hub count');
    assertEq(inputs.hubLabels[0], 'core', 'hub label');
    assertEq(inputs.spokeLabels.length, 1, 'spoke count');
    assertEq(inputs.spokeLabels[0], 'main', 'spoke label');
    assertEq(inputs.spokeMaxReservesLimits.length, 0, 'spoke max reserves limits');
    assertEq(AaveV4TempoAddresses.maxUserReservesLimit(inputs), type(uint16).max, 'limit');

    assertEq(inputs.nativeWrapper, address(0), 'nativeWrapper');
    assertFalse(inputs.deployNativeTokenGateway, 'deployNativeTokenGateway');
    assertTrue(inputs.deploySignatureGateway, 'deploySignatureGateway');
    assertTrue(inputs.deployPositionManagers, 'deployPositionManagers');
    assertFalse(inputs.grantRoles, 'grantRoles');

    // the deployer owns everything until the relinquish step
    assertEq(inputs.proxyAdminOwner, DEPLOYER, 'proxyAdminOwner');
    assertEq(inputs.treasurySpokeOwner, DEPLOYER, 'treasurySpokeOwner');
    assertEq(inputs.gatewayOwner, DEPLOYER, 'gatewayOwner');
    assertEq(inputs.positionManagerOwner, DEPLOYER, 'positionManagerOwner');

    assertEq(inputs.accessManagerAdmin, address(0), 'accessManagerAdmin');
    assertEq(inputs.hubAdmin, address(0), 'hubAdmin');
    assertEq(inputs.hubConfiguratorAdmin, address(0), 'hubConfiguratorAdmin');
    assertEq(inputs.spokeAdmin, address(0), 'spokeAdmin');
    assertEq(inputs.spokeConfiguratorAdmin, address(0), 'spokeConfiguratorAdmin');

    assertEq(vm.parseJsonAddress(json, '.liquidationLogic'), LIQUIDATION_LOGIC, 'liquidationLogic');
    assertEq(
      vm.parseJsonBytes32(json, '.liquidationLogicCodeHash'),
      LIQUIDATION_LOGIC_CODE_HASH,
      'liquidationLogicCodeHash'
    );

    _requireSupportedInputs(inputs, DEPLOYER);
  }

  function test_requireSupportedInputs_revertsOnAnythingTheRunsDoNotImplement() public {
    InputUtils.FullDeployInputs memory inputs = _getDeployInputs();
    inputs.grantRoles = true;
    _expectUnsupported(inputs, 'grantRoles');

    inputs = _getDeployInputs();
    inputs.deployNativeTokenGateway = true;
    _expectUnsupported(inputs, 'deployNativeTokenGateway');

    inputs = _getDeployInputs();
    inputs.deploySignatureGateway = false;
    _expectUnsupported(inputs, 'deploySignatureGateway');

    inputs = _getDeployInputs();
    inputs.deployPositionManagers = false;
    _expectUnsupported(inputs, 'deployPositionManagers');

    inputs = _getDeployInputs();
    inputs.hubLabels = new string[](2);
    _expectUnsupported(inputs, 'hubLabels');

    inputs = _getDeployInputs();
    inputs.spokeLabels = new string[](0);
    _expectUnsupported(inputs, 'spokeLabels');

    inputs = _getDeployInputs();
    inputs.spokeMaxReservesLimits = new uint16[](2);
    _expectUnsupported(inputs, 'spokeMaxReservesLimits');
  }

  function test_requireSupportedInputs_revertsUnlessTheDeployerOwnsEverything() public {
    address other = makeAddr('other');

    InputUtils.FullDeployInputs memory inputs = _getDeployInputs();
    inputs.proxyAdminOwner = address(0);
    _expectOwnerMustBeDeployer(inputs, 'proxyAdminOwner');

    inputs = _getDeployInputs();
    inputs.treasurySpokeOwner = other;
    _expectOwnerMustBeDeployer(inputs, 'treasurySpokeOwner');

    inputs = _getDeployInputs();
    inputs.gatewayOwner = other;
    _expectOwnerMustBeDeployer(inputs, 'gatewayOwner');

    inputs = _getDeployInputs();
    inputs.positionManagerOwner = other;
    _expectOwnerMustBeDeployer(inputs, 'positionManagerOwner');
  }

  function test_run_revertsSoTheSingleRunDeploymentCannotBeUsed() public {
    vm.expectRevert(SingleRunUnsupported.selector);
    this.run();
  }

  /// @dev The library is built under the default profile, so a change to its compiler settings shows up here.
  function test_liquidationLogicBuildMatchesTheDeployedCode() public view {
    assertEq(
      AaveV4TempoLiquidationLogic.maskedCodeHash(
        vm.getDeployedCode('src/spoke/libraries/LiquidationLogic.sol:LiquidationLogic')
      ),
      LIQUIDATION_LOGIC_CODE_HASH
    );
  }

  function test_spokeIsLinkedToTheDeployedLiquidationLogic() public {
    bytes memory spokeBytecode = BytecodeHelper.getSpokeBytecode();
    AaveV4TempoLiquidationLogic.requireLinked(spokeBytecode, LIQUIDATION_LOGIC);

    address other = makeAddr('other');
    vm.expectRevert(
      abi.encodeWithSelector(AaveV4TempoLiquidationLogic.SpokeNotLinked.selector, other)
    );
    this.requireLinked(spokeBytecode, other);
  }

  /// @dev The addresses the address book and the later steps are prepared against. They move with the
  ///      deployer, the salt, the labels, the owners, the compiler settings and the LiquidationLogic link.
  function test_predictedAddresses() public view {
    InputUtils.FullDeployInputs memory inputs = _getDeployInputs();
    AaveV4TempoAddresses.Addresses memory a = AaveV4TempoAddresses.predict({
      deployer: DEPLOYER,
      inputs: inputs,
      hubBytecode: BytecodeHelper.getHubBytecode(),
      spokeBytecode: BytecodeHelper.getSpokeBytecode()
    });

    assertEq(a.run1.accessManager, 0x0a5E3925ba7d67013d3041297AB904A2204c011a);
    assertEq(a.run1.hubConfigurator, 0xBc4aF653F60Ca0be24AcB34A8738dFeA65c4d55E);
    assertEq(a.run1.spokeConfigurator, 0x5c3ffB984c2eea678E0457f9F1403B8052caBb69);
    assertEq(a.run1.treasurySpokeImplementation, 0xb47C6cdc55C467FA8559Bb8e33cE8183922bDAd1);
    assertEq(a.run1.treasurySpoke, 0xC80fdca153c7f09f4599a584847299BADc29859F);
    assertEq(a.run1.treasurySpokeProxyAdmin, 0x4cF54875c781eCb1A68E069C88Bc158118020b0f);
    assertEq(a.run1.hubImplementation, 0xA16af31Fc66e7Ef1E9a9FA907153793315cf766d);
    assertEq(a.run1.aaveOracleBatch, 0xA85D5D6c40D22c179C9995eA85B83dFfe0eAF80F);
    assertEq(a.run1.aaveOracle, 0x732e410699824B3BCf0101b965C8A7997CC7F1F9);
    assertEq(a.run1.signatureGateway, 0xAFF381A71495dF64bFa64E4043E2e2c9C85EC4C4);
    assertEq(a.run1.giverPositionManager, 0x8Cfa9d40A4C9CfdfF65ae3778B042594b1cbCDD0);
    assertEq(a.run1.takerPositionManager, 0x5fD307C0B29cf3AF8d5173Ab6f30E5a67aF1ffCB);
    assertEq(a.run1.configPositionManager, 0x68e27377d6C09DE95C8334Fd447357a5685A9304);
    assertEq(a.run2.hub, 0x75c61FC40bB17f74008ae035996842Fa734228bC);
    assertEq(a.run2.hubProxyAdmin, 0xb124dF8c7c10664294D453574EB890ac5A567EA9);
    assertEq(a.run2.irStrategy, 0x28c4F10c7582b57A251c386937336BF850921cc4);
    assertEq(a.run2.spokeImplementation, 0x3647E3E7d1c4FDB93a0605D19AaF2496d3445409);
    assertEq(a.run3.spoke, 0x4BD03a51f49E67eD111Fa4BE31c0a3896296ae12);
    assertEq(a.run3.spokeProxyAdmin, 0x6Fd95b697d44E31979d1fB4f9f8F4C5729556297);

    assertEq(AaveV4TempoAddresses.entries(a, inputs).length, 19);
  }

  /// @dev External so that `vm.expectRevert` sees a nested call.
  function requireSupportedInputs(InputUtils.FullDeployInputs memory inputs) external pure {
    _requireSupportedInputs(inputs, DEPLOYER);
  }

  /// @dev External so that `vm.expectRevert` sees a nested call.
  function requireLinked(bytes memory spokeBytecode, address liquidationLogic) external pure {
    AaveV4TempoLiquidationLogic.requireLinked(spokeBytecode, liquidationLogic);
  }

  function _expectUnsupported(
    InputUtils.FullDeployInputs memory inputs,
    string memory field
  ) internal {
    vm.expectRevert(abi.encodeWithSelector(UnsupportedDeployInputs.selector, field));
    this.requireSupportedInputs(inputs);
  }

  function _expectOwnerMustBeDeployer(
    InputUtils.FullDeployInputs memory inputs,
    string memory field
  ) internal {
    vm.expectRevert(abi.encodeWithSelector(OwnerMustBeDeployer.selector, field));
    this.requireSupportedInputs(inputs);
  }
}
