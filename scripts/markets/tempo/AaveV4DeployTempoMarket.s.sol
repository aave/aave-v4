// SPDX-License-Identifier: LicenseRef-BUSL
pragma solidity ^0.8.0;

import {console2 as console} from 'forge-std/console2.sol';
import {VmSafe} from 'forge-std/Vm.sol';
import {AaveV4DeployBatchBaseScript} from 'scripts/deploy/AaveV4DeployBatchBase.s.sol';
import {AaveV4TempoAddresses} from 'scripts/markets/tempo/libraries/AaveV4TempoAddresses.sol';
import {AaveV4TempoConfigInputs} from 'scripts/markets/tempo/libraries/AaveV4TempoConfigInputs.sol';
import {AaveV4TempoDeployReport} from 'scripts/markets/tempo/libraries/AaveV4TempoDeployReport.sol';
import {AaveV4TempoLiquidationLogic} from 'scripts/markets/tempo/libraries/AaveV4TempoLiquidationLogic.sol';
import {ERC1967Utils} from 'src/dependencies/openzeppelin/ERC1967Utils.sol';
import {BatchReports} from 'src/deployments/libraries/BatchReports.sol';
import {AaveV4DeployBase} from 'src/deployments/orchestration/AaveV4DeployBase.sol';
import {AaveV4HubImplementationDeployProcedure} from 'src/deployments/procedures/deploy/hub/AaveV4HubImplementationDeployProcedure.sol';
import {AaveV4SpokeImplementationDeployProcedure} from 'src/deployments/procedures/deploy/spoke/AaveV4SpokeImplementationDeployProcedure.sol';
import {AaveV4AccessManagerRolesProcedure} from 'src/deployments/procedures/roles/AaveV4AccessManagerRolesProcedure.sol';
import {AaveV4HubConfiguratorRolesProcedure} from 'src/deployments/procedures/roles/AaveV4HubConfiguratorRolesProcedure.sol';
import {AaveV4HubRolesProcedure} from 'src/deployments/procedures/roles/AaveV4HubRolesProcedure.sol';
import {AaveV4SpokeConfiguratorRolesProcedure} from 'src/deployments/procedures/roles/AaveV4SpokeConfiguratorRolesProcedure.sol';
import {AaveV4SpokeRolesProcedure} from 'src/deployments/procedures/roles/AaveV4SpokeRolesProcedure.sol';
import {MetadataLogger} from 'src/deployments/utils/MetadataLogger.sol';
import {BytecodeHelper} from 'src/deployments/utils/libraries/BytecodeHelper.sol';
import {DeployConstants} from 'src/deployments/utils/libraries/DeployConstants.sol';
import {InputUtils} from 'src/deployments/utils/libraries/InputUtils.sol';
import {IAaveOracle} from 'src/spoke/interfaces/IAaveOracle.sol';

/// @title AaveV4DeployTempoMarket
/// @author Aave Labs
/// @notice Tempo deploy script (chain id 4217), split in four runs: `run1()` to `run4()`, in order. Deploy inputs
///         are read from scripts/markets/tempo/config/deploy.json.
/// @dev On Tempo forge takes each gas limit from `eth_estimateGas` against the live chain, so a transaction that
///      reaches code created earlier in the same run is estimated against an empty address. No run has one:
///      everything a run calls into was created by a run before it.
contract AaveV4DeployTempoMarket is AaveV4DeployBatchBaseScript {
  string internal constant DEPLOY_CONFIG_PATH = AaveV4TempoConfigInputs.DEPLOY_CONFIG_PATH;

  error SingleRunUnsupported();
  error UnexpectedBroadcaster(address broadcaster, address expected);
  error UnsupportedDeployInputs(string field);
  error OwnerMustBeDeployer(string field);
  error MissingContract(string name, address expected);
  error AlreadyDeployed(string name, address deployed);
  error UnexpectedAddress(string name, address deployed, address predicted);
  error AaveOracleSpokeAlreadySet(address aaveOracle, address spoke);

  struct Context {
    address deployer;
    InputUtils.FullDeployInputs inputs;
    AaveV4TempoAddresses.Salts salts;
    AaveV4TempoAddresses.Addresses predicted;
    bytes hubBytecode;
    bytes spokeBytecode;
    MetadataLogger logger;
  }

  constructor() AaveV4DeployBatchBaseScript('tempo') {}

  function run() external pure override {
    revert SingleRunUnsupported();
  }

  /// @notice Prints the address of every contract the four runs create.
  function predict() external view {
    string memory json = vm.readFile(DEPLOY_CONFIG_PATH);
    address deployer = vm.parseJsonAddress(json, '.deployer');
    InputUtils.FullDeployInputs memory inputs = _getDeployInputs();
    _requireSupportedInputs(inputs, deployer);

    bytes memory spokeBytecode = BytecodeHelper.getSpokeBytecode();
    AaveV4TempoLiquidationLogic.requireLinked(
      spokeBytecode,
      vm.parseJsonAddress(json, '.liquidationLogic')
    );

    AaveV4TempoAddresses.Entry[] memory entries = AaveV4TempoAddresses.entries(
      AaveV4TempoAddresses.predict({
        deployer: deployer,
        inputs: inputs,
        hubBytecode: BytecodeHelper.getHubBytecode(),
        spokeBytecode: spokeBytecode
      }),
      inputs
    );

    console.log('deployer: %s', deployer);
    console.log('salt: %s', vm.toString(inputs.salt));
    for (uint256 i; i < entries.length; ++i) {
      console.log(
        string.concat(
          entries[i].name,
          ': ',
          vm.toString(entries[i].addr),
          ' (run ',
          vm.toString(uint256(entries[i].run)),
          entries[i].addr.code.length > 0 ? ', deployed)' : ', not deployed)'
        )
      );
    }
  }

  function run1() external {
    Context memory ctx = _startRun({
      runId: 1,
      contents: 'AccessManager, configurators, TreasurySpoke, Hub implementation, AaveOracle, SignatureGateway, position managers'
    });
    AaveV4TempoAddresses.Run1 memory predicted = ctx.predicted.run1;
    bytes32 salt = ctx.salts.root;

    _requirePredicted({
      ctx: ctx,
      name: 'AccessManager',
      deployed: AaveV4DeployBase
        .deployAuthorityBatch({admin: ctx.deployer, salt: salt})
        .accessManager,
      predicted: predicted.accessManager
    });
    _requirePredicted({
      ctx: ctx,
      name: 'HubConfigurator',
      deployed: AaveV4DeployBase
        .deployHubConfiguratorBatch({authority: predicted.accessManager, salt: salt})
        .hubConfigurator,
      predicted: predicted.hubConfigurator
    });
    _requirePredicted({
      ctx: ctx,
      name: 'SpokeConfigurator',
      deployed: AaveV4DeployBase
        .deploySpokeConfiguratorBatch({authority: predicted.accessManager, salt: salt})
        .spokeConfigurator,
      predicted: predicted.spokeConfigurator
    });

    address treasurySpoke = AaveV4DeployBase
      .deployTreasurySpokeBatch({owner: ctx.inputs.treasurySpokeOwner, salt: salt})
      .treasurySpoke;
    _requirePredicted({
      ctx: ctx,
      name: 'TreasurySpoke',
      deployed: treasurySpoke,
      predicted: predicted.treasurySpoke
    });
    _requirePredicted({
      ctx: ctx,
      name: 'TreasurySpoke implementation',
      deployed: _proxySlot(treasurySpoke, ERC1967Utils.IMPLEMENTATION_SLOT),
      predicted: predicted.treasurySpokeImplementation
    });
    _requirePredicted({
      ctx: ctx,
      name: 'TreasurySpoke ProxyAdmin',
      deployed: _proxySlot(treasurySpoke, ERC1967Utils.ADMIN_SLOT),
      predicted: predicted.treasurySpokeProxyAdmin
    });

    _requirePredicted({
      ctx: ctx,
      name: 'Hub implementation',
      deployed: AaveV4HubImplementationDeployProcedure.deployHubImplementation({
        hubBytecode: ctx.hubBytecode,
        salt: ctx.salts.hub
      }),
      predicted: predicted.hubImplementation
    });

    (
      address aaveOracleBatch,
      BatchReports.AaveOracleBatchReport memory aaveOracleReport
    ) = AaveV4DeployBase.deployAaveOracleBatch({
        owner: ctx.deployer,
        oracleDecimals: DeployConstants.ORACLE_DECIMALS,
        salt: ctx.salts.spoke
      });
    _requirePredicted({
      ctx: ctx,
      name: 'AaveOracleBatch',
      deployed: aaveOracleBatch,
      predicted: predicted.aaveOracleBatch
    });
    _requirePredicted({
      ctx: ctx,
      name: 'AaveOracle',
      deployed: aaveOracleReport.aaveOracle,
      predicted: predicted.aaveOracle
    });

    _requirePredicted({
      ctx: ctx,
      name: 'SignatureGateway',
      deployed: AaveV4DeployBase
        .deployGatewaysBatch({
          owner: ctx.inputs.gatewayOwner,
          nativeWrapper: ctx.inputs.nativeWrapper,
          deployNativeTokenGateway: ctx.inputs.deployNativeTokenGateway,
          deploySignatureGateway: ctx.inputs.deploySignatureGateway,
          salt: salt
        })
        .signatureGateway,
      predicted: predicted.signatureGateway
    });

    BatchReports.GiverTakerPositionManagerBatchReport memory giverTakerReport = AaveV4DeployBase
      .deployGiverTakerPositionManagerBatch({owner: ctx.inputs.positionManagerOwner, salt: salt});
    _requirePredicted({
      ctx: ctx,
      name: 'GiverPositionManager',
      deployed: giverTakerReport.giverPositionManager,
      predicted: predicted.giverPositionManager
    });
    _requirePredicted({
      ctx: ctx,
      name: 'TakerPositionManager',
      deployed: giverTakerReport.takerPositionManager,
      predicted: predicted.takerPositionManager
    });
    _requirePredicted({
      ctx: ctx,
      name: 'ConfigPositionManager',
      deployed: AaveV4DeployBase
        .deployConfigPositionManagerBatch({owner: ctx.inputs.positionManagerOwner, salt: salt})
        .configPositionManager,
      predicted: predicted.configPositionManager
    });

    _finishRun(ctx, 1);
  }

  function run2() external {
    Context memory ctx = _startRun({
      runId: 2,
      contents: 'role labels, configurator selector roles, Hub proxy and interest rate strategy, Spoke implementation'
    });
    AaveV4TempoAddresses.Run1 memory run1Addresses = ctx.predicted.run1;
    AaveV4TempoAddresses.Run2 memory predicted = ctx.predicted.run2;

    ctx.logger.logHeader1('labeling roles');
    AaveV4AccessManagerRolesProcedure.labelAllRoles(run1Addresses.accessManager);

    ctx.logger.logHeader1('setting HubConfigurator roles');
    AaveV4HubConfiguratorRolesProcedure.setupHubConfiguratorAllRoles({
      accessManager: run1Addresses.accessManager,
      hubConfigurator: run1Addresses.hubConfigurator
    });

    ctx.logger.logHeader1('setting SpokeConfigurator roles');
    AaveV4SpokeConfiguratorRolesProcedure.setupSpokeConfiguratorAllRoles({
      accessManager: run1Addresses.accessManager,
      spokeConfigurator: run1Addresses.spokeConfigurator
    });

    BatchReports.HubProxyBatchReport memory hubReport = AaveV4DeployBase.deployHubProxyBatch({
      proxyAdminOwner: ctx.inputs.proxyAdminOwner,
      authority: run1Addresses.accessManager,
      hubImplementation: run1Addresses.hubImplementation,
      hubInitCodeHash: AaveV4HubImplementationDeployProcedure.getHubInstanceInitCodeHash(
        ctx.hubBytecode
      ),
      salt: ctx.salts.hub
    });
    _requirePredicted({
      ctx: ctx,
      name: 'Hub',
      deployed: hubReport.hubProxy,
      predicted: predicted.hub
    });
    _requirePredicted({
      ctx: ctx,
      name: 'Hub ProxyAdmin',
      deployed: _proxySlot(hubReport.hubProxy, ERC1967Utils.ADMIN_SLOT),
      predicted: predicted.hubProxyAdmin
    });
    _requirePredicted({
      ctx: ctx,
      name: 'AssetInterestRateStrategy',
      deployed: hubReport.irStrategy,
      predicted: predicted.irStrategy
    });

    _requirePredicted({
      ctx: ctx,
      name: 'Spoke implementation',
      deployed: AaveV4SpokeImplementationDeployProcedure.deploySpokeImplementation({
        oracle: run1Addresses.aaveOracle,
        spokeBytecode: ctx.spokeBytecode,
        maxUserReservesLimit: AaveV4TempoAddresses.maxUserReservesLimit(ctx.inputs),
        salt: ctx.salts.spoke
      }),
      predicted: predicted.spokeImplementation
    });

    _finishRun(ctx, 2);
  }

  function run3() external {
    Context memory ctx = _startRun({runId: 3, contents: 'Hub selector roles, Spoke proxy'});
    AaveV4TempoAddresses.Addresses memory predicted = ctx.predicted;

    ctx.logger.logHeader1('setting Hub roles');
    AaveV4HubRolesProcedure.setupHubAllRoles({
      accessManager: predicted.run1.accessManager,
      hub: predicted.run2.hub
    });

    BatchReports.SpokeProxyBatchReport memory spokeReport = AaveV4DeployBase.deploySpokeProxyBatch({
      proxyAdminOwner: ctx.inputs.proxyAdminOwner,
      authority: predicted.run1.accessManager,
      spokeImplementation: predicted.run2.spokeImplementation,
      spokeInitCodeHash: AaveV4TempoAddresses.spokeInitCodeHash(
        predicted,
        ctx.inputs,
        ctx.spokeBytecode
      ),
      salt: ctx.salts.spoke
    });
    _requirePredicted({
      ctx: ctx,
      name: 'Spoke',
      deployed: spokeReport.spokeProxy,
      predicted: predicted.run3.spoke
    });
    _requirePredicted({
      ctx: ctx,
      name: 'Spoke ProxyAdmin',
      deployed: _proxySlot(spokeReport.spokeProxy, ERC1967Utils.ADMIN_SLOT),
      predicted: predicted.run3.spokeProxyAdmin
    });

    _finishRun(ctx, 3);
  }

  function run4() external {
    Context memory ctx = _startRun({
      runId: 4,
      contents: 'AaveOracle bound to the Spoke, Spoke selector roles'
    });
    AaveV4TempoAddresses.Addresses memory predicted = ctx.predicted;

    ctx.logger.logHeader1('setting AaveOracle spoke');
    AaveV4DeployBase.setAaveOracleSpoke({
      aaveOracleBatch: predicted.run1.aaveOracleBatch,
      spoke: predicted.run3.spoke
    });

    ctx.logger.logHeader1('setting Spoke roles');
    AaveV4SpokeRolesProcedure.setupSpokeAllRoles({
      accessManager: predicted.run1.accessManager,
      spoke: predicted.run3.spoke
    });

    _finishRun(ctx, 4);
  }

  function _expectedChainId() internal pure virtual override returns (uint256) {
    return 4217;
  }

  function _getDeployInputs()
    internal
    view
    virtual
    override
    returns (InputUtils.FullDeployInputs memory)
  {
    return AaveV4TempoConfigInputs.readDeployInputs();
  }

  /// @dev Stricter than the base script, which lets a zero owner default to the deployer: the addresses are
  ///      predicted from these inputs before the base script sanitizes them.
  function _requireSupportedInputs(
    InputUtils.FullDeployInputs memory inputs,
    address deployer
  ) internal pure {
    require(!inputs.grantRoles, UnsupportedDeployInputs('grantRoles'));
    require(!inputs.deployNativeTokenGateway, UnsupportedDeployInputs('deployNativeTokenGateway'));
    require(inputs.deploySignatureGateway, UnsupportedDeployInputs('deploySignatureGateway'));
    require(inputs.deployPositionManagers, UnsupportedDeployInputs('deployPositionManagers'));
    require(inputs.hubLabels.length == 1, UnsupportedDeployInputs('hubLabels'));
    require(inputs.spokeLabels.length == 1, UnsupportedDeployInputs('spokeLabels'));
    require(
      inputs.spokeMaxReservesLimits.length <= 1,
      UnsupportedDeployInputs('spokeMaxReservesLimits')
    );
    require(inputs.proxyAdminOwner == deployer, OwnerMustBeDeployer('proxyAdminOwner'));
    require(inputs.treasurySpokeOwner == deployer, OwnerMustBeDeployer('treasurySpokeOwner'));
    require(inputs.gatewayOwner == deployer, OwnerMustBeDeployer('gatewayOwner'));
    require(inputs.positionManagerOwner == deployer, OwnerMustBeDeployer('positionManagerOwner'));
  }

  /// @dev Asks for confirmation last, once every check of the run has passed.
  function _startRun(uint8 runId, string memory contents) internal returns (Context memory ctx) {
    _validateChainId();
    string memory json = vm.readFile(DEPLOY_CONFIG_PATH);
    ctx.deployer = vm.parseJsonAddress(json, '.deployer');

    vm.createDir(_reportDir(), true);
    ctx.logger = new MetadataLogger(_reportDir());

    vm.startBroadcast();
    (, address broadcaster, ) = vm.readCallers();
    require(broadcaster == ctx.deployer, UnexpectedBroadcaster(broadcaster, ctx.deployer));

    ctx.inputs = _getDeployInputs();
    _requireSupportedInputs(ctx.inputs, ctx.deployer);

    ctx.hubBytecode = BytecodeHelper.getHubBytecode();
    ctx.spokeBytecode = BytecodeHelper.getSpokeBytecode();
    address liquidationLogic = vm.parseJsonAddress(json, '.liquidationLogic');
    AaveV4TempoLiquidationLogic.requireDeployed(
      liquidationLogic,
      vm.parseJsonBytes32(json, '.liquidationLogicCodeHash')
    );
    AaveV4TempoLiquidationLogic.requireLinked(ctx.spokeBytecode, liquidationLogic);

    ctx.salts = AaveV4TempoAddresses.salts(ctx.deployer, ctx.inputs);
    ctx.predicted = AaveV4TempoAddresses.predict({
      deployer: ctx.deployer,
      inputs: ctx.inputs,
      hubBytecode: ctx.hubBytecode,
      spokeBytecode: ctx.spokeBytecode
    });
    AaveV4TempoAddresses.Entry[] memory entries = AaveV4TempoAddresses.entries(
      ctx.predicted,
      ctx.inputs
    );
    _requirePreviousReportMatches(entries, runId);
    _requirePreconditions(ctx.predicted, entries, runId);

    _appendSummary(string.concat('Tempo run ', vm.toString(uint256(runId)), ' of 4: ', contents));
    for (uint256 i; i < entries.length; ++i) {
      if (entries[i].run == runId) {
        _appendSummary(string.concat('  ', entries[i].name, ': ', vm.toString(entries[i].addr)));
      }
    }
    ctx.inputs = _loadWarningsAndSanitizeInputs(ctx.inputs, ctx.deployer);

    ctx.logger.log('CHAIN ID', block.chainid);
    ctx.logger.log('deployer', ctx.deployer);
    ctx.logger.logHeader1(
      string.concat('starting Aave V4 Tempo deployment, run ', vm.toString(uint256(runId)))
    );
  }

  function _finishRun(Context memory ctx, uint8 runId) internal {
    vm.stopBroadcast();

    AaveV4TempoDeployReport.write({
      logger: ctx.logger,
      predicted: ctx.predicted,
      inputs: ctx.inputs,
      deployer: ctx.deployer,
      run: runId
    });
    _logDeploySummary(ctx.logger);
    // a simulated run must not leave a report the next run would check itself against
    ctx.logger.save({
      fileName: vm.isContext(VmSafe.ForgeContext.ScriptDryRun)
        ? string.concat(_reportName(runId), '-dry-run')
        : _reportName(runId),
      withTimestamp: false
    });
  }

  function _requirePreviousReportMatches(
    AaveV4TempoAddresses.Entry[] memory entries,
    uint8 runId
  ) internal view {
    if (runId == 1) {
      return;
    }
    string memory path = string.concat(
      _reportDir(),
      vm.toString(block.chainid),
      '-',
      _reportName(runId - 1),
      '.json'
    );
    if (vm.isFile(path)) {
      AaveV4TempoDeployReport.requireMatches({
        json: vm.readFile(path),
        entries: entries,
        run: runId - 1
      });
    }
  }

  /// @dev `create2Deploy` reverts on an existing address without saying which, so each contract is named here.
  function _requirePreconditions(
    AaveV4TempoAddresses.Addresses memory predicted,
    AaveV4TempoAddresses.Entry[] memory entries,
    uint8 runId
  ) internal view {
    for (uint256 i; i < entries.length; ++i) {
      bool deployed = entries[i].addr.code.length > 0;
      if (entries[i].run < runId) {
        require(deployed, MissingContract(entries[i].name, entries[i].addr));
      } else if (entries[i].run == runId) {
        require(!deployed, AlreadyDeployed(entries[i].name, entries[i].addr));
      }
    }
    if (runId == 4) {
      address spoke = IAaveOracle(predicted.run1.aaveOracle).spoke();
      require(spoke == address(0), AaveOracleSpokeAlreadySet(predicted.run1.aaveOracle, spoke));
    }
  }

  function _requirePredicted(
    Context memory ctx,
    string memory name,
    address deployed,
    address predicted
  ) internal pure {
    require(deployed == predicted, UnexpectedAddress(name, deployed, predicted));
    ctx.logger.log(name, deployed);
  }

  function _proxySlot(address proxy, bytes32 slot) internal view returns (address) {
    return address(uint160(uint256(vm.load(proxy, slot))));
  }

  function _reportDir() internal view virtual returns (string memory) {
    return OUTPUT_DIR;
  }

  function _reportName(uint8 runId) internal view returns (string memory) {
    return string.concat(_outputFileName, '-run', vm.toString(uint256(runId)));
  }
}
