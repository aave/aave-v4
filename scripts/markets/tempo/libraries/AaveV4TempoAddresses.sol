// SPDX-License-Identifier: LicenseRef-BUSL
pragma solidity ^0.8.0;

import {Vm} from 'forge-std/Vm.sol';
import {AccessManagerEnumerable} from 'src/access/AccessManagerEnumerable.sol';
import {TransparentUpgradeableProxy} from 'src/dependencies/openzeppelin/TransparentUpgradeableProxy.sol';
import {AaveV4AaveOracleBatch} from 'src/deployments/batches/AaveV4AaveOracleBatch.sol';
import {AaveV4DeployOrchestration} from 'src/deployments/orchestration/AaveV4DeployOrchestration.sol';
import {AaveV4SpokeImplementationDeployProcedure} from 'src/deployments/procedures/deploy/spoke/AaveV4SpokeImplementationDeployProcedure.sol';
import {IHubInstance} from 'src/deployments/utils/interfaces/IHubInstance.sol';
import {ISpokeInstance} from 'src/deployments/utils/interfaces/ISpokeInstance.sol';
import {Create2Utils} from 'src/deployments/utils/libraries/Create2Utils.sol';
import {DeployConstants} from 'src/deployments/utils/libraries/DeployConstants.sol';
import {InputUtils} from 'src/deployments/utils/libraries/InputUtils.sol';
import {AssetInterestRateStrategy} from 'src/hub/AssetInterestRateStrategy.sol';
import {HubConfigurator} from 'src/hub/HubConfigurator.sol';
import {ConfigPositionManager} from 'src/position-manager/ConfigPositionManager.sol';
import {GiverPositionManager} from 'src/position-manager/GiverPositionManager.sol';
import {SignatureGateway} from 'src/position-manager/SignatureGateway.sol';
import {TakerPositionManager} from 'src/position-manager/TakerPositionManager.sol';
import {AaveOracle} from 'src/spoke/AaveOracle.sol';
import {SpokeConfigurator} from 'src/spoke/SpokeConfigurator.sol';
import {TreasurySpokeInstance} from 'src/spoke/instances/TreasurySpokeInstance.sol';

/// @title AaveV4TempoAddresses Library
/// @author Aave Labs
/// @notice Recomputes the address of every contract of the Tempo market from the deployer and the deploy inputs.
/// @dev None of them depends on the deployer's nonce: all are created through the CREATE2 factory, or by a
///      contract that was. The batch contracts the deployer creates with `new` do, and no run reads one back.
library AaveV4TempoAddresses {
  Vm internal constant vm = Vm(address(uint160(uint256(keccak256('hevm cheat code')))));

  struct Salts {
    bytes32 root;
    bytes32 hub;
    bytes32 spoke;
  }

  struct Run1 {
    address accessManager;
    address hubConfigurator;
    address spokeConfigurator;
    address treasurySpokeImplementation;
    address treasurySpoke;
    address treasurySpokeProxyAdmin;
    address hubImplementation;
    address aaveOracleBatch;
    address aaveOracle;
    address signatureGateway;
    address giverPositionManager;
    address takerPositionManager;
    address configPositionManager;
  }

  struct Run2 {
    address hub;
    address hubProxyAdmin;
    address irStrategy;
    address spokeImplementation;
  }

  struct Run3 {
    address spoke;
    address spokeProxyAdmin;
  }

  /// @dev Grouped by the run that creates them. Run 4 creates nothing.
  struct Addresses {
    Run1 run1;
    Run2 run2;
    Run3 run3;
  }

  /// @dev key The JSON path of the address in a run report.
  /// @dev run The run that creates the contract.
  struct Entry {
    string name;
    string key;
    address addr;
    uint8 run;
  }

  function salts(
    address deployer,
    InputUtils.FullDeployInputs memory inputs
  ) internal pure returns (Salts memory) {
    bytes32 root = AaveV4DeployOrchestration._deriveSalt({deployer: deployer, salt: inputs.salt});
    return
      Salts({
        root: root,
        hub: AaveV4DeployOrchestration._deriveChildSalt({
          baseSalt: root,
          contractType: 'hub',
          label: inputs.hubLabels[0]
        }),
        spoke: AaveV4DeployOrchestration._deriveChildSalt({
          baseSalt: root,
          contractType: 'spoke',
          label: inputs.spokeLabels[0]
        })
      });
  }

  function maxUserReservesLimit(
    InputUtils.FullDeployInputs memory inputs
  ) internal pure returns (uint16) {
    return
      inputs.spokeMaxReservesLimits.length > 0
        ? inputs.spokeMaxReservesLimits[0]
        : DeployConstants.MAX_ALLOWED_USER_RESERVES_LIMIT;
  }

  function predict(
    address deployer,
    InputUtils.FullDeployInputs memory inputs,
    bytes memory hubBytecode,
    bytes memory spokeBytecode
  ) internal pure returns (Addresses memory a) {
    Salts memory s = salts(deployer, inputs);

    a.run1.accessManager = _create2(
      s.root,
      abi.encodePacked(type(AccessManagerEnumerable).creationCode, abi.encode(deployer))
    );
    a.run1.hubConfigurator = _create2(
      s.root,
      abi.encodePacked(type(HubConfigurator).creationCode, abi.encode(a.run1.accessManager))
    );
    a.run1.spokeConfigurator = _create2(
      s.root,
      abi.encodePacked(type(SpokeConfigurator).creationCode, abi.encode(a.run1.accessManager))
    );
    a.run1.treasurySpokeImplementation = _create2(s.root, type(TreasurySpokeInstance).creationCode);
    a.run1.treasurySpoke = _proxy({
      salt: s.root,
      logic: a.run1.treasurySpokeImplementation,
      initialOwner: inputs.treasurySpokeOwner,
      data: abi.encodeCall(TreasurySpokeInstance.initialize, (inputs.treasurySpokeOwner))
    });
    a.run1.treasurySpokeProxyAdmin = _proxyAdmin(a.run1.treasurySpoke);
    a.run1.hubImplementation = _create2(s.hub, hubBytecode);
    a.run1.aaveOracleBatch = _create2(
      s.spoke,
      abi.encodePacked(
        type(AaveV4AaveOracleBatch).creationCode,
        abi.encode(deployer, DeployConstants.ORACLE_DECIMALS, s.spoke)
      )
    );
    a.run1.aaveOracle = vm.computeCreate2Address({
      salt: s.spoke,
      initCodeHash: keccak256(
        abi.encodePacked(type(AaveOracle).creationCode, abi.encode(DeployConstants.ORACLE_DECIMALS))
      ),
      deployer: a.run1.aaveOracleBatch
    });
    a.run1.signatureGateway = _create2(
      s.root,
      abi.encodePacked(type(SignatureGateway).creationCode, abi.encode(inputs.gatewayOwner))
    );
    a.run1.giverPositionManager = _create2(
      s.root,
      abi.encodePacked(
        type(GiverPositionManager).creationCode,
        abi.encode(inputs.positionManagerOwner)
      )
    );
    a.run1.takerPositionManager = _create2(
      s.root,
      abi.encodePacked(
        type(TakerPositionManager).creationCode,
        abi.encode(inputs.positionManagerOwner)
      )
    );
    a.run1.configPositionManager = _create2(
      s.root,
      abi.encodePacked(
        type(ConfigPositionManager).creationCode,
        abi.encode(inputs.positionManagerOwner)
      )
    );

    a.run2.hub = _proxy({
      salt: s.hub,
      logic: a.run1.hubImplementation,
      initialOwner: inputs.proxyAdminOwner,
      data: abi.encodeCall(IHubInstance.initialize, (a.run1.accessManager))
    });
    a.run2.hubProxyAdmin = _proxyAdmin(a.run2.hub);
    a.run2.irStrategy = _create2(
      s.hub,
      abi.encodePacked(type(AssetInterestRateStrategy).creationCode, abi.encode(a.run2.hub))
    );
    a.run2.spokeImplementation = Create2Utils.computeCreate2Address(
      s.spoke,
      spokeInitCodeHash(a, inputs, spokeBytecode)
    );

    a.run3.spoke = _proxy({
      salt: s.spoke,
      logic: a.run2.spokeImplementation,
      initialOwner: inputs.proxyAdminOwner,
      data: abi.encodeCall(ISpokeInstance.initialize, (a.run1.accessManager))
    });
    a.run3.spokeProxyAdmin = _proxyAdmin(a.run3.spoke);
  }

  function spokeInitCodeHash(
    Addresses memory a,
    InputUtils.FullDeployInputs memory inputs,
    bytes memory spokeBytecode
  ) internal pure returns (bytes32) {
    return
      AaveV4SpokeImplementationDeployProcedure.getSpokeInstanceInitCodeHash(
        spokeBytecode,
        a.run1.aaveOracle,
        maxUserReservesLimit(inputs)
      );
  }

  function entries(
    Addresses memory a,
    InputUtils.FullDeployInputs memory inputs
  ) internal pure returns (Entry[] memory list) {
    string memory hubLabel = inputs.hubLabels[0];
    string memory spokeLabel = inputs.spokeLabels[0];

    list = new Entry[](19);
    list[0] = Entry({
      name: 'AccessManager',
      key: '$.accessManager',
      addr: a.run1.accessManager,
      run: 1
    });
    list[1] = Entry({
      name: 'HubConfigurator',
      key: '$.hubConfigurator',
      addr: a.run1.hubConfigurator,
      run: 1
    });
    list[2] = Entry({
      name: 'SpokeConfigurator',
      key: '$.spokeConfigurator',
      addr: a.run1.spokeConfigurator,
      run: 1
    });
    list[3] = Entry({
      name: 'TreasurySpoke implementation',
      key: '$.treasurySpokeImplementation',
      addr: a.run1.treasurySpokeImplementation,
      run: 1
    });
    list[4] = Entry({
      name: 'TreasurySpoke',
      key: '$.treasurySpoke',
      addr: a.run1.treasurySpoke,
      run: 1
    });
    list[5] = Entry({
      name: 'TreasurySpoke ProxyAdmin',
      key: '$.treasurySpokeProxyAdmin',
      addr: a.run1.treasurySpokeProxyAdmin,
      run: 1
    });
    list[6] = Entry({
      name: 'Hub implementation',
      key: string.concat('$.hubImplementation.', hubLabel),
      addr: a.run1.hubImplementation,
      run: 1
    });
    list[7] = Entry({
      name: 'AaveOracleBatch',
      key: string.concat('$.aaveOracleBatch.', spokeLabel),
      addr: a.run1.aaveOracleBatch,
      run: 1
    });
    list[8] = Entry({
      name: 'AaveOracle',
      key: string.concat('$.oracle.', spokeLabel),
      addr: a.run1.aaveOracle,
      run: 1
    });
    list[9] = Entry({
      name: 'SignatureGateway',
      key: '$.signatureGateway',
      addr: a.run1.signatureGateway,
      run: 1
    });
    list[10] = Entry({
      name: 'GiverPositionManager',
      key: '$.giverPositionManager',
      addr: a.run1.giverPositionManager,
      run: 1
    });
    list[11] = Entry({
      name: 'TakerPositionManager',
      key: '$.takerPositionManager',
      addr: a.run1.takerPositionManager,
      run: 1
    });
    list[12] = Entry({
      name: 'ConfigPositionManager',
      key: '$.configPositionManager',
      addr: a.run1.configPositionManager,
      run: 1
    });
    list[13] = Entry({
      name: 'Hub',
      key: string.concat('$.hub.', hubLabel),
      addr: a.run2.hub,
      run: 2
    });
    list[14] = Entry({
      name: 'Hub ProxyAdmin',
      key: string.concat('$.hubProxyAdmin.', hubLabel),
      addr: a.run2.hubProxyAdmin,
      run: 2
    });
    list[15] = Entry({
      name: 'AssetInterestRateStrategy',
      key: string.concat('$.irStrategy.', hubLabel),
      addr: a.run2.irStrategy,
      run: 2
    });
    list[16] = Entry({
      name: 'Spoke implementation',
      key: string.concat('$.spokeImplementation.', spokeLabel),
      addr: a.run2.spokeImplementation,
      run: 2
    });
    list[17] = Entry({
      name: 'Spoke',
      key: string.concat('$.spoke.', spokeLabel),
      addr: a.run3.spoke,
      run: 3
    });
    list[18] = Entry({
      name: 'Spoke ProxyAdmin',
      key: string.concat('$.spokeProxyAdmin.', spokeLabel),
      addr: a.run3.spokeProxyAdmin,
      run: 3
    });
  }

  function _create2(bytes32 salt, bytes memory initCode) private pure returns (address) {
    return Create2Utils.computeCreate2Address(salt, initCode);
  }

  function _proxy(
    bytes32 salt,
    address logic,
    address initialOwner,
    bytes memory data
  ) private pure returns (address) {
    return
      _create2(
        salt,
        abi.encodePacked(
          type(TransparentUpgradeableProxy).creationCode,
          abi.encode(logic, initialOwner, data)
        )
      );
  }

  /// @dev The proxy creates its ProxyAdmin in its constructor, with its first nonce.
  function _proxyAdmin(address proxy) private pure returns (address) {
    return vm.computeCreateAddress({deployer: proxy, nonce: 1});
  }
}
