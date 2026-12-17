// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {Test} from 'forge-std/Test.sol';
import {VmSafe} from 'forge-std/Vm.sol';
import {AaveV4DeployTempoMarket} from 'scripts/markets/tempo/AaveV4DeployTempoMarket.s.sol';
import {AaveV4TempoAddresses} from 'scripts/markets/tempo/libraries/AaveV4TempoAddresses.sol';
import {AaveV4TempoDeployReport} from 'scripts/markets/tempo/libraries/AaveV4TempoDeployReport.sol';
import {AaveV4TempoLiquidationLogic} from 'scripts/markets/tempo/libraries/AaveV4TempoLiquidationLogic.sol';
import {IAccessManagerEnumerable} from 'src/access/interfaces/IAccessManagerEnumerable.sol';
import {ERC1967Utils} from 'src/dependencies/openzeppelin/ERC1967Utils.sol';
import {IAccessManaged} from 'src/dependencies/openzeppelin/IAccessManaged.sol';
import {Ownable} from 'src/dependencies/openzeppelin/Ownable.sol';
import {Ownable2Step} from 'src/dependencies/openzeppelin/Ownable2Step.sol';
import {AaveV4AaveOracleBatch} from 'src/deployments/batches/AaveV4AaveOracleBatch.sol';
import {OrchestrationReports} from 'src/deployments/libraries/OrchestrationReports.sol';
import {AaveV4DeployOrchestration} from 'src/deployments/orchestration/AaveV4DeployOrchestration.sol';
import {MetadataLogger} from 'src/deployments/utils/MetadataLogger.sol';
import {BytecodeHelper} from 'src/deployments/utils/libraries/BytecodeHelper.sol';
import {Create2Utils} from 'src/deployments/utils/libraries/Create2Utils.sol';
import {InputUtils} from 'src/deployments/utils/libraries/InputUtils.sol';
import {Roles} from 'src/deployments/utils/libraries/Roles.sol';
import {IAssetInterestRateStrategy} from 'src/hub/interfaces/IAssetInterestRateStrategy.sol';
import {IAaveOracle} from 'src/spoke/interfaces/IAaveOracle.sol';
import {ISpoke} from 'src/spoke/interfaces/ISpoke.sol';

contract AaveV4DeployTempoMarketHarness is AaveV4DeployTempoMarket {
  string internal _testReportDir;

  constructor(string memory testReportDir_) {
    _testReportDir = testReportDir_;
  }

  /// @dev The single-run deployment of the base script, which `run()` no longer reaches.
  function runSingle() external returns (OrchestrationReports.FullDeploymentReport memory report) {
    MetadataLogger logger = new MetadataLogger(_testReportDir);
    InputUtils.FullDeployInputs memory inputs = _getDeployInputs();

    vm.startBroadcast();
    (, address deployer, ) = vm.readCallers();
    inputs = _loadWarningsAndSanitizeInputs(inputs, deployer);
    report = AaveV4DeployOrchestration.deployAaveV4({
      logger: logger,
      deployer: deployer,
      deployInputs: inputs,
      hubBytecode: BytecodeHelper.getHubBytecode(),
      spokeBytecode: BytecodeHelper.getSpokeBytecode()
    });
    vm.stopBroadcast();
  }

  function deployInputs() external view returns (InputUtils.FullDeployInputs memory) {
    return _getDeployInputs();
  }

  /// @dev Tests are non-interactive.
  function _executeUserPrompt() internal override {}

  function _reportDir() internal view override returns (string memory) {
    return _testReportDir;
  }
}

abstract contract AaveV4TempoPhasedDeployBase is Test {
  address internal constant DEPLOYER = 0x26D595DdDbAd81Bf976eF6f24686a12A800b141F;
  uint256 internal constant FORK_BLOCK = 54_259_000;
  string internal constant REPORT_DIR = 'output/reports/deployments/tempo-tests/';

  struct Broadcast {
    bool isCreate;
    address target;
    bytes data;
  }

  /// @dev code Accesses to an account an earlier transaction of the same run created.
  /// @dev storageSlots Accesses to a storage slot an earlier transaction of the same run wrote.
  struct Dependencies {
    uint256 code;
    uint256 storageSlots;
  }

  /// @dev Tempo rejects a transaction with a higher gas limit, and forge sets the limit to 105% of the estimate.
  uint256 internal constant TEMPO_TX_GAS_CAP = 30_000_000;
  uint256 internal constant GAS_ESTIMATE_MULTIPLIER = 105;
  uint256 internal constant MAX_TX_GAS = (TEMPO_TX_GAS_CAP * 100) / GAS_ESTIMATE_MULTIPLIER;

  /// @dev Depth of the calls the script makes, the test being at depth 1.
  uint64 internal constant SCRIPT_DEPTH = 2;

  mapping(uint256 runId => mapping(address => uint256)) internal _createdInTransaction;
  mapping(uint256 runId => mapping(address => mapping(bytes32 => uint256)))
    internal _writtenInTransaction;

  function setUp() public virtual {
    vm.createSelectFork('tempo', FORK_BLOCK);
  }

  /// @dev Tests run in parallel, so each keeps its run reports in a directory of its own.
  function _newHarness(string memory name) internal returns (AaveV4DeployTempoMarketHarness) {
    string memory reportDir = string.concat(REPORT_DIR, name, '/');
    if (vm.isDir(reportDir)) {
      vm.removeDir(reportDir, true);
    }
    return new AaveV4DeployTempoMarketHarness(reportDir);
  }

  function _run(AaveV4DeployTempoMarketHarness harness, uint8 runId) internal {
    if (runId == 1) {
      harness.run1();
    } else if (runId == 2) {
      harness.run2();
    } else if (runId == 3) {
      harness.run3();
    } else {
      harness.run4();
    }
  }

  function _runThrough(AaveV4DeployTempoMarketHarness harness, uint8 lastRunId) internal {
    for (uint8 runId = 1; runId <= lastRunId; ++runId) {
      _run(harness, runId);
    }
  }

  function _predict(
    InputUtils.FullDeployInputs memory inputs
  ) internal view returns (AaveV4TempoAddresses.Addresses memory) {
    return
      AaveV4TempoAddresses.predict({
        deployer: DEPLOYER,
        inputs: inputs,
        hubBytecode: BytecodeHelper.getHubBytecode(),
        spokeBytecode: BytecodeHelper.getSpokeBytecode()
      });
  }

  function _reportPath(string memory name, uint8 runId) internal pure returns (string memory) {
    return string.concat(REPORT_DIR, name, '/4217-tempo-run', vm.toString(uint256(runId)), '.json');
  }

  /// @dev Lists the transactions of a run and counts what each takes from an earlier transaction of the same
  ///      run: forge estimates the gas of every transaction against the chain as it is before the run, where
  ///      that code and those storage values are missing.
  function _broadcasts(
    VmSafe.AccountAccess[] memory accesses,
    uint256 runId
  ) internal returns (Broadcast[] memory broadcasts, Dependencies memory dependencies) {
    broadcasts = new Broadcast[](accesses.length);
    uint256 count;
    bool inTransaction;
    for (uint256 i; i < accesses.length; ++i) {
      VmSafe.AccountAccess memory access = accesses[i];
      if (access.depth < SCRIPT_DEPTH) {
        continue;
      }
      if (access.kind != VmSafe.AccountAccessKind.Resume && access.depth == SCRIPT_DEPTH) {
        // a call the script makes is broadcast when the deployer makes it and it is not a static call
        inTransaction =
          access.accessor == DEPLOYER &&
          (access.kind == VmSafe.AccountAccessKind.Call ||
            access.kind == VmSafe.AccountAccessKind.Create);
        if (inTransaction) {
          broadcasts[count++] = Broadcast({
            isCreate: access.kind == VmSafe.AccountAccessKind.Create,
            target: access.account,
            data: access.data
          });
        }
      }
      if (!inTransaction) {
        continue;
      }
      // a frame resumed after a nested call carries the storage accesses that follow that call
      for (uint256 j; j < access.storageAccesses.length; ++j) {
        VmSafe.StorageAccess memory slot = access.storageAccesses[j];
        uint256 writtenIn = _writtenInTransaction[runId][slot.account][slot.slot];
        if (writtenIn != 0 && writtenIn != count) {
          ++dependencies.storageSlots;
        }
        if (slot.isWrite && !slot.reverted) {
          _writtenInTransaction[runId][slot.account][slot.slot] = count;
        }
      }
      if (access.kind == VmSafe.AccountAccessKind.Resume) {
        continue;
      }
      uint256 createdIn = _createdInTransaction[runId][access.account];
      if (createdIn != 0 && createdIn != count) {
        ++dependencies.code;
      }
      if (access.kind == VmSafe.AccountAccessKind.Create) {
        _createdInTransaction[runId][access.account] = count;
      }
    }
    assembly ('memory-safe') {
      mstore(broadcasts, count)
    }
  }

  /// @dev Sends `broadcast` as a transaction of its own, so that its gas includes the intrinsic cost.
  /// @return gasUsed The gas the transaction used.
  /// @return created The contract a creation created, zero otherwise.
  function _replay(Broadcast memory broadcast) internal returns (uint256 gasUsed, address created) {
    address target = broadcast.target;
    bytes memory data = broadcast.data;
    bool success;

    vm.prank(DEPLOYER, DEPLOYER);
    if (broadcast.isCreate) {
      uint256 gasBefore = gasleft();
      assembly ('memory-safe') {
        created := create(0, add(data, 0x20), mload(data))
      }
      gasUsed = gasBefore - gasleft();
      success = created != address(0);
    } else {
      // in assembly so that the calldata is not copied: the copy would be charged to the measurement
      uint256 gasBefore = gasleft();
      assembly ('memory-safe') {
        success := call(gas(), target, 0, add(data, 0x20), mload(data), 0, 0)
      }
      gasUsed = gasBefore - gasleft();
    }
    assertTrue(success, 'replay failed');
  }
}

/// @title AaveV4TempoPhasedDeployTest
/// @author Aave Labs
/// @notice Runs the four Tempo deploy runs on a Tempo fork, as the deployer and under Tempo gas rules.
///         Needs `FOUNDRY_LIBRARIES` and `RPC_TEMPO` set as `make tempo-test` sets them.
/// forge-config: default.networks.network = "tempo"
/// forge-config: default.sender = "0x26D595DdDbAd81Bf976eF6f24686a12A800b141F"
contract AaveV4TempoPhasedDeployTest is AaveV4TempoPhasedDeployBase {
  struct Slot {
    address account;
    bytes32 slot;
  }

  uint256 internal constant PHASED = 1;
  uint256 internal constant SINGLE = 2;

  mapping(address => bool) internal _isMarketContract;
  mapping(uint256 flow => Slot[]) internal _writtenSlots;
  mapping(uint256 flow => mapping(address => mapping(bytes32 => bool))) internal _isWritten;
  mapping(uint256 flow => mapping(address => mapping(bytes32 => bytes32))) internal _slotValue;
  mapping(uint256 flow => mapping(address => bytes32)) internal _codeHash;

  function test_runsYieldThePredictedAddresses() public {
    AaveV4DeployTempoMarketHarness harness = _newHarness('predicted');
    InputUtils.FullDeployInputs memory inputs = harness.deployInputs();
    AaveV4TempoAddresses.Addresses memory a = _predict(inputs);
    AaveV4TempoAddresses.Entry[] memory entries = AaveV4TempoAddresses.entries(a, inputs);

    for (uint8 runId = 1; runId <= 4; ++runId) {
      for (uint256 i; i < entries.length; ++i) {
        assertEq(entries[i].addr.code.length > 0, entries[i].run < runId, entries[i].name);
      }
      _run(harness, runId);

      string memory report = vm.readFile(_reportPath('predicted', runId));
      AaveV4TempoDeployReport.requireMatches({json: report, entries: entries, run: runId});
      assertEq(vm.parseJsonUint(report, '$.run'), runId, 'report run');
      assertEq(vm.parseJsonAddress(report, '$.deployer'), DEPLOYER, 'report deployer');
      assertEq(vm.parseJsonBytes32(report, '$.salt'), inputs.salt, 'report salt');
    }

    for (uint256 i; i < entries.length; ++i) {
      assertGt(entries[i].addr.code.length, 0, entries[i].name);
    }
    _assertWiring(a);
    _assertDeployerHoldsEverything(a);
  }

  function test_equivalentToTheSingleRunDeployment() public {
    AaveV4DeployTempoMarketHarness harness = _newHarness('equivalence-phased');
    InputUtils.FullDeployInputs memory inputs = harness.deployInputs();
    AaveV4TempoAddresses.Addresses memory a = _predict(inputs);
    AaveV4TempoAddresses.Entry[] memory entries = AaveV4TempoAddresses.entries(a, inputs);
    for (uint256 i; i < entries.length; ++i) {
      _isMarketContract[entries[i].addr] = true;
    }

    vm.startStateDiffRecording();
    _runThrough(harness, 4);
    _recordState(PHASED, vm.stopAndReturnStateDiff(), entries);

    vm.createSelectFork('tempo', FORK_BLOCK);
    harness = _newHarness('equivalence-single');
    vm.startStateDiffRecording();
    OrchestrationReports.FullDeploymentReport memory report = harness.runSingle();
    _recordState(SINGLE, vm.stopAndReturnStateDiff(), entries);

    assertEq(
      abi.encode(report),
      abi.encode(AaveV4TempoDeployReport.fullReport(a, inputs)),
      'report'
    );
    _assertWiring(a);
    _assertDeployerHoldsEverything(a);

    for (uint256 i; i < entries.length; ++i) {
      assertEq(
        _codeHash[SINGLE][entries[i].addr],
        _codeHash[PHASED][entries[i].addr],
        entries[i].name
      );
    }
    // every storage slot either flow writes on a market contract ends up with the same value in both
    assertGt(_writtenSlots[PHASED].length, 0, 'no written slots');
    assertEq(_writtenSlots[SINGLE].length, _writtenSlots[PHASED].length, 'written slots');
    for (uint256 i; i < _writtenSlots[PHASED].length; ++i) {
      Slot memory slot = _writtenSlots[PHASED][i];
      assertTrue(_isWritten[SINGLE][slot.account][slot.slot], 'slot only written by the runs');
      assertEq(
        _slotValue[SINGLE][slot.account][slot.slot],
        _slotValue[PHASED][slot.account][slot.slot],
        'slot value'
      );
    }
  }

  function test_deployerHoldsEverythingAfterRun4() public {
    AaveV4DeployTempoMarketHarness harness = _newHarness('ownership');
    _runThrough(harness, 4);
    _assertDeployerHoldsEverything(_predict(harness.deployInputs()));
  }

  function test_run2_revertsBeforeRun1() public {
    AaveV4DeployTempoMarketHarness harness = _newHarness('run2-before-run1');
    address accessManager = _predict(harness.deployInputs()).run1.accessManager;

    vm.expectRevert(
      abi.encodeWithSelector(
        AaveV4DeployTempoMarket.MissingContract.selector,
        'AccessManager',
        accessManager
      )
    );
    harness.run2();
  }

  function test_run3_revertsBeforeRun2() public {
    AaveV4DeployTempoMarketHarness harness = _newHarness('run3-before-run2');
    address hub = _predict(harness.deployInputs()).run2.hub;
    _runThrough(harness, 1);

    vm.expectRevert(
      abi.encodeWithSelector(AaveV4DeployTempoMarket.MissingContract.selector, 'Hub', hub)
    );
    harness.run3();
  }

  function test_run4_revertsBeforeRun3() public {
    AaveV4DeployTempoMarketHarness harness = _newHarness('run4-before-run3');
    address spoke = _predict(harness.deployInputs()).run3.spoke;
    _runThrough(harness, 2);

    vm.expectRevert(
      abi.encodeWithSelector(AaveV4DeployTempoMarket.MissingContract.selector, 'Spoke', spoke)
    );
    harness.run4();
  }

  function test_run1_revertsWhenRunTwice() public {
    AaveV4DeployTempoMarketHarness harness = _newHarness('run1-twice');
    address accessManager = _predict(harness.deployInputs()).run1.accessManager;
    _runThrough(harness, 1);

    vm.expectRevert(
      abi.encodeWithSelector(
        AaveV4DeployTempoMarket.AlreadyDeployed.selector,
        'AccessManager',
        accessManager
      )
    );
    harness.run1();
  }

  function test_run2_revertsWhenRunTwice() public {
    AaveV4DeployTempoMarketHarness harness = _newHarness('run2-twice');
    address hub = _predict(harness.deployInputs()).run2.hub;
    _runThrough(harness, 2);

    vm.expectRevert(
      abi.encodeWithSelector(AaveV4DeployTempoMarket.AlreadyDeployed.selector, 'Hub', hub)
    );
    harness.run2();
  }

  function test_run3_revertsWhenRunTwice() public {
    AaveV4DeployTempoMarketHarness harness = _newHarness('run3-twice');
    address spoke = _predict(harness.deployInputs()).run3.spoke;
    _runThrough(harness, 3);

    vm.expectRevert(
      abi.encodeWithSelector(AaveV4DeployTempoMarket.AlreadyDeployed.selector, 'Spoke', spoke)
    );
    harness.run3();
  }

  function test_run4_revertsWhenRunTwice() public {
    AaveV4DeployTempoMarketHarness harness = _newHarness('run4-twice');
    AaveV4TempoAddresses.Addresses memory a = _predict(harness.deployInputs());
    _runThrough(harness, 4);

    vm.expectRevert(
      abi.encodeWithSelector(
        AaveV4DeployTempoMarket.AaveOracleSpokeAlreadySet.selector,
        a.run1.aaveOracle,
        a.run3.spoke
      )
    );
    harness.run4();
  }

  function test_run2_revertsWhenThePreviousReportDisagrees() public {
    AaveV4DeployTempoMarketHarness harness = _newHarness('report-mismatch');
    address accessManager = _predict(harness.deployInputs()).run1.accessManager;
    address reported = makeAddr('reported');
    _runThrough(harness, 1);
    vm.writeJson(
      string.concat('"', vm.toString(reported), '"'),
      _reportPath('report-mismatch', 1),
      '$.accessManager'
    );

    vm.expectRevert(
      abi.encodeWithSelector(
        AaveV4TempoDeployReport.ReportMismatch.selector,
        '$.accessManager',
        reported,
        accessManager
      )
    );
    harness.run2();
  }

  /// @dev Replays each transaction a run broadcasts on a second fork, where it runs as a transaction of its
  ///      own and its gas includes the intrinsic cost.
  function test_everyTransactionFitsTheGasCapAndReachesNoCodeOfItsOwnRun() public {
    uint256 scriptFork = vm.activeFork();
    uint256 replayFork = vm.createFork('tempo', FORK_BLOCK);
    AaveV4DeployTempoMarketHarness harness = _newHarness('gas');
    AaveV4TempoAddresses.Addresses memory a = _predict(harness.deployInputs());

    for (uint8 runId = 1; runId <= 4; ++runId) {
      vm.selectFork(scriptFork);
      vm.startStateDiffRecording();
      _run(harness, runId);
      (Broadcast[] memory broadcasts, Dependencies memory dependencies) = _broadcasts(
        vm.stopAndReturnStateDiff(),
        runId
      );
      assertEq(dependencies.code, 0, 'reaches code created earlier in the run');

      (string[] memory names, address[] memory targets) = _expectedBroadcasts(a, runId);
      assertEq(broadcasts.length, names.length, 'transaction count');

      vm.selectFork(replayFork);
      for (uint256 i; i < broadcasts.length; ++i) {
        assertEq(broadcasts[i].isCreate, targets[i] == address(0), names[i]);
        if (!broadcasts[i].isCreate) {
          assertEq(broadcasts[i].target, targets[i], names[i]);
        }
        (uint256 gasUsed, address created) = _replay(broadcasts[i]);
        if (broadcasts[i].isCreate) {
          assertEq(created, broadcasts[i].target, names[i]);
        }
        emit log_named_uint(
          string.concat('run ', vm.toString(uint256(runId)), ' tx ', vm.toString(i), ' ', names[i]),
          gasUsed
        );
        assertLt(gasUsed, MAX_TX_GAS, names[i]);
      }
    }

    // the replayed transactions alone are the deployment
    _assertWiring(a);
    _assertDeployerHoldsEverything(a);
  }

  /// @dev What the split is for, and what shows the check above can fail.
  function test_singleRunDeploymentReachesCodeOfItsOwnRun() public {
    AaveV4DeployTempoMarketHarness harness = _newHarness('single-run');

    vm.startStateDiffRecording();
    harness.runSingle();
    (Broadcast[] memory broadcasts, Dependencies memory dependencies) = _broadcasts(
      vm.stopAndReturnStateDiff(),
      0
    );

    assertEq(broadcasts.length, 29, 'transaction count');
    assertGt(dependencies.code, 0, 'no dependency');
  }

  function test_liquidationLogicCheck() public {
    string memory json = vm.readFile('scripts/markets/tempo/config/deploy.json');
    address liquidationLogic = vm.parseJsonAddress(json, '.liquidationLogic');
    bytes32 codeHash = vm.parseJsonBytes32(json, '.liquidationLogicCodeHash');

    AaveV4TempoLiquidationLogic.requireDeployed(liquidationLogic, codeHash);

    address empty = makeAddr('empty');
    vm.expectRevert(
      abi.encodeWithSelector(
        AaveV4TempoLiquidationLogic.LiquidationLogicNotDeployed.selector,
        empty
      )
    );
    this.requireDeployed(empty, codeHash);

    address other = Create2Utils.CREATE2_FACTORY;
    vm.expectRevert(
      abi.encodeWithSelector(
        AaveV4TempoLiquidationLogic.LiquidationLogicCodeMismatch.selector,
        other,
        keccak256(other.code),
        codeHash
      )
    );
    this.requireDeployed(other, codeHash);
  }

  function test_run2_revertsWhenLiquidationLogicHasNoCode() public {
    AaveV4DeployTempoMarketHarness harness = _newHarness('liquidation-logic');
    address liquidationLogic = vm.parseJsonAddress(
      vm.readFile('scripts/markets/tempo/config/deploy.json'),
      '.liquidationLogic'
    );
    _runThrough(harness, 1);
    vm.etch(liquidationLogic, '');

    vm.expectRevert(
      abi.encodeWithSelector(
        AaveV4TempoLiquidationLogic.LiquidationLogicNotDeployed.selector,
        liquidationLogic
      )
    );
    harness.run2();
  }

  /// @dev External so that `vm.expectRevert` sees a nested call.
  function requireDeployed(address liquidationLogic, bytes32 codeHash) external view {
    AaveV4TempoLiquidationLogic.requireDeployed(liquidationLogic, codeHash);
  }

  /// @dev The transactions of each run in order, a zero target standing for a contract creation.
  function _expectedBroadcasts(
    AaveV4TempoAddresses.Addresses memory a,
    uint8 runId
  ) internal pure returns (string[] memory names, address[] memory targets) {
    address accessManager = a.run1.accessManager;
    address factory = Create2Utils.CREATE2_FACTORY;

    if (runId == 1) {
      names = new string[](9);
      targets = new address[](9);
      names[0] = 'AaveV4AuthorityBatch';
      names[1] = 'AaveV4HubConfiguratorBatch';
      names[2] = 'AaveV4SpokeConfiguratorBatch';
      names[3] = 'AaveV4TreasurySpokeBatch';
      (names[4], targets[4]) = ('Hub implementation', factory);
      (names[5], targets[5]) = ('AaveV4AaveOracleBatch', factory);
      names[6] = 'AaveV4GatewayBatch';
      names[7] = 'AaveV4GiverTakerPositionManagerBatch';
      names[8] = 'AaveV4ConfigPositionManagerBatch';
    } else if (runId == 2) {
      names = new string[](13);
      targets = new address[](13);
      for (uint256 i; i < 9; ++i) {
        (names[i], targets[i]) = ('labelRole', accessManager);
      }
      (names[9], targets[9]) = ('setTargetFunctionRole HubConfigurator', accessManager);
      (names[10], targets[10]) = ('setTargetFunctionRole SpokeConfigurator', accessManager);
      names[11] = 'AaveV4HubProxyBatch';
      (names[12], targets[12]) = ('Spoke implementation', factory);
    } else if (runId == 3) {
      names = new string[](4);
      targets = new address[](4);
      for (uint256 i; i < 3; ++i) {
        (names[i], targets[i]) = ('setTargetFunctionRole Hub', accessManager);
      }
      names[3] = 'AaveV4SpokeProxyBatch';
    } else {
      names = new string[](3);
      targets = new address[](3);
      (names[0], targets[0]) = ('AaveV4AaveOracleBatch.setSpoke', a.run1.aaveOracleBatch);
      (names[1], targets[1]) = ('setTargetFunctionRole Spoke', accessManager);
      (names[2], targets[2]) = ('setTargetFunctionRole Spoke', accessManager);
    }
  }

  function _recordState(
    uint256 flow,
    VmSafe.AccountAccess[] memory accesses,
    AaveV4TempoAddresses.Entry[] memory entries
  ) internal {
    for (uint256 i; i < accesses.length; ++i) {
      VmSafe.StorageAccess[] memory storageAccesses = accesses[i].storageAccesses;
      for (uint256 j; j < storageAccesses.length; ++j) {
        address account = storageAccesses[j].account;
        bytes32 slot = storageAccesses[j].slot;
        if (
          storageAccesses[j].isWrite &&
          !storageAccesses[j].reverted &&
          _isMarketContract[account] &&
          !_isWritten[flow][account][slot]
        ) {
          _isWritten[flow][account][slot] = true;
          _slotValue[flow][account][slot] = vm.load(account, slot);
          _writtenSlots[flow].push(Slot({account: account, slot: slot}));
        }
      }
    }
    for (uint256 i; i < entries.length; ++i) {
      _codeHash[flow][entries[i].addr] = entries[i].addr.codehash;
    }
  }

  function _assertWiring(AaveV4TempoAddresses.Addresses memory a) internal view {
    IAccessManagerEnumerable accessManager = IAccessManagerEnumerable(a.run1.accessManager);
    address none = address(0);

    assertEq(accessManager.getRoleCount(), 9, 'role count');
    _assertRole(accessManager, Roles.HUB_DOMAIN_ADMIN_ROLE, 'HUB_DOMAIN_ADMIN_ROLE', none);
    _assertRole(accessManager, Roles.HUB_CONFIGURATOR_ROLE, 'HUB_CONFIGURATOR_ROLE', a.run2.hub);
    _assertRole(accessManager, Roles.HUB_FEE_MINTER_ROLE, 'HUB_FEE_MINTER_ROLE', a.run2.hub);
    _assertRole(
      accessManager,
      Roles.HUB_DEFICIT_ELIMINATOR_ROLE,
      'HUB_DEFICIT_ELIMINATOR_ROLE',
      a.run2.hub
    );
    _assertRole(
      accessManager,
      Roles.HUB_CONFIGURATOR_DOMAIN_ADMIN_ROLE,
      'HUB_CONFIGURATOR_DOMAIN_ADMIN_ROLE',
      a.run1.hubConfigurator
    );
    _assertRole(accessManager, Roles.SPOKE_DOMAIN_ADMIN_ROLE, 'SPOKE_DOMAIN_ADMIN_ROLE', none);
    _assertRole(
      accessManager,
      Roles.SPOKE_CONFIGURATOR_ROLE,
      'SPOKE_CONFIGURATOR_ROLE',
      a.run3.spoke
    );
    _assertRole(
      accessManager,
      Roles.SPOKE_USER_POSITION_UPDATER_ROLE,
      'SPOKE_USER_POSITION_UPDATER_ROLE',
      a.run3.spoke
    );
    _assertRole(
      accessManager,
      Roles.SPOKE_CONFIGURATOR_DOMAIN_ADMIN_ROLE,
      'SPOKE_CONFIGURATOR_DOMAIN_ADMIN_ROLE',
      a.run1.spokeConfigurator
    );

    _assertProxy({
      proxy: a.run1.treasurySpoke,
      implementation: a.run1.treasurySpokeImplementation,
      proxyAdmin: a.run1.treasurySpokeProxyAdmin
    });
    _assertProxy({
      proxy: a.run2.hub,
      implementation: a.run1.hubImplementation,
      proxyAdmin: a.run2.hubProxyAdmin
    });
    _assertProxy({
      proxy: a.run3.spoke,
      implementation: a.run2.spokeImplementation,
      proxyAdmin: a.run3.spokeProxyAdmin
    });

    assertEq(IAccessManaged(a.run2.hub).authority(), a.run1.accessManager, 'hub authority');
    assertEq(IAccessManaged(a.run3.spoke).authority(), a.run1.accessManager, 'spoke authority');
    assertEq(
      IAccessManaged(a.run1.hubConfigurator).authority(),
      a.run1.accessManager,
      'hub configurator authority'
    );
    assertEq(
      IAccessManaged(a.run1.spokeConfigurator).authority(),
      a.run1.accessManager,
      'spoke configurator authority'
    );

    assertEq(IAssetInterestRateStrategy(a.run2.irStrategy).HUB(), a.run2.hub, 'strategy hub');
    assertEq(ISpoke(a.run3.spoke).ORACLE(), a.run1.aaveOracle, 'spoke oracle');
    assertEq(ISpoke(a.run3.spoke).MAX_USER_RESERVES_LIMIT(), type(uint16).max, 'limit');
    assertEq(IAaveOracle(a.run1.aaveOracle).spoke(), a.run3.spoke, 'oracle spoke');
    assertEq(IAaveOracle(a.run1.aaveOracle).decimals(), 8, 'oracle decimals');
  }

  /// @dev With `grantRoles` false the deployment grants no role, so the initial admin is the only member.
  function _assertDeployerHoldsEverything(AaveV4TempoAddresses.Addresses memory a) internal view {
    IAccessManagerEnumerable accessManager = IAccessManagerEnumerable(a.run1.accessManager);
    assertEq(accessManager.getRoleMemberCount(Roles.ACCESS_MANAGER_ADMIN_ROLE), 1, 'admin count');
    assertEq(accessManager.getRoleMember(Roles.ACCESS_MANAGER_ADMIN_ROLE, 0), DEPLOYER, 'admin');
    uint64[] memory roles = accessManager.getRoles(0, accessManager.getRoleCount());
    for (uint256 i; i < roles.length; ++i) {
      assertEq(accessManager.getRoleMemberCount(roles[i]), 0, 'role member');
    }

    assertEq(Ownable(a.run1.treasurySpokeProxyAdmin).owner(), DEPLOYER, 'treasury ProxyAdmin');
    assertEq(Ownable(a.run2.hubProxyAdmin).owner(), DEPLOYER, 'hub ProxyAdmin');
    assertEq(Ownable(a.run3.spokeProxyAdmin).owner(), DEPLOYER, 'spoke ProxyAdmin');
    assertEq(AaveV4AaveOracleBatch(a.run1.aaveOracleBatch).OWNER(), DEPLOYER, 'oracle batch');

    _assertOwned(a.run1.treasurySpoke, 'TreasurySpoke');
    _assertOwned(a.run1.signatureGateway, 'SignatureGateway');
    _assertOwned(a.run1.giverPositionManager, 'GiverPositionManager');
    _assertOwned(a.run1.takerPositionManager, 'TakerPositionManager');
    _assertOwned(a.run1.configPositionManager, 'ConfigPositionManager');
  }

  function _assertRole(
    IAccessManagerEnumerable accessManager,
    uint64 roleId,
    string memory label,
    address target
  ) internal view {
    assertEq(accessManager.getLabelOfRole(roleId), label, label);

    bytes4[] memory selectors = _selectors(roleId);
    if (selectors.length == 0) {
      assertEq(accessManager.getRoleTargetCount(roleId), 0, label);
      return;
    }
    assertEq(accessManager.getRoleTargetCount(roleId), 1, label);
    assertEq(accessManager.getRoleTarget(roleId, 0), target, label);
    assertEq(accessManager.getRoleTargetSelectorCount(roleId, target), selectors.length, label);
    for (uint256 i; i < selectors.length; ++i) {
      assertEq(accessManager.getTargetFunctionRole(target, selectors[i]), roleId, label);
    }
  }

  function _selectors(uint64 roleId) internal pure returns (bytes4[] memory) {
    if (roleId == Roles.HUB_CONFIGURATOR_ROLE) {
      return Roles.getHubConfiguratorRoleSelectors();
    } else if (roleId == Roles.HUB_FEE_MINTER_ROLE) {
      return Roles.getHubFeeMinterRoleSelectors();
    } else if (roleId == Roles.HUB_DEFICIT_ELIMINATOR_ROLE) {
      return Roles.getHubDeficitEliminatorRoleSelectors();
    } else if (roleId == Roles.HUB_CONFIGURATOR_DOMAIN_ADMIN_ROLE) {
      return Roles.getHubConfiguratorDomainAdminRoleSelectors();
    } else if (roleId == Roles.SPOKE_CONFIGURATOR_ROLE) {
      return Roles.getSpokeConfiguratorRoleSelectors();
    } else if (roleId == Roles.SPOKE_USER_POSITION_UPDATER_ROLE) {
      return Roles.getSpokePositionUpdaterRoleSelectors();
    } else if (roleId == Roles.SPOKE_CONFIGURATOR_DOMAIN_ADMIN_ROLE) {
      return Roles.getSpokeConfiguratorDomainAdminRoleSelectors();
    }
    return new bytes4[](0);
  }

  function _assertProxy(address proxy, address implementation, address proxyAdmin) internal view {
    assertEq(
      address(uint160(uint256(vm.load(proxy, ERC1967Utils.IMPLEMENTATION_SLOT)))),
      implementation,
      'implementation'
    );
    assertEq(
      address(uint160(uint256(vm.load(proxy, ERC1967Utils.ADMIN_SLOT)))),
      proxyAdmin,
      'proxy admin'
    );
  }

  function _assertOwned(address ownable, string memory name) internal view {
    assertEq(Ownable2Step(ownable).owner(), DEPLOYER, name);
    assertEq(Ownable2Step(ownable).pendingOwner(), address(0), name);
  }
}

/// @title AaveV4TempoPhasedDeployGuardsTest
/// @author Aave Labs
/// @notice The checks a run makes before anything else, run as forge's default sender.
/// forge-config: default.networks.network = "tempo"
contract AaveV4TempoPhasedDeployGuardsTest is AaveV4TempoPhasedDeployBase {
  function test_run1_revertsForAnyOtherBroadcaster() public {
    AaveV4DeployTempoMarketHarness harness = _newHarness('broadcaster');

    vm.expectRevert(
      abi.encodeWithSelector(
        AaveV4DeployTempoMarket.UnexpectedBroadcaster.selector,
        DEFAULT_SENDER,
        DEPLOYER
      )
    );
    harness.run1();
  }

  function test_run1_revertsOnAnotherChain() public {
    AaveV4DeployTempoMarketHarness harness = _newHarness('chain-id');
    vm.chainId(1);

    vm.expectRevert('chain id mismatch');
    harness.run1();
  }
}
