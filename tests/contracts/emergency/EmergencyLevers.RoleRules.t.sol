// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import 'tests/utils/BatchTestProcedures.sol';
import {IHubConfigurator} from 'src/hub/interfaces/IHubConfigurator.sol';
import {ISpokeConfigurator} from 'src/spoke/interfaces/ISpokeConfigurator.sol';

/// @dev Rules 15 and 16 on the roles a full deployment grants.
contract EmergencyLeversRoleRulesTest is BatchTestProcedures {
  struct Lift {
    address pullTarget;
    bytes4 pull;
    string pullName;
    address liftTarget;
    bytes4 lift;
    string liftName;
  }

  IAccessManagerEnumerable internal _manager;
  address internal _hubConfigurator;
  address internal _spokeConfigurator;
  address internal _emergencySteward;
  address[] internal _spokes;

  function setUp() public override {
    super.setUp();
    _inputs = InputUtils.FullDeployInputs({
      accessManagerAdmin: makeAddr('accessManagerAdmin'),
      proxyAdminOwner: makeAddr('proxyAdminOwner'),
      hubAdmin: makeAddr('hubAdmin'),
      hubConfiguratorAdmin: makeAddr('hubConfiguratorAdmin'),
      treasurySpokeOwner: makeAddr('treasurySpokeOwner'),
      spokeAdmin: makeAddr('spokeAdmin'),
      spokeConfiguratorAdmin: makeAddr('spokeConfiguratorAdmin'),
      gatewayOwner: makeAddr('gatewayOwner'),
      positionManagerOwner: makeAddr('positionManagerOwner'),
      nativeWrapper: _weth9,
      deployNativeTokenGateway: true,
      deploySignatureGateway: true,
      deployPositionManagers: true,
      grantRoles: true,
      hubLabels: _hubLabels,
      spokeLabels: _spokeLabels,
      spokeMaxReservesLimits: _defaultSpokeMaxReservesLimits(_spokeLabels.length),
      salt: bytes32(0)
    });
    vm.startPrank(_deployer);
    OrchestrationReports.FullDeploymentReport memory report = AaveV4DeployOrchestration
      .deployAaveV4(
        _logger,
        _deployer,
        _inputs,
        BytecodeHelper.getHubBytecode(),
        BytecodeHelper.getSpokeBytecode(),
        BytecodeHelper.getHubConfiguratorBytecode(),
        BytecodeHelper.getSpokeConfiguratorBytecode()
      );
    vm.stopPrank();
    _manager = IAccessManagerEnumerable(report.authorityBatchReport.accessManager);
    _hubConfigurator = report.configuratorBatchReport.hubConfigurator;
    _spokeConfigurator = report.configuratorBatchReport.spokeConfigurator;
    _emergencySteward = report.emergencyStewardBatchReport.emergencySteward;
    for (uint256 i; i < report.spokeInstanceBatchReports.length; ++i) {
      _spokes.push(report.spokeInstanceBatchReports[i].report.spokeProxy);
    }
  }

  /// @dev The SpokeConfigurator keeps records for paused, frozen and the CF, so it must be the only holder of the
  /// Spoke setters that write them.
  function test_rule15_onlySpokeConfiguratorWritesRecordedFields() public view {
    bytes4[3] memory setters = [
      ISpoke.updateReserveConfig.selector,
      ISpoke.addDynamicReserveConfig.selector,
      ISpoke.updateDynamicReserveConfig.selector
    ];
    string[3] memory names = [
      string('updateReserveConfig'),
      'addDynamicReserveConfig',
      'updateDynamicReserveConfig'
    ];
    uint256 violations;
    for (uint256 i; i < _spokes.length; ++i) {
      for (uint256 j; j < setters.length; ++j) {
        uint64 role = _manager.getTargetFunctionRole(_spokes[i], setters[j]);
        for (uint256 m; m < _manager.getRoleMemberCount(role); ++m) {
          address member = _manager.getRoleMember(role, m);
          if (member == _spokeConfigurator) continue;
          console.log(
            string.concat(
              'R15 ',
              vm.getLabel(member),
              ' can call ',
              names[j],
              ' on ',
              _spokeLabels[i],
              ' through role ',
              vm.toString(role)
            )
          );
          ++violations;
        }
      }
    }
    assertEq(violations, 0, 'rule violations');
  }

  /// @dev Every holder of a role that can pull a pause, halt or deactivation can also lift it.
  function test_rule16_whoeverPullsAFullStopCanLiftIt() public view {
    Lift[] memory lifts = _fullStops();
    uint256 violations;
    for (uint256 k; k < lifts.length; ++k) {
      uint64 role = _manager.getTargetFunctionRole(lifts[k].pullTarget, lifts[k].pull);
      for (uint256 m; m < _manager.getRoleMemberCount(role); ++m) {
        address member = _manager.getRoleMember(role, m);
        (bool allowed, uint32 delay) = _manager.canCall(member, lifts[k].liftTarget, lifts[k].lift);
        if (allowed && delay == 0) continue;
        console.log(
          string.concat(
            'R16 ',
            vm.getLabel(member),
            ' can call ',
            lifts[k].pullName,
            ' but not ',
            lifts[k].liftName
          )
        );
        ++violations;
      }
    }
    assertEq(violations, 0, 'rule violations');
  }

  function _fullStops() internal view returns (Lift[] memory lifts) {
    lifts = new Lift[](9);
    lifts[0] = Lift(
      _emergencySteward,
      IEmergencySteward.pauseAllReserves.selector,
      'pauseAllReserves',
      _emergencySteward,
      IEmergencySteward.unpauseAllReserves.selector,
      'unpauseAllReserves'
    );
    lifts[1] = Lift(
      _emergencySteward,
      IEmergencySteward.pauseAllReservesAndZeroCF.selector,
      'pauseAllReservesAndZeroCF',
      _emergencySteward,
      IEmergencySteward.unpauseAllReserves.selector,
      'unpauseAllReserves'
    );
    lifts[2] = Lift(
      _spokeConfigurator,
      ISpokeConfigurator.pauseReserve.selector,
      'pauseReserve',
      _spokeConfigurator,
      ISpokeConfigurator.updatePaused.selector,
      'updatePaused'
    );
    lifts[3] = Lift(
      _spokeConfigurator,
      ISpokeConfigurator.pauseReserveAndZeroCF.selector,
      'pauseReserveAndZeroCF',
      _spokeConfigurator,
      ISpokeConfigurator.updatePaused.selector,
      'updatePaused'
    );
    lifts[4] = Lift(
      _hubConfigurator,
      IHubConfigurator.haltAsset.selector,
      'haltAsset',
      _hubConfigurator,
      IHubConfigurator.updateSpokeHalted.selector,
      'updateSpokeHalted'
    );
    lifts[5] = Lift(
      _hubConfigurator,
      IHubConfigurator.haltSpoke.selector,
      'haltSpoke',
      _hubConfigurator,
      IHubConfigurator.updateSpokeHalted.selector,
      'updateSpokeHalted'
    );
    lifts[6] = Lift(
      _hubConfigurator,
      IHubConfigurator.haltHub.selector,
      'haltHub',
      _hubConfigurator,
      IHubConfigurator.updateSpokeHalted.selector,
      'updateSpokeHalted'
    );
    lifts[7] = Lift(
      _hubConfigurator,
      IHubConfigurator.deactivateAsset.selector,
      'deactivateAsset',
      _hubConfigurator,
      IHubConfigurator.updateSpokeActive.selector,
      'updateSpokeActive'
    );
    lifts[8] = Lift(
      _hubConfigurator,
      IHubConfigurator.deactivateSpoke.selector,
      'deactivateSpoke',
      _hubConfigurator,
      IHubConfigurator.updateSpokeActive.selector,
      'updateSpokeActive'
    );
  }
}
