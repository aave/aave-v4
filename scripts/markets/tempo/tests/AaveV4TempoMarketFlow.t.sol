// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {AaveV4ConfigureTempo} from 'scripts/markets/tempo/AaveV4ConfigureTempo.s.sol';
import {AaveV4DeployTempoConfigEngine} from 'scripts/markets/tempo/AaveV4DeployTempoConfigEngine.s.sol';
import {AaveV4RelinquishTempo} from 'scripts/markets/tempo/AaveV4RelinquishTempo.s.sol';
import {AaveV4TempoRunBase} from 'scripts/markets/tempo/AaveV4TempoRunBase.sol';
import {AaveV4VerifyTempo} from 'scripts/markets/tempo/AaveV4VerifyTempo.s.sol';
import {AaveV4TempoConfigInputs} from 'scripts/markets/tempo/libraries/AaveV4TempoConfigInputs.sol';
import {AaveV4TempoHandover} from 'scripts/markets/tempo/libraries/AaveV4TempoHandover.sol';
import {
  AaveV4TempoSafeBatch,
  IACLManager,
  IPoolAddressesProvider
} from 'scripts/markets/tempo/libraries/AaveV4TempoSafeBatch.sol';
import {AaveV4TempoVerification} from 'scripts/markets/tempo/libraries/AaveV4TempoVerification.sol';
import {
  AaveV4DeployTempoMarketHarness,
  AaveV4TempoPhasedDeployBase
} from 'scripts/markets/tempo/tests/AaveV4TempoPhasedDeploy.t.sol';
import {IAccessManagerEnumerable} from 'src/access/interfaces/IAccessManagerEnumerable.sol';
import {ERC1967Utils} from 'src/dependencies/openzeppelin/ERC1967Utils.sol';
import {IERC20} from 'src/dependencies/openzeppelin/IERC20.sol';
import {IERC20Metadata} from 'src/dependencies/openzeppelin/IERC20Metadata.sol';
import {Ownable} from 'src/dependencies/openzeppelin/Ownable.sol';
import {Ownable2Step} from 'src/dependencies/openzeppelin/Ownable2Step.sol';
import {Create2Utils} from 'src/deployments/utils/libraries/Create2Utils.sol';
import {IAssetInterestRateStrategy} from 'src/hub/interfaces/IAssetInterestRateStrategy.sol';
import {IHub} from 'src/hub/interfaces/IHub.sol';
import {IHubConfigurator} from 'src/hub/interfaces/IHubConfigurator.sol';
import {IPositionManagerBase} from 'src/position-manager/interfaces/IPositionManagerBase.sol';
import {IAaveOracle} from 'src/spoke/interfaces/IAaveOracle.sol';
import {IPriceFeed} from 'src/spoke/interfaces/IPriceFeed.sol';
import {ISpoke} from 'src/spoke/interfaces/ISpoke.sol';
import {ITokenizationSpoke} from 'src/spoke/interfaces/ITokenizationSpoke.sol';

contract AaveV4DeployTempoConfigEngineHarness is AaveV4DeployTempoConfigEngine {
  string internal _testReportDir;

  constructor(string memory testReportDir_) {
    _testReportDir = testReportDir_;
  }

  /// @dev Tests are non-interactive.
  function _confirm() internal override {}

  function _reportDir() internal view override returns (string memory) {
    return _testReportDir;
  }
}

contract AaveV4ConfigureTempoHarness is AaveV4ConfigureTempo {
  string internal _testReportDir;

  constructor(string memory testReportDir_) {
    _testReportDir = testReportDir_;
  }

  /// @dev Tests are non-interactive.
  function _confirm() internal override {}

  function _reportDir() internal view override returns (string memory) {
    return _testReportDir;
  }
}

contract AaveV4RelinquishTempoHarness is AaveV4RelinquishTempo {
  string internal _testReportDir;

  constructor(string memory testReportDir_) {
    _testReportDir = testReportDir_;
  }

  /// @dev Tests are non-interactive.
  function _confirm() internal override {}

  function _reportDir() internal view override returns (string memory) {
    return _testReportDir;
  }
}

/// @dev Stands for the risk steward, of which the market only reads the owner.
contract RiskStewardMock is Ownable {
  constructor(address owner_) Ownable(owner_) {}
}

abstract contract AaveV4TempoMarketFlowBase is AaveV4TempoPhasedDeployBase {
  struct Flow {
    AaveV4DeployTempoMarketHarness deploy;
    AaveV4DeployTempoConfigEngineHarness configEngine;
    AaveV4ConfigureTempoHarness configure;
    AaveV4RelinquishTempoHarness relinquish;
  }

  /// @dev The steps the deployer runs, in order. Steps 1 to 4 are the deploy runs.
  uint8 internal constant CONFIG_ENGINE = 5;
  uint8 internal constant CONFIGURE_RUN_1 = 6;
  uint8 internal constant CONFIGURE_RUN_2 = 7;
  uint8 internal constant RELINQUISH = 8;

  address internal constant SECURITY_COUNCIL = 0x187AAE17d4931310B3fc75743e7F16Bdc9eD77e9;
  address internal constant SECURITY_COUNCIL_EXECUTOR = 0x74516924b6385F7F2290c5d8edd809aFeAe88429;
  address internal constant ACL_MANAGER = 0xeD1706A278980ea6d12c2415cA2Fd538351a80F7;
  address internal constant POOL_ADDRESSES_PROVIDER = 0x1847569b129f6f494E9Af445128601B084150834;

  address internal constant CBBTC = 0x20C000000000000000000000c412Ec89D0c08be5;
  address internal constant OUSD = 0x20c0000000000000000000006a37DA5C996874BE;
  address internal constant CBBTC_FEED = 0x09025C12E6aA648a209f68B82839b786fbAea2d1;
  address internal constant ONE_USD_ADAPTER = 0xCcE4d712CA51098e89F26f79F114132942DE9134;
  uint256 internal constant CBBTC_ID = 0;
  uint256 internal constant OUSD_ID = 1;

  address internal constant ACCESS_MANAGER = 0x0a5E3925ba7d67013d3041297AB904A2204c011a;
  address internal constant HUB_CONFIGURATOR = 0xBc4aF653F60Ca0be24AcB34A8738dFeA65c4d55E;
  address internal constant SPOKE_CONFIGURATOR = 0x5c3ffB984c2eea678E0457f9F1403B8052caBb69;
  address internal constant TREASURY_SPOKE = 0xC80fdca153c7f09f4599a584847299BADc29859F;
  address internal constant TREASURY_SPOKE_PROXY_ADMIN = 0x4cF54875c781eCb1A68E069C88Bc158118020b0f;
  address internal constant AAVE_ORACLE = 0x732e410699824B3BCf0101b965C8A7997CC7F1F9;
  address internal constant SIGNATURE_GATEWAY = 0xAFF381A71495dF64bFa64E4043E2e2c9C85EC4C4;
  address internal constant GIVER_POSITION_MANAGER = 0x8Cfa9d40A4C9CfdfF65ae3778B042594b1cbCDD0;
  address internal constant TAKER_POSITION_MANAGER = 0x5fD307C0B29cf3AF8d5173Ab6f30E5a67aF1ffCB;
  address internal constant CONFIG_POSITION_MANAGER = 0x68e27377d6C09DE95C8334Fd447357a5685A9304;
  address internal constant HUB = 0x75c61FC40bB17f74008ae035996842Fa734228bC;
  address internal constant HUB_PROXY_ADMIN = 0xb124dF8c7c10664294D453574EB890ac5A567EA9;
  address internal constant IR_STRATEGY = 0x28c4F10c7582b57A251c386937336BF850921cc4;
  address internal constant SPOKE = 0x4BD03a51f49E67eD111Fa4BE31c0a3896296ae12;
  address internal constant SPOKE_PROXY_ADMIN = 0x6Fd95b697d44E31979d1fB4f9f8F4C5729556297;
  address internal constant OUSD_TOKENIZATION_SPOKE = 0x9970c662ebfffE0A1c765071739D839979F9FB1F;
  address internal constant OUSD_TOKENIZATION_SPOKE_IMPLEMENTATION =
    0x99156B15b36e87E4516672880C9694CD9a9A0C4b;
  address internal constant OUSD_TOKENIZATION_SPOKE_PROXY_ADMIN =
    0x25606E6792fEb4f7b6C57e0f6748FbD88454bd14;

  /// @dev aave-price-feeds `OneUSDFixedAdapter`, which that repository deploys with this salt.
  bytes32 internal constant ONE_USD_ADAPTER_SALT = 'v1';
  bytes internal constant ONE_USD_ADAPTER_CREATION_CODE =
    hex'6080604052348015600e575f5ffd5b506101568061001c5f395ff3fe608060405234801561000f575f5ffd5b5060043610610060575f3560e01c80632e0f262514610064578063313ce5671461007e57806350d25bcd1461008557806367781c0e146100995780637284e416146100a4578063feaf968c146100cd575b5f5ffd5b60085b60405160ff90911681526020015b60405180910390f35b6008610067565b6305f5e1005b604051908152602001610075565b61008b6305f5e10081565b604080518082018252600781526613d391481554d160ca1b6020820152905161007591906100fe565b604080515f8082526305f5e1006020830152429282018390526060820192909252608081019190915260a001610075565b602081525f82518060208401525f5b8181101561012a576020818601810151604086840101520161010d565b505f604082850101526040601f19601f8301168401019150509291505056fea164736f6c634300081c000a';

  string internal constant SAFE_ROUND_1_PATH = 'scripts/markets/tempo/docs/safe-1-setup.json';

  function setUp() public virtual override {
    super.setUp();
    _deployOneUsdAdapter();
  }

  /// @dev Step 1 of the rollout, which the price feeds repository owns.
  function _deployOneUsdAdapter() internal {
    (bool success, bytes memory returnData) = Create2Utils.CREATE2_FACTORY.call(
      abi.encodePacked(ONE_USD_ADAPTER_SALT, ONE_USD_ADAPTER_CREATION_CODE)
    );
    assertTrue(success, 'adapter deployment');
    assertEq(address(uint160(bytes20(returnData))), ONE_USD_ADAPTER, 'adapter address');
  }

  function _newFlow(string memory name) internal returns (Flow memory flow) {
    flow.deploy = _newHarness(name);
    string memory reportDir = string.concat(REPORT_DIR, name, '/');
    flow.configEngine = new AaveV4DeployTempoConfigEngineHarness(reportDir);
    flow.configure = new AaveV4ConfigureTempoHarness(reportDir);
    flow.relinquish = new AaveV4RelinquishTempoHarness(reportDir);
  }

  function _step(Flow memory flow, uint8 step) internal {
    if (step < CONFIG_ENGINE) {
      _run(flow.deploy, step);
    } else if (step == CONFIG_ENGINE) {
      flow.configEngine.run();
    } else if (step == CONFIGURE_RUN_1) {
      flow.configure.run1();
    } else if (step == CONFIGURE_RUN_2) {
      flow.configure.run2();
    } else {
      flow.relinquish.run();
    }
  }

  function _steps(Flow memory flow, uint8 lastStep) internal {
    for (uint8 step = 1; step <= lastStep; ++step) {
      _step(flow, step);
    }
  }

  /// @dev The Security Council's first transaction, call by call as the committed file lists them.
  function _executeSafeRound1() internal {
    string memory json = vm.readFile(SAFE_ROUND_1_PATH);
    assertEq(vm.parseJsonString(json, '.chainId'), '4217', 'chain id');
    assertEq(
      vm.parseJsonAddress(json, '.meta.createdFromSafeAddress'),
      SECURITY_COUNCIL,
      'safe address'
    );
    uint256 count;
    while (vm.keyExistsJson(json, _transactionPath(count))) {
      assertEq(
        vm.parseJsonString(json, string.concat(_transactionPath(count), '.value')),
        '0',
        'value'
      );
      vm.prank(SECURITY_COUNCIL);
      (bool success, ) = vm
        .parseJsonAddress(json, string.concat(_transactionPath(count), '.to'))
        .call(vm.parseJsonBytes(json, string.concat(_transactionPath(count), '.data')));
      assertTrue(success, 'safe round 1 call');
      ++count;
    }
    assertEq(count, 8, 'safe round 1 call count');
  }

  /// @dev What the activation payload does, run by the Security Council Executor. It leaves the OUSD
  ///      TokenizationSpoke halted.
  function _activate() internal returns (address riskSteward) {
    riskSteward = address(new RiskStewardMock(SECURITY_COUNCIL_EXECUTOR));

    vm.startPrank(SECURITY_COUNCIL_EXECUTOR);
    IAccessManagerEnumerable(ACCESS_MANAGER).grantRole(200, riskSteward, 0);
    IAccessManagerEnumerable(ACCESS_MANAGER).grantRole(400, riskSteward, 0);
    IACLManager(ACL_MANAGER).addRiskAdmin(riskSteward);
    for (uint256 assetId; assetId < IHub(HUB).getAssetCount(); ++assetId) {
      for (uint256 i; i < IHub(HUB).getSpokeCount(assetId); ++i) {
        address spoke = IHub(HUB).getSpokeAddress(assetId, i);
        if (spoke == OUSD_TOKENIZATION_SPOKE) continue;
        IHubConfigurator(HUB_CONFIGURATOR).updateSpokeHalted({
          hub: HUB,
          assetId: assetId,
          spoke: spoke,
          halted: false
        });
      }
    }
    vm.stopPrank();
  }

  /// @dev The later step that opens the OUSD TokenizationSpoke, run by the Security Council Executor.
  function _enableTokenizationSpoke() internal {
    vm.prank(SECURITY_COUNCIL_EXECUTOR);
    IHubConfigurator(HUB_CONFIGURATOR).updateSpokeHalted({
      hub: HUB,
      assetId: OUSD_ID,
      spoke: OUSD_TOKENIZATION_SPOKE,
      halted: false
    });
  }

  function _transactionPath(uint256 index) internal pure returns (string memory) {
    return string.concat('.transactions[', vm.toString(index), ']');
  }
}

/// @title AaveV4TempoMarketFlowTest
/// @author Aave Labs
/// @notice Runs the whole rollout of the Tempo market on a Tempo fork, as the deployer and under Tempo gas rules,
///         and checks the result against values written here rather than read from the config. Needs
///         `FOUNDRY_LIBRARIES` and `RPC_TEMPO` set as `make tempo-test` sets them.
/// forge-config: default.networks.network = "tempo"
/// forge-config: default.sender = "0x26D595DdDbAd81Bf976eF6f24686a12A800b141F"
contract AaveV4TempoMarketFlowTest is AaveV4TempoMarketFlowBase {
  struct SpokeCaps {
    uint40 addCap;
    uint40 drawCap;
    uint24 riskPremiumThreshold;
  }

  address internal constant CBBTC_HOLDER = 0x33620f62C5b9B2086dD6b62F4A297A9f30347029;
  address internal constant OUSD_HOLDER = 0x7b6A970Ce145a0558E8677775CA2EE05C77870a4;

  /// @dev The deploy run whose transactions read storage an earlier one of the same run wrote: each role label
  ///      and selector mapping adds to sets the AccessManager shares between roles.
  uint8 internal constant STORAGE_DEPENDENT_STEP = 2;

  AaveV4VerifyTempo internal _verifier;

  function setUp() public override {
    super.setUp();
    _verifier = new AaveV4VerifyTempo();
    // read on the fork the transactions are replayed on too
    vm.makePersistent(address(_verifier));
  }

  function test_fullFlow() public {
    Flow memory flow = _newFlow('flow');

    for (uint8 step = 1; step < CONFIG_ENGINE; ++step) {
      _step(flow, step);
      _verifier.afterDeployRun(step);
    }
    _step(flow, CONFIG_ENGINE);
    _verifier.afterConfigEngine();
    _assertConfigEngine();

    _step(flow, CONFIGURE_RUN_1);
    _verifier.afterConfigureRun1();
    _step(flow, CONFIGURE_RUN_2);
    _verifier.afterConfigure();
    _assertParameters({halted: true});
    _assertOwnedBy({proxyAdminOwner: DEPLOYER, owner: DEPLOYER, pendingOwner: address(0)});
    _assertRoleMembers(0, _list(DEPLOYER));
    _assertRoleMembers(200, _list(DEPLOYER));
    _assertRoleMembers(400, _list(DEPLOYER));

    _step(flow, RELINQUISH);
    _verifier.afterRelinquish();
    _assertParameters({halted: true});
    _assertOwnedBy({
      proxyAdminOwner: SECURITY_COUNCIL,
      owner: DEPLOYER,
      pendingOwner: SECURITY_COUNCIL
    });
    _assertRoles({riskSteward: address(0)});
    _assertDeployerHoldsNoRole();

    _executeSafeRound1();
    _verifier.afterSafeRound1();
    _assertParameters({halted: true});
    _assertOwnedBy({
      proxyAdminOwner: SECURITY_COUNCIL,
      owner: SECURITY_COUNCIL,
      pendingOwner: address(0)
    });
    _assertRoles({riskSteward: address(0)});
    _assertDeployerHoldsNoRole();
    _assertAcl({riskSteward: address(0)});
    _assertWiring();

    address riskSteward = _activate();
    _verifier.afterActivation(riskSteward);
    _assertParameters({halted: false});
    _assertRoles({riskSteward: riskSteward});
    _assertAcl({riskSteward: riskSteward});
    _verifier.codeHashes();
  }

  /// @dev Replays each transaction of each run on a second fork twice: alone on the chain as it is before the
  ///      run, which is what forge estimates its gas against, then in order, which is what is broadcast.
  function test_everyTransactionOfEveryRunFitsTheGasCapAndStandsAlone() public {
    uint256 scriptFork = vm.activeFork();
    uint256 replayFork = vm.createSelectFork('tempo', FORK_BLOCK);
    _deployOneUsdAdapter();
    vm.selectFork(scriptFork);
    Flow memory flow = _newFlow('flow-gas');

    for (uint8 step = 1; step <= RELINQUISH; ++step) {
      vm.selectFork(scriptFork);
      vm.startStateDiffRecording();
      _step(flow, step);
      (Broadcast[] memory broadcasts, Dependencies memory dependencies) = _broadcasts(
        vm.stopAndReturnStateDiff(),
        step
      );
      assertEq(dependencies.code, 0, 'reaches code created earlier in the run');
      if (step == STORAGE_DEPENDENT_STEP) {
        assertGt(dependencies.storageSlots, 0, 'no storage dependency');
      } else {
        assertEq(dependencies.storageSlots, 0, 'reads storage written earlier in the run');
      }
      _assertExpectedBroadcasts(broadcasts, step);

      vm.selectFork(replayFork);
      uint256[] memory gasAlone = new uint256[](broadcasts.length);
      for (uint256 i; i < broadcasts.length; ++i) {
        uint256 snapshot = vm.snapshotState();
        (gasAlone[i], ) = _replay(broadcasts[i]);
        vm.revertToState(snapshot);
      }
      for (uint256 i; i < broadcasts.length; ++i) {
        string memory name = string.concat(
          'step ',
          vm.toString(uint256(step)),
          ' tx ',
          vm.toString(i)
        );
        (uint256 gasInOrder, address created) = _replay(broadcasts[i]);
        if (broadcasts[i].isCreate) {
          assertEq(created, broadcasts[i].target, name);
        }
        emit log_named_uint(name, gasInOrder);
        assertLt(gasAlone[i], MAX_TX_GAS, name);
        if (step == STORAGE_DEPENDENT_STEP) {
          // estimated higher than it costs, never lower
          emit log_named_uint(string.concat(name, ' estimated'), gasAlone[i]);
          assertGe(gasAlone[i], gasInOrder, name);
        } else {
          assertEq(gasAlone[i], gasInOrder, name);
        }
      }
    }

    // the replayed transactions alone are the rollout
    _verifier.afterRelinquish();
  }

  function test_configEngine_revertsWhenRunTwice() public {
    Flow memory flow = _newFlow('engine-twice');
    _step(flow, CONFIG_ENGINE);

    vm.expectRevert(AaveV4DeployTempoConfigEngine.AlreadyDeployed.selector);
    flow.configEngine.run();
  }

  /// @dev What a run that stopped midway leaves behind, or a library someone else deployed first.
  function test_configEngine_deploysOnlyWhatIsMissing() public {
    Flow memory flow = _newFlow('engine-partial');
    AaveV4TempoConfigInputs.EngineContract[] memory contracts = AaveV4TempoConfigInputs
      .readEngineContracts();
    Create2Utils.create2Deploy(bytes32(0), vm.getCode(contracts[0].artifact));
    Create2Utils.create2Deploy(bytes32(0), vm.getCode(contracts[3].artifact));

    vm.startStateDiffRecording();
    flow.configEngine.run();
    (Broadcast[] memory broadcasts, ) = _broadcasts(vm.stopAndReturnStateDiff(), CONFIG_ENGINE);

    assertEq(broadcasts.length, 4, 'transaction count');
    _assertConfigEngine();
  }

  function test_configEngine_revertsWhenAnAddressHoldsOtherCode() public {
    Flow memory flow = _newFlow('engine-other-code');
    address hubEngine = 0x0Ef779E001e051213a9F1588e7Dc718107B5a473;
    vm.etch(hubEngine, hex'00');

    vm.expectRevert(
      abi.encodeWithSelector(
        AaveV4DeployTempoConfigEngine.UnexpectedCodeHash.selector,
        'HubEngine',
        keccak256(hex'00'),
        bytes32(0x6a1ab74812e492239457b7cc851f99eeafb5d887d272a9ffb523acb45ce4faa2)
      )
    );
    flow.configEngine.run();
  }

  /// @dev The engine does not depend on the market: it can be deployed before it.
  function test_configEngine_runsBeforeTheDeployment() public {
    Flow memory flow = _newFlow('engine-first');
    _step(flow, CONFIG_ENGINE);
    _assertConfigEngine();
  }

  function test_configureRun1_revertsBeforeTheDeployment() public {
    Flow memory flow = _newFlow('configure-before-deploy');

    vm.expectRevert(
      abi.encodeWithSelector(
        AaveV4TempoVerification.MissingCode.selector,
        'AccessManager',
        ACCESS_MANAGER
      )
    );
    flow.configure.run1();
  }

  function test_configureRun1_revertsBeforeDeployRun4() public {
    Flow memory flow = _newFlow('configure-before-run4');
    _steps(flow, 3);

    vm.expectRevert(
      abi.encodeWithSelector(
        AaveV4TempoVerification.UnexpectedAddress.selector,
        'AaveOracle spoke',
        address(0),
        SPOKE
      )
    );
    flow.configure.run1();
  }

  function test_configureRun1_revertsWithoutThePriceSource() public {
    Flow memory flow = _newFlow('configure-no-source');
    _steps(flow, 4);
    vm.etch(ONE_USD_ADAPTER, '');

    vm.expectRevert(
      abi.encodeWithSelector(
        AaveV4TempoVerification.MissingCode.selector,
        'OUSD price source',
        ONE_USD_ADAPTER
      )
    );
    flow.configure.run1();
  }

  function test_configureRun1_revertsWhenThePriceSourceIsNotFixed() public {
    Flow memory flow = _newFlow('configure-source-price');
    _steps(flow, 4);
    vm.mockCall(ONE_USD_ADAPTER, abi.encodeCall(IPriceFeed.latestAnswer, ()), abi.encode(0.99e8));

    vm.expectRevert(
      abi.encodeWithSelector(
        AaveV4TempoVerification.UnexpectedInt.selector,
        'OUSD fixed price',
        int256(0.99e8),
        int256(1e8)
      )
    );
    flow.configure.run1();
  }

  function test_configureRun1_revertsWhenTheTokenDecimalsDiffer() public {
    Flow memory flow = _newFlow('configure-decimals');
    _steps(flow, 4);
    vm.mockCall(CBBTC, abi.encodeCall(IERC20Metadata.decimals, ()), abi.encode(uint8(8)));

    vm.expectRevert(
      abi.encodeWithSelector(
        AaveV4TempoVerification.UnexpectedUint.selector,
        'cbBTC decimals',
        8,
        6
      )
    );
    flow.configure.run1();
  }

  function test_configureRun1_revertsWhenRunTwice() public {
    Flow memory flow = _newFlow('configure-run1-twice');
    _steps(flow, CONFIGURE_RUN_1);

    vm.expectRevert(abi.encodeWithSelector(AaveV4ConfigureTempo.AlreadyListed.selector, 2));
    flow.configure.run1();
  }

  function test_configureRun2_revertsBeforeRun1() public {
    Flow memory flow = _newFlow('configure-run2-first');
    _steps(flow, CONFIG_ENGINE);

    vm.expectRevert(abi.encodeWithSelector(AaveV4ConfigureTempo.AssetsNotListed.selector, 0, 2));
    flow.configure.run2();
  }

  function test_configureRun2_revertsWhenRunTwice() public {
    Flow memory flow = _newFlow('configure-run2-twice');
    _steps(flow, CONFIGURE_RUN_2);

    vm.expectRevert(
      abi.encodeWithSelector(
        AaveV4ConfigureTempo.AlreadyDeployed.selector,
        'OUSD TokenizationSpoke',
        OUSD_TOKENIZATION_SPOKE
      )
    );
    flow.configure.run2();
  }

  /// @dev The market is closed from the transaction that lists the assets, not from the last run only.
  function test_configureRun1_leavesEveryAssetHalted() public {
    Flow memory flow = _newFlow('configure-run1-halted');
    _steps(flow, CONFIGURE_RUN_1);

    AaveV4TempoHandover.requireHalted(AaveV4TempoConfigInputs.readMarket());
    assertTrue(IHub(HUB).getSpokeConfig(CBBTC_ID, SPOKE).halted, 'cbBTC Spoke');
    assertTrue(IHub(HUB).getSpokeConfig(OUSD_ID, SPOKE).halted, 'OUSD Spoke');
    assertTrue(IHub(HUB).getSpokeConfig(CBBTC_ID, TREASURY_SPOKE).halted, 'cbBTC TreasurySpoke');
    assertTrue(IHub(HUB).getSpokeConfig(OUSD_ID, TREASURY_SPOKE).halted, 'OUSD TreasurySpoke');
  }

  function test_relinquish_revertsBeforeConfiguration() public {
    Flow memory flow = _newFlow('relinquish-before-configure');
    _steps(flow, CONFIG_ENGINE);

    vm.expectRevert(abi.encodeWithSelector(AaveV4RelinquishTempo.AssetsNotListed.selector, 0, 2));
    flow.relinquish.run();
  }

  function test_relinquish_revertsBeforeConfigureRun2() public {
    Flow memory flow = _newFlow('relinquish-before-run2');
    _steps(flow, CONFIGURE_RUN_1);

    vm.expectRevert(
      abi.encodeWithSelector(
        AaveV4TempoVerification.MissingCode.selector,
        'OUSD TokenizationSpoke ProxyAdmin',
        OUSD_TOKENIZATION_SPOKE_PROXY_ADMIN
      )
    );
    flow.relinquish.run();
  }

  function test_relinquish_revertsUnlessEveryPairIsHalted() public {
    Flow memory flow = _newFlow('relinquish-not-halted');
    _steps(flow, CONFIGURE_RUN_2);
    vm.prank(DEPLOYER);
    IHubConfigurator(HUB_CONFIGURATOR).updateSpokeHalted({
      hub: HUB,
      assetId: OUSD_ID,
      spoke: OUSD_TOKENIZATION_SPOKE,
      halted: false
    });

    vm.expectRevert(
      abi.encodeWithSelector(
        AaveV4TempoHandover.NotHalted.selector,
        OUSD_ID,
        OUSD_TOKENIZATION_SPOKE
      )
    );
    flow.relinquish.run();
  }

  function test_relinquish_revertsWhenAParameterDiffersFromTheConfig() public {
    Flow memory flow = _newFlow('relinquish-parameter');
    _steps(flow, CONFIGURE_RUN_2);
    vm.prank(DEPLOYER);
    IHubConfigurator(HUB_CONFIGURATOR).updateSpokeAddCap({
      hub: HUB,
      assetId: CBBTC_ID,
      spoke: SPOKE,
      addCap: 251
    });

    vm.expectRevert(
      abi.encodeWithSelector(
        AaveV4TempoVerification.UnexpectedUint.selector,
        'cbBTC Spoke addCap',
        251,
        250
      )
    );
    flow.relinquish.run();
  }

  function test_relinquish_revertsWhenRunTwice() public {
    Flow memory flow = _newFlow('relinquish-twice');
    _steps(flow, RELINQUISH);

    vm.expectRevert(
      abi.encodeWithSelector(AaveV4RelinquishTempo.DeployerNotAdmin.selector, DEPLOYER)
    );
    flow.relinquish.run();
  }

  function test_verification_revertsAtAnotherStage() public {
    Flow memory flow = _newFlow('verification');
    _steps(flow, 2);
    vm.expectRevert(
      abi.encodeWithSelector(AaveV4TempoVerification.UnexpectedCode.selector, 'Hub', HUB)
    );
    _verifier.afterDeployRun(1);
    vm.expectRevert(
      abi.encodeWithSelector(AaveV4TempoVerification.MissingCode.selector, 'Spoke', SPOKE)
    );
    _verifier.afterDeployRun(3);
    vm.expectRevert(
      abi.encodeWithSelector(
        AaveV4TempoVerification.MissingCode.selector,
        'TokenizationSpokeDeployer',
        0xa5bAe1756fd1b621351263B50Ab8008Aed87b7F8
      )
    );
    _verifier.afterConfigEngine();

    _step(flow, 3);
    _step(flow, 4);
    _step(flow, CONFIG_ENGINE);
    _step(flow, CONFIGURE_RUN_1);
    vm.expectRevert(
      abi.encodeWithSelector(
        AaveV4TempoVerification.UnexpectedUint.selector,
        'members of role 101',
        1,
        0
      )
    );
    _verifier.afterDeployRun(4);

    _step(flow, CONFIGURE_RUN_2);
    vm.expectRevert(
      abi.encodeWithSelector(
        AaveV4TempoVerification.UnexpectedUint.selector,
        'OUSD spoke count',
        3,
        2
      )
    );
    _verifier.afterConfigureRun1();
    vm.expectRevert(
      abi.encodeWithSelector(
        AaveV4TempoVerification.UnexpectedUint.selector,
        'members of role 0',
        1,
        2
      )
    );
    _verifier.afterRelinquish();

    _step(flow, RELINQUISH);
    vm.expectRevert(
      abi.encodeWithSelector(
        AaveV4TempoVerification.UnexpectedUint.selector,
        'members of role 0',
        2,
        1
      )
    );
    _verifier.afterConfigure();
    vm.expectRevert(
      abi.encodeWithSelector(
        AaveV4TempoVerification.UnexpectedAddress.selector,
        'TreasurySpoke owner',
        DEPLOYER,
        SECURITY_COUNCIL
      )
    );
    _verifier.afterSafeRound1();

    _executeSafeRound1();
    vm.expectRevert(
      abi.encodeWithSelector(
        AaveV4TempoVerification.UnexpectedAddress.selector,
        'TreasurySpoke owner',
        SECURITY_COUNCIL,
        DEPLOYER
      )
    );
    _verifier.afterRelinquish();
    vm.expectRevert(
      abi.encodeWithSelector(
        AaveV4TempoVerification.UnexpectedUint.selector,
        'members of role 200',
        1,
        2
      )
    );
    _verifier.afterActivation(makeAddr('riskSteward'));

    address riskSteward = _activate();
    vm.expectRevert(
      abi.encodeWithSelector(
        AaveV4TempoVerification.UnexpectedUint.selector,
        'members of role 200',
        2,
        1
      )
    );
    _verifier.afterSafeRound1();
    _verifier.afterActivation(riskSteward);
  }

  function test_verifyDeployRun_revertsOnAnUnknownRun() public {
    vm.expectRevert(abi.encodeWithSelector(AaveV4VerifyTempo.UnknownDeployRun.selector, 5));
    _verifier.afterDeployRun(5);
  }

  function test_safeRound1FileIsTheGeneratedOne() public view {
    assertEq(
      vm.readFile(SAFE_ROUND_1_PATH),
      AaveV4TempoSafeBatch.round1Json(AaveV4TempoConfigInputs.readMarket())
    );
  }

  function test_safeRound1Calls() public view {
    AaveV4TempoSafeBatch.Call[] memory calls = AaveV4TempoSafeBatch.round1Calls(
      AaveV4TempoConfigInputs.readMarket()
    );
    bytes memory acceptOwnership = hex'79ba5097';

    assertEq(calls.length, 8, 'call count');
    _assertCall(
      calls[0],
      POOL_ADDRESSES_PROVIDER,
      abi.encodeWithSignature('setACLManager(address)', ACL_MANAGER)
    );
    _assertCall(
      calls[1],
      ACL_MANAGER,
      abi.encodeWithSignature('addRiskAdmin(address)', SECURITY_COUNCIL)
    );
    _assertCall(
      calls[2],
      ACL_MANAGER,
      abi.encodeWithSignature('grantRole(bytes32,address)', bytes32(0), SECURITY_COUNCIL_EXECUTOR)
    );
    _assertCall(calls[3], TREASURY_SPOKE, acceptOwnership);
    _assertCall(calls[4], SIGNATURE_GATEWAY, acceptOwnership);
    _assertCall(calls[5], GIVER_POSITION_MANAGER, acceptOwnership);
    _assertCall(calls[6], TAKER_POSITION_MANAGER, acceptOwnership);
    _assertCall(calls[7], CONFIG_POSITION_MANAGER, acceptOwnership);
  }

  /// @dev Supply, borrow, repay, withdraw and a liquidation on the Spoke once the Security Council has
  ///      activated the market, then a deposit and a withdrawal on the TokenizationSpoke once its Executor
  ///      has unhalted it.
  function test_activatedMarket_fullCycle() public {
    Flow memory flow = _newFlow('cycle');
    _steps(flow, RELINQUISH);
    _executeSafeRound1();

    address alice = makeAddr('alice');
    address bob = makeAddr('bob');
    address liquidator = makeAddr('liquidator');
    _fund({token: CBBTC, holder: CBBTC_HOLDER, to: alice, amount: 0.1e6});
    _fund({token: OUSD, holder: OUSD_HOLDER, to: bob, amount: 3_500e6});
    _fund({token: OUSD, holder: OUSD_HOLDER, to: liquidator, amount: 1_000e6});

    vm.startPrank(bob);
    IERC20(OUSD).approve(SPOKE, 3_500e6);
    vm.expectRevert(IHub.SpokeHalted.selector);
    ISpoke(SPOKE).supply({reserveId: OUSD_ID, amount: 3_500e6, onBehalfOf: bob});
    vm.stopPrank();

    _activate();

    vm.prank(bob);
    ISpoke(SPOKE).supply({reserveId: OUSD_ID, amount: 3_500e6, onBehalfOf: bob});
    assertEq(ISpoke(SPOKE).getUserSuppliedAssets(OUSD_ID, bob), 3_500e6, 'bob supply');

    vm.startPrank(alice);
    IERC20(CBBTC).approve(SPOKE, 0.1e6);
    ISpoke(SPOKE).supply({reserveId: CBBTC_ID, amount: 0.1e6, onBehalfOf: alice});
    ISpoke(SPOKE).setUsingAsCollateral({
      reserveId: CBBTC_ID,
      usingAsCollateral: true,
      onBehalfOf: alice
    });
    // cbBTC cannot be borrowed
    vm.expectRevert();
    ISpoke(SPOKE).borrow({reserveId: CBBTC_ID, amount: 1, onBehalfOf: alice});
    ISpoke(SPOKE).borrow({reserveId: OUSD_ID, amount: 3_000e6, onBehalfOf: alice});
    assertEq(IERC20(OUSD).balanceOf(alice), 3_000e6, 'alice borrowed');
    assertGt(ISpoke(SPOKE).getUserAccountData(alice).healthFactor, 1e18, 'healthy');

    skip(1 days);
    IERC20(OUSD).approve(SPOKE, type(uint256).max);
    ISpoke(SPOKE).repay({reserveId: OUSD_ID, amount: 500e6, onBehalfOf: alice});
    ISpoke(SPOKE).withdraw({reserveId: CBBTC_ID, amount: 0.005e6, onBehalfOf: alice});
    vm.stopPrank();
    assertEq(IERC20(CBBTC).balanceOf(alice), 0.005e6, 'alice withdrew');
    uint256 debtBefore = ISpoke(SPOKE).getUserTotalDebt(OUSD_ID, alice);
    assertApproxEqAbs(debtBefore, 2_500e6, 1e6, 'alice debt');

    // 0.095 cbBTC at 30,000 USD and a 78% collateral factor backs 2,223 USD of debt
    vm.mockCall(CBBTC_FEED, abi.encodeCall(IPriceFeed.latestAnswer, ()), abi.encode(30_000e8));
    assertLt(ISpoke(SPOKE).getUserAccountData(alice).healthFactor, 1e18, 'liquidatable');
    vm.startPrank(liquidator);
    IERC20(OUSD).approve(SPOKE, 1_000e6);
    ISpoke(SPOKE).liquidationCall({
      collateralReserveId: CBBTC_ID,
      debtReserveId: OUSD_ID,
      user: alice,
      debtToCover: 1_000e6,
      receiveShares: false
    });
    vm.stopPrank();
    assertGt(IERC20(CBBTC).balanceOf(liquidator), 0, 'liquidator collateral');
    assertLt(ISpoke(SPOKE).getUserTotalDebt(OUSD_ID, alice), debtBefore, 'debt covered');
    vm.clearMockedCalls();

    vm.startPrank(alice);
    ISpoke(SPOKE).repay({reserveId: OUSD_ID, amount: type(uint256).max, onBehalfOf: alice});
    ISpoke(SPOKE).withdraw({reserveId: CBBTC_ID, amount: type(uint256).max, onBehalfOf: alice});
    vm.stopPrank();
    assertEq(ISpoke(SPOKE).getUserTotalDebt(OUSD_ID, alice), 0, 'alice repaid');
    assertEq(ISpoke(SPOKE).getUserSuppliedAssets(CBBTC_ID, alice), 0, 'alice collateral');

    vm.prank(bob);
    ISpoke(SPOKE).withdraw({reserveId: OUSD_ID, amount: type(uint256).max, onBehalfOf: bob});
    assertGt(IERC20(OUSD).balanceOf(bob), 3_500e6, 'bob earned interest');

    address carol = makeAddr('carol');
    _fund({token: OUSD, holder: OUSD_HOLDER, to: carol, amount: 100e6});
    vm.startPrank(carol);
    IERC20(OUSD).approve(OUSD_TOKENIZATION_SPOKE, 100e6);
    vm.expectRevert(IHub.SpokeHalted.selector);
    ITokenizationSpoke(OUSD_TOKENIZATION_SPOKE).deposit(100e6, carol);
    vm.stopPrank();

    _enableTokenizationSpoke();
    assertFalse(IHub(HUB).getSpokeConfig(OUSD_ID, OUSD_TOKENIZATION_SPOKE).halted, 'enabled');

    vm.startPrank(carol);
    uint256 shares = ITokenizationSpoke(OUSD_TOKENIZATION_SPOKE).deposit(100e6, carol);
    assertEq(ITokenizationSpoke(OUSD_TOKENIZATION_SPOKE).balanceOf(carol), shares, 'carol shares');
    ITokenizationSpoke(OUSD_TOKENIZATION_SPOKE).withdraw({
      assets: 40e6,
      receiver: carol,
      owner: carol
    });
    ITokenizationSpoke(OUSD_TOKENIZATION_SPOKE).redeem({
      shares: ITokenizationSpoke(OUSD_TOKENIZATION_SPOKE).balanceOf(carol),
      receiver: carol,
      owner: carol
    });
    vm.stopPrank();
    assertApproxEqAbs(IERC20(OUSD).balanceOf(carol), 100e6, 2, 'carol withdrew');
  }

  /// @dev `deal` cannot write a TIP-20 balance, so tokens come from an account that holds them.
  function _fund(address token, address holder, address to, uint256 amount) internal {
    vm.prank(holder);
    assertTrue(IERC20(token).transfer(to, amount), 'funding');
  }

  function _assertExpectedBroadcasts(Broadcast[] memory broadcasts, uint8 step) internal pure {
    address factory = Create2Utils.CREATE2_FACTORY;
    address[] memory targets;
    if (step == CONFIG_ENGINE) {
      targets = new address[](6);
      for (uint256 i; i < targets.length; ++i) {
        targets[i] = factory;
      }
    } else if (step == CONFIGURE_RUN_1) {
      targets = new address[](5);
      targets[0] = ACCESS_MANAGER;
      targets[1] = GIVER_POSITION_MANAGER;
      targets[2] = TAKER_POSITION_MANAGER;
      targets[3] = CONFIG_POSITION_MANAGER;
      targets[4] = SIGNATURE_GATEWAY;
    } else if (step == CONFIGURE_RUN_2) {
      // a zero target stands for a contract creation
      targets = new address[](2);
      targets[1] = ACCESS_MANAGER;
    } else if (step == RELINQUISH) {
      targets = new address[](10);
      targets[0] = TREASURY_SPOKE_PROXY_ADMIN;
      targets[1] = HUB_PROXY_ADMIN;
      targets[2] = SPOKE_PROXY_ADMIN;
      targets[3] = OUSD_TOKENIZATION_SPOKE_PROXY_ADMIN;
      targets[4] = TREASURY_SPOKE;
      targets[5] = SIGNATURE_GATEWAY;
      targets[6] = GIVER_POSITION_MANAGER;
      targets[7] = TAKER_POSITION_MANAGER;
      targets[8] = CONFIG_POSITION_MANAGER;
      targets[9] = ACCESS_MANAGER;
    } else {
      // the deploy runs are listed in AaveV4TempoPhasedDeployTest
      return;
    }

    assertEq(broadcasts.length, targets.length, 'transaction count');
    for (uint256 i; i < targets.length; ++i) {
      assertEq(broadcasts[i].isCreate, targets[i] == address(0), 'creation');
      if (!broadcasts[i].isCreate) {
        assertEq(broadcasts[i].target, targets[i], 'target');
      }
    }
  }

  function _assertCall(
    AaveV4TempoSafeBatch.Call memory call,
    address to,
    bytes memory data
  ) internal pure {
    assertEq(call.to, to, 'to');
    assertEq(call.data, data, 'data');
  }

  function _assertConfigEngine() internal view {
    _assertCodeHash(
      0x17a200Af33bb06511b1F89709659E1807BD13957,
      0x486550d8540a6b9bbeae23ac3283181b4d82b300846ed32085427ef78b80163c
    );
    _assertCodeHash(
      0x92a70cf5ca317952faF5668bAe525375acAf929e,
      0xe5f098ae12d5f3c864f6d3372d9f2b855d3560793313735eb16396ea1b05e1de
    );
    _assertCodeHash(
      0x0Ef779E001e051213a9F1588e7Dc718107B5a473,
      0x6a1ab74812e492239457b7cc851f99eeafb5d887d272a9ffb523acb45ce4faa2
    );
    _assertCodeHash(
      0x4Be21eBEe6eFC3e9d81F52f04023A9E40b2A01a6,
      0x77e87795618c1bd87341cda55e2705e9d892cd44ca37c12b47354d5692cb890d
    );
    _assertCodeHash(
      0x9b11C37b8c8B7f4E74ccfA0EaE48681d773D4361,
      0xb86ebb2e33a7d7a36d1754df334cf8f7b7459930301d3d7b31293fb57b11c40f
    );
    _assertCodeHash(
      0xa5bAe1756fd1b621351263B50Ab8008Aed87b7F8,
      0x4eaedc4c3594ae3d97ca83b0b6eb68753bc70b1efb621a5841d97f5ed59f54bb
    );
  }

  function _assertCodeHash(address target, bytes32 codeHash) internal view {
    assertEq(target.codehash, codeHash, vm.toString(target));
  }

  function _assertWiring() internal view {
    IAccessManagerEnumerable accessManager = IAccessManagerEnumerable(ACCESS_MANAGER);
    _assertRoleTarget(101, HUB, 5, IHub.addAsset.selector);
    _assertRoleTarget(101, HUB, 5, IHub.updateSpokeConfig.selector);
    _assertRoleTarget(102, HUB, 1, IHub.mintFeeShares.selector);
    _assertRoleTarget(103, HUB, 1, IHub.eliminateDeficit.selector);
    _assertRoleTarget(200, HUB_CONFIGURATOR, 22, IHubConfigurator.addAsset.selector);
    _assertRoleTarget(200, HUB_CONFIGURATOR, 22, IHubConfigurator.updateSpokeHalted.selector);
    _assertRoleTarget(301, SPOKE, 7, ISpoke.addReserve.selector);
    _assertRoleTarget(302, SPOKE, 2, ISpoke.updateUserRiskPremium.selector);
    _assertRoleTarget(400, SPOKE_CONFIGURATOR, 24, bytes4(keccak256('pauseAllReserves(address)')));
    assertEq(accessManager.getRoleTargetCount(100), 0, 'role 100 targets');
    assertEq(accessManager.getRoleTargetCount(300), 0, 'role 300 targets');

    _assertProxy({
      proxy: HUB,
      implementation: 0xA16af31Fc66e7Ef1E9a9FA907153793315cf766d,
      proxyAdmin: HUB_PROXY_ADMIN
    });
    _assertProxy({
      proxy: SPOKE,
      implementation: 0x3647E3E7d1c4FDB93a0605D19AaF2496d3445409,
      proxyAdmin: SPOKE_PROXY_ADMIN
    });
    _assertProxy({
      proxy: TREASURY_SPOKE,
      implementation: 0xb47C6cdc55C467FA8559Bb8e33cE8183922bDAd1,
      proxyAdmin: TREASURY_SPOKE_PROXY_ADMIN
    });
    _assertProxy({
      proxy: OUSD_TOKENIZATION_SPOKE,
      implementation: OUSD_TOKENIZATION_SPOKE_IMPLEMENTATION,
      proxyAdmin: OUSD_TOKENIZATION_SPOKE_PROXY_ADMIN
    });

    assertEq(ISpoke(SPOKE).ORACLE(), AAVE_ORACLE, 'oracle');
    assertEq(IAaveOracle(AAVE_ORACLE).spoke(), SPOKE, 'oracle spoke');
    assertEq(IAaveOracle(AAVE_ORACLE).decimals(), 8, 'oracle decimals');
    assertEq(ISpoke(SPOKE).MAX_USER_RESERVES_LIMIT(), 65535, 'max user reserves');
  }

  function _assertRoleTarget(
    uint64 role,
    address target,
    uint256 selectorCount,
    bytes4 selector
  ) internal view {
    IAccessManagerEnumerable accessManager = IAccessManagerEnumerable(ACCESS_MANAGER);
    assertEq(accessManager.getRoleTargetCount(role), 1, 'target count');
    assertEq(accessManager.getRoleTarget(role, 0), target, 'target');
    assertEq(accessManager.getRoleTargetSelectorCount(role, target), selectorCount, 'selectors');
    assertEq(accessManager.getTargetFunctionRole(target, selector), role, 'selector role');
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

  /// @dev The "End-state ownership and roles" table of the spec. The activation payload adds the risk steward.
  function _assertRoles(address riskSteward) internal view {
    bool activated = riskSteward != address(0);
    _assertRoleMembers(0, _list(SECURITY_COUNCIL, SECURITY_COUNCIL_EXECUTOR));
    _assertRoleMembers(100, new address[](0));
    _assertRoleMembers(101, _list(HUB_CONFIGURATOR, SECURITY_COUNCIL));
    _assertRoleMembers(102, _list(SECURITY_COUNCIL));
    _assertRoleMembers(103, _list(SECURITY_COUNCIL));
    _assertRoleMembers(
      200,
      activated ? _list(SECURITY_COUNCIL_EXECUTOR, riskSteward) : _list(SECURITY_COUNCIL_EXECUTOR)
    );
    _assertRoleMembers(300, new address[](0));
    _assertRoleMembers(301, _list(SPOKE_CONFIGURATOR, SECURITY_COUNCIL));
    _assertRoleMembers(302, _list(SECURITY_COUNCIL));
    _assertRoleMembers(
      400,
      activated
        ? _list(SECURITY_COUNCIL_EXECUTOR, SECURITY_COUNCIL, riskSteward)
        : _list(SECURITY_COUNCIL_EXECUTOR, SECURITY_COUNCIL)
    );
  }

  function _assertRoleMembers(uint64 role, address[] memory members) internal view {
    IAccessManagerEnumerable accessManager = IAccessManagerEnumerable(ACCESS_MANAGER);
    string memory name = string.concat('role ', vm.toString(uint256(role)));
    assertEq(accessManager.getRoleMemberCount(role), members.length, name);
    for (uint256 i; i < members.length; ++i) {
      (bool isMember, uint32 executionDelay) = accessManager.hasRole(role, members[i]);
      assertTrue(isMember, name);
      assertEq(executionDelay, 0, name);
    }
  }

  function _assertDeployerHoldsNoRole() internal view {
    uint64[10] memory roles = [uint64(0), 100, 101, 102, 103, 200, 300, 301, 302, 400];
    for (uint256 i; i < roles.length; ++i) {
      (bool isMember, ) = IAccessManagerEnumerable(ACCESS_MANAGER).hasRole(roles[i], DEPLOYER);
      assertFalse(isMember, vm.toString(uint256(roles[i])));
    }
  }

  function _assertOwnedBy(
    address proxyAdminOwner,
    address owner,
    address pendingOwner
  ) internal view {
    address[4] memory proxyAdmins = [
      HUB_PROXY_ADMIN,
      SPOKE_PROXY_ADMIN,
      TREASURY_SPOKE_PROXY_ADMIN,
      OUSD_TOKENIZATION_SPOKE_PROXY_ADMIN
    ];
    for (uint256 i; i < proxyAdmins.length; ++i) {
      assertEq(Ownable(proxyAdmins[i]).owner(), proxyAdminOwner, 'ProxyAdmin owner');
    }

    address[5] memory ownables = [
      TREASURY_SPOKE,
      SIGNATURE_GATEWAY,
      GIVER_POSITION_MANAGER,
      TAKER_POSITION_MANAGER,
      CONFIG_POSITION_MANAGER
    ];
    for (uint256 i; i < ownables.length; ++i) {
      assertEq(Ownable2Step(ownables[i]).owner(), owner, 'owner');
      assertEq(Ownable2Step(ownables[i]).pendingOwner(), pendingOwner, 'pending owner');
    }
  }

  function _assertAcl(address riskSteward) internal view {
    assertEq(
      IPoolAddressesProvider(POOL_ADDRESSES_PROVIDER).getACLManager(),
      ACL_MANAGER,
      'ACL manager'
    );
    assertTrue(IACLManager(ACL_MANAGER).hasRole(bytes32(0), SECURITY_COUNCIL), 'DEFAULT_ADMIN');
    assertTrue(
      IACLManager(ACL_MANAGER).hasRole(bytes32(0), SECURITY_COUNCIL_EXECUTOR),
      'DEFAULT_ADMIN executor'
    );
    assertTrue(
      IACLManager(ACL_MANAGER).hasRole(keccak256('RISK_ADMIN'), SECURITY_COUNCIL),
      'RISK_ADMIN'
    );
    assertFalse(IACLManager(ACL_MANAGER).hasRole(bytes32(0), DEPLOYER), 'deployer DEFAULT_ADMIN');
    if (riskSteward != address(0)) {
      assertTrue(
        IACLManager(ACL_MANAGER).hasRole(keccak256('RISK_ADMIN'), riskSteward),
        'RISK_ADMIN steward'
      );
      assertEq(Ownable(riskSteward).owner(), SECURITY_COUNCIL_EXECUTOR, 'steward owner');
    }
  }

  /// @dev The "Parameters" tables of the spec, percentages in the units the contracts store. `halted` is the
  ///      flag of every pair but the OUSD TokenizationSpoke one, which the activation leaves halted.
  function _assertParameters(bool halted) internal view {
    ISpoke.LiquidationConfig memory liquidationConfig = ISpoke(SPOKE).getLiquidationConfig();
    assertEq(liquidationConfig.targetHealthFactor, 1.24e18, 'target health factor');
    assertEq(liquidationConfig.healthFactorForMaxBonus, 0.9e18, 'health factor for max bonus');
    assertEq(liquidationConfig.liquidationBonusFactor, 9000, 'liquidation bonus factor');

    address[4] memory managers = [
      GIVER_POSITION_MANAGER,
      TAKER_POSITION_MANAGER,
      CONFIG_POSITION_MANAGER,
      SIGNATURE_GATEWAY
    ];
    for (uint256 i; i < managers.length; ++i) {
      assertTrue(ISpoke(SPOKE).isPositionManagerActive(managers[i]), 'manager active');
      assertTrue(IPositionManagerBase(managers[i]).isSpokeRegistered(SPOKE), 'spoke registered');
    }

    assertEq(IHub(HUB).getAssetCount(), 2, 'asset count');
    assertEq(ISpoke(SPOKE).getReserveCount(), 2, 'reserve count');

    _assertHubAsset({
      assetId: CBBTC_ID,
      underlying: CBBTC,
      symbol: 'cbBTC',
      liquidityFee: 0,
      rate: IAssetInterestRateStrategy.InterestRateData({
        optimalUsageRatio: 9900,
        baseDrawnRate: 0,
        rateGrowthBeforeOptimal: 0,
        rateGrowthAfterOptimal: 0
      })
    });
    _assertHubAsset({
      assetId: OUSD_ID,
      underlying: OUSD,
      symbol: 'OUSD',
      liquidityFee: 1000,
      rate: IAssetInterestRateStrategy.InterestRateData({
        optimalUsageRatio: 9000,
        baseDrawnRate: 0,
        rateGrowthBeforeOptimal: 450,
        rateGrowthAfterOptimal: 2000
      })
    });

    assertEq(IHub(HUB).getSpokeCount(CBBTC_ID), 2, 'cbBTC spokes');
    assertEq(IHub(HUB).getSpokeCount(OUSD_ID), 3, 'OUSD spokes');
    uint40 maxCap = type(uint40).max;
    _assertSpoke({
      assetId: CBBTC_ID,
      spoke: SPOKE,
      caps: SpokeCaps({addCap: 250, drawCap: 0, riskPremiumThreshold: 0}),
      halted: halted
    });
    _assertSpoke({
      assetId: CBBTC_ID,
      spoke: TREASURY_SPOKE,
      caps: SpokeCaps({addCap: maxCap, drawCap: 0, riskPremiumThreshold: 0}),
      halted: halted
    });
    _assertSpoke({
      assetId: OUSD_ID,
      spoke: SPOKE,
      caps: SpokeCaps({addCap: 25_000_000, drawCap: 22_500_000, riskPremiumThreshold: 110000}),
      halted: halted
    });
    _assertSpoke({
      assetId: OUSD_ID,
      spoke: OUSD_TOKENIZATION_SPOKE,
      caps: SpokeCaps({addCap: 2_500_000, drawCap: 0, riskPremiumThreshold: 0}),
      halted: true
    });
    _assertSpoke({
      assetId: OUSD_ID,
      spoke: TREASURY_SPOKE,
      caps: SpokeCaps({addCap: maxCap, drawCap: 0, riskPremiumThreshold: 0}),
      halted: halted
    });

    _assertReserve({
      reserveId: CBBTC_ID,
      underlying: CBBTC,
      priceSource: CBBTC_FEED,
      borrowable: false,
      dynamicConfig: ISpoke.DynamicReserveConfig({
        collateralFactor: 7800,
        maxLiquidationBonus: 10777,
        liquidationFee: 1000
      })
    });
    _assertReserve({
      reserveId: OUSD_ID,
      underlying: OUSD,
      priceSource: ONE_USD_ADAPTER,
      borrowable: true,
      dynamicConfig: ISpoke.DynamicReserveConfig({
        collateralFactor: 0,
        maxLiquidationBonus: 10000,
        liquidationFee: 0
      })
    });
    assertEq(IPriceFeed(CBBTC_FEED).decimals(), 8, 'cbBTC feed decimals');
    assertEq(IPriceFeed(ONE_USD_ADAPTER).decimals(), 8, 'OUSD feed decimals');
    assertEq(IPriceFeed(ONE_USD_ADAPTER).latestAnswer(), 1e8, 'OUSD price');

    ITokenizationSpoke tokenizationSpoke = ITokenizationSpoke(OUSD_TOKENIZATION_SPOKE);
    assertEq(tokenizationSpoke.name(), 'Wrapped Aave Core OUSD', 'share name');
    assertEq(tokenizationSpoke.symbol(), 'waCoreOUSD', 'share symbol');
    assertEq(tokenizationSpoke.decimals(), 6, 'share decimals');
    assertEq(tokenizationSpoke.asset(), OUSD, 'share asset');
    assertEq(tokenizationSpoke.hub(), HUB, 'share hub');
    assertEq(tokenizationSpoke.assetId(), OUSD_ID, 'share asset id');
  }

  function _assertHubAsset(
    uint256 assetId,
    address underlying,
    string memory symbol,
    uint16 liquidityFee,
    IAssetInterestRateStrategy.InterestRateData memory rate
  ) internal view {
    assertEq(IERC20Metadata(underlying).symbol(), symbol, 'symbol');
    assertEq(IERC20Metadata(underlying).decimals(), 6, symbol);
    assertEq(IHub(HUB).getAssetId(underlying), assetId, symbol);
    (address listed, uint8 decimals) = IHub(HUB).getAssetUnderlyingAndDecimals(assetId);
    assertEq(listed, underlying, symbol);
    assertEq(decimals, 6, symbol);

    IHub.AssetConfig memory config = IHub(HUB).getAssetConfig(assetId);
    assertEq(config.feeReceiver, TREASURY_SPOKE, symbol);
    assertEq(config.liquidityFee, liquidityFee, symbol);
    assertEq(config.irStrategy, IR_STRATEGY, symbol);
    assertEq(config.reinvestmentController, address(0), symbol);

    assertEq(
      abi.encode(IAssetInterestRateStrategy(IR_STRATEGY).getInterestRateData(assetId)),
      abi.encode(rate),
      symbol
    );
  }

  function _assertSpoke(
    uint256 assetId,
    address spoke,
    SpokeCaps memory caps,
    bool halted
  ) internal view {
    IHub.SpokeConfig memory config = IHub(HUB).getSpokeConfig(assetId, spoke);
    assertEq(config.addCap, caps.addCap, 'add cap');
    assertEq(config.drawCap, caps.drawCap, 'draw cap');
    assertEq(config.riskPremiumThreshold, caps.riskPremiumThreshold, 'risk premium threshold');
    assertTrue(config.active, 'active');
    assertEq(config.halted, halted, 'halted');
  }

  function _assertReserve(
    uint256 reserveId,
    address underlying,
    address priceSource,
    bool borrowable,
    ISpoke.DynamicReserveConfig memory dynamicConfig
  ) internal view {
    assertEq(ISpoke(SPOKE).getReserveId(HUB, reserveId), reserveId, 'reserve id');
    ISpoke.Reserve memory reserve = ISpoke(SPOKE).getReserve(reserveId);
    assertEq(reserve.underlying, underlying, 'reserve underlying');
    assertEq(address(reserve.hub), HUB, 'reserve hub');
    assertEq(reserve.assetId, reserveId, 'reserve asset id');
    assertEq(reserve.decimals, 6, 'reserve decimals');
    assertEq(reserve.dynamicConfigKey, 0, 'dynamic config key');

    ISpoke.ReserveConfig memory config = ISpoke(SPOKE).getReserveConfig(reserveId);
    assertEq(config.collateralRisk, 0, 'collateral risk');
    assertFalse(config.paused, 'paused');
    assertFalse(config.frozen, 'frozen');
    assertEq(config.borrowable, borrowable, 'borrowable');
    assertTrue(config.receiveSharesEnabled, 'receive shares');

    assertEq(
      abi.encode(ISpoke(SPOKE).getDynamicReserveConfig(reserveId, 0)),
      abi.encode(dynamicConfig),
      'dynamic config'
    );
    assertEq(IAaveOracle(AAVE_ORACLE).getReserveSource(reserveId), priceSource, 'price source');
  }

  function _list(address a) internal pure returns (address[] memory list) {
    list = new address[](1);
    list[0] = a;
  }

  function _list(address a, address b) internal pure returns (address[] memory list) {
    list = new address[](2);
    (list[0], list[1]) = (a, b);
  }

  function _list(address a, address b, address c) internal pure returns (address[] memory list) {
    list = new address[](3);
    (list[0], list[1], list[2]) = (a, b, c);
  }
}

/// @title AaveV4TempoMarketFlowGuardsTest
/// @author Aave Labs
/// @notice The checks every run makes before anything else, run as forge's default sender.
/// forge-config: default.networks.network = "tempo"
contract AaveV4TempoMarketFlowGuardsTest is AaveV4TempoMarketFlowBase {
  function test_configEngine_revertsForAnyOtherBroadcaster() public {
    Flow memory flow = _newFlow('engine-broadcaster');
    _expectUnexpectedBroadcaster();
    flow.configEngine.run();
  }

  function test_configureRun1_revertsForAnyOtherBroadcaster() public {
    Flow memory flow = _newFlow('configure-run1-broadcaster');
    _expectUnexpectedBroadcaster();
    flow.configure.run1();
  }

  function test_configureRun2_revertsForAnyOtherBroadcaster() public {
    Flow memory flow = _newFlow('configure-run2-broadcaster');
    _expectUnexpectedBroadcaster();
    flow.configure.run2();
  }

  function test_relinquish_revertsForAnyOtherBroadcaster() public {
    Flow memory flow = _newFlow('relinquish-broadcaster');
    _expectUnexpectedBroadcaster();
    flow.relinquish.run();
  }

  function test_everyRun_revertsOnAnotherChain() public {
    Flow memory flow = _newFlow('flow-chain-id');
    vm.chainId(1);
    bytes memory unexpectedChainId = abi.encodeWithSelector(
      AaveV4TempoRunBase.UnexpectedChainId.selector,
      1
    );

    vm.expectRevert(unexpectedChainId);
    flow.configEngine.run();
    vm.expectRevert(unexpectedChainId);
    flow.configure.run1();
    vm.expectRevert(unexpectedChainId);
    flow.configure.run2();
    vm.expectRevert(unexpectedChainId);
    flow.relinquish.run();
  }

  function _expectUnexpectedBroadcaster() internal {
    vm.expectRevert(
      abi.encodeWithSelector(
        AaveV4TempoRunBase.UnexpectedBroadcaster.selector,
        DEFAULT_SENDER,
        DEPLOYER
      )
    );
  }
}
