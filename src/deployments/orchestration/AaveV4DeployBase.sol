// SPDX-License-Identifier: LicenseRef-BUSL
pragma solidity ^0.8.0;

import {BatchReports} from 'src/deployments/libraries/BatchReports.sol';
import {AaveV4AaveOracleBatch} from 'src/deployments/batches/AaveV4AaveOracleBatch.sol';
import {AaveV4AuthorityBatch} from 'src/deployments/batches/AaveV4AuthorityBatch.sol';
import {AaveV4HubConfiguratorBatch} from 'src/deployments/batches/AaveV4HubConfiguratorBatch.sol';
import {AaveV4SpokeConfiguratorBatch} from 'src/deployments/batches/AaveV4SpokeConfiguratorBatch.sol';
import {AaveV4GatewayBatch} from 'src/deployments/batches/AaveV4GatewayBatch.sol';
import {AaveV4HubProxyBatch} from 'src/deployments/batches/AaveV4HubProxyBatch.sol';
import {AaveV4GiverTakerPositionManagerBatch} from 'src/deployments/batches/AaveV4GiverTakerPositionManagerBatch.sol';
import {AaveV4ConfigPositionManagerBatch} from 'src/deployments/batches/AaveV4ConfigPositionManagerBatch.sol';
import {AaveV4SpokeProxyBatch} from 'src/deployments/batches/AaveV4SpokeProxyBatch.sol';
import {AaveV4TokenizationSpokeBatch} from 'src/deployments/batches/AaveV4TokenizationSpokeBatch.sol';
import {AaveV4TreasurySpokeBatch} from 'src/deployments/batches/AaveV4TreasurySpokeBatch.sol';
import {AaveV4HubImplementationDeployProcedure} from 'src/deployments/procedures/deploy/hub/AaveV4HubImplementationDeployProcedure.sol';
import {AaveV4SpokeImplementationDeployProcedure} from 'src/deployments/procedures/deploy/spoke/AaveV4SpokeImplementationDeployProcedure.sol';
import {Create2Utils} from 'src/deployments/utils/libraries/Create2Utils.sol';

/// @title AaveV4DeployBase Library
/// @author Aave Labs
/// @notice Static deploy helpers that instantiate each deployment batch.
library AaveV4DeployBase {
  /// @notice Deploys the authority batch containing the AccessManagerEnumerable.
  /// @param admin The initial admin of the access manager.
  /// @param salt The CREATE2 salt for deterministic deployment.
  /// @return The authority batch report.
  function deployAuthorityBatch(
    address admin,
    bytes32 salt
  ) internal returns (BatchReports.AuthorityBatchReport memory) {
    AaveV4AuthorityBatch authorityBatch = new AaveV4AuthorityBatch({admin_: admin, salt_: salt});
    return authorityBatch.getReport();
  }

  /// @notice Deploys the HubConfigurator batch.
  /// @param authority The authority for the HubConfigurator.
  /// @param salt The CREATE2 salt for deterministic deployment.
  /// @return The HubConfigurator batch report.
  function deployHubConfiguratorBatch(
    address authority,
    bytes32 salt
  ) internal returns (BatchReports.HubConfiguratorBatchReport memory) {
    AaveV4HubConfiguratorBatch hubConfiguratorBatch = new AaveV4HubConfiguratorBatch({
      authority_: authority,
      salt_: salt
    });
    return hubConfiguratorBatch.getReport();
  }

  /// @notice Deploys the SpokeConfigurator batch.
  /// @param authority The authority for the SpokeConfigurator.
  /// @param salt The CREATE2 salt for deterministic deployment.
  /// @return The SpokeConfigurator batch report.
  function deploySpokeConfiguratorBatch(
    address authority,
    bytes32 salt
  ) internal returns (BatchReports.SpokeConfiguratorBatchReport memory) {
    AaveV4SpokeConfiguratorBatch spokeConfiguratorBatch = new AaveV4SpokeConfiguratorBatch({
      authority_: authority,
      salt_: salt
    });
    return spokeConfiguratorBatch.getReport();
  }

  /// @notice Deploys the Treasury Spoke batch containing the TreasurySpoke proxy.
  /// @param owner The owner of the TreasurySpoke.
  /// @param salt The CREATE2 salt for deterministic deployment.
  /// @return The Treasury Spoke batch report.
  function deployTreasurySpokeBatch(
    address owner,
    bytes32 salt
  ) internal returns (BatchReports.TreasurySpokeBatchReport memory) {
    AaveV4TreasurySpokeBatch treasurySpokeBatch = new AaveV4TreasurySpokeBatch({
      owner_: owner,
      salt_: salt
    });
    return treasurySpokeBatch.getReport();
  }

  /// @notice Deploys a Hub implementation and its HubProxyBatch (Hub proxy and IR strategy).
  /// @dev Runs across two transactions when broadcast: the Hub implementation first, then `AaveV4HubProxyBatch`.
  /// @param proxyAdminOwner The owner of the proxy admin.
  /// @param authority The access-control authority for the Hub.
  /// @param hubBytecode The creation bytecode of the HubInstance contract.
  /// @param salt The CREATE2 salt for deterministic deployment.
  /// @return The Hub proxy batch report.
  function deployHub(
    address proxyAdminOwner,
    address authority,
    bytes memory hubBytecode,
    bytes32 salt
  ) internal returns (BatchReports.HubProxyBatchReport memory) {
    return
      deployHubProxyBatch({
        proxyAdminOwner: proxyAdminOwner,
        authority: authority,
        hubImplementation: AaveV4HubImplementationDeployProcedure.deployHubImplementation({
          hubBytecode: hubBytecode,
          salt: salt
        }),
        hubInitCodeHash: AaveV4HubImplementationDeployProcedure.getHubInstanceInitCodeHash(
          hubBytecode
        ),
        salt: salt
      });
  }

  /// @notice Deploys the Hub proxy batch containing the Hub proxy and IR strategy.
  /// @param proxyAdminOwner The owner of the proxy admin.
  /// @param authority The access-control authority for the Hub.
  /// @param hubImplementation The address of the deployed Hub implementation.
  /// @param hubInitCodeHash The keccak256 hash of the Hub implementation creation bytecode.
  /// @param salt The CREATE2 salt for deterministic deployment.
  /// @return The Hub proxy batch report.
  function deployHubProxyBatch(
    address proxyAdminOwner,
    address authority,
    address hubImplementation,
    bytes32 hubInitCodeHash,
    bytes32 salt
  ) internal returns (BatchReports.HubProxyBatchReport memory) {
    AaveV4HubProxyBatch hubProxyBatch = new AaveV4HubProxyBatch({
      proxyAdminOwner_: proxyAdminOwner,
      authority_: authority,
      hubImplementation_: hubImplementation,
      hubInitCodeHash_: hubInitCodeHash,
      salt_: salt
    });
    return hubProxyBatch.getReport();
  }

  /// @notice Deploys a Spoke's AaveOracleBatch, Spoke implementation, and SpokeProxyBatch, and binds the oracle.
  /// @dev Runs across four transactions when broadcast: `AaveV4AaveOracleBatch`, the Spoke implementation,
  ///      `AaveV4SpokeProxyBatch`, and `AaveV4AaveOracleBatch.setSpoke`.
  /// @param owner The account allowed to bind the AaveOracle to its Spoke (must be the caller/broadcaster).
  /// @param proxyAdminOwner The owner of the proxy admin.
  /// @param authority The access-control authority for the Spoke.
  /// @param spokeBytecode The creation bytecode of the SpokeInstance contract.
  /// @param oracleDecimals The decimal precision for the AaveOracle.
  /// @param maxUserReservesLimit The maximum number of reserves a user can interact with.
  /// @param salt The CREATE2 salt for deterministic deployment.
  /// @return report The Spoke proxy batch report.
  function deploySpoke(
    address owner,
    address proxyAdminOwner,
    address authority,
    bytes memory spokeBytecode,
    uint8 oracleDecimals,
    uint16 maxUserReservesLimit,
    bytes32 salt
  ) internal returns (BatchReports.SpokeProxyBatchReport memory report) {
    (
      address aaveOracleBatch,
      BatchReports.AaveOracleBatchReport memory aaveOracleReport
    ) = deployAaveOracleBatch({owner: owner, oracleDecimals: oracleDecimals, salt: salt});
    report = deploySpokeProxyBatch({
      proxyAdminOwner: proxyAdminOwner,
      authority: authority,
      spokeImplementation: AaveV4SpokeImplementationDeployProcedure.deploySpokeImplementation({
        oracle: aaveOracleReport.aaveOracle,
        spokeBytecode: spokeBytecode,
        maxUserReservesLimit: maxUserReservesLimit,
        salt: salt
      }),
      spokeInitCodeHash: AaveV4SpokeImplementationDeployProcedure.getSpokeInstanceInitCodeHash(
        spokeBytecode,
        aaveOracleReport.aaveOracle,
        maxUserReservesLimit
      ),
      salt: salt
    });
    setAaveOracleSpoke({aaveOracleBatch: aaveOracleBatch, spoke: report.spokeProxy});
  }

  /// @notice Deploys the AaveOracle batch, which deploys a Spoke's AaveOracle and can bind it to the Spoke once.
  /// @dev Deployed through the CREATE2 factory so that the AaveOracle, and the Spoke implementation and proxy
  ///      built on it, do not depend on the deployer's nonce.
  /// @param owner The account allowed to bind the AaveOracle to its Spoke.
  /// @param oracleDecimals The decimal precision for the AaveOracle.
  /// @param salt The CREATE2 salt for deterministic deployment.
  /// @return aaveOracleBatch The AaveOracle batch, to pass to `setAaveOracleSpoke` once the Spoke proxy exists.
  /// @return report The AaveOracle batch report.
  function deployAaveOracleBatch(
    address owner,
    uint8 oracleDecimals,
    bytes32 salt
  ) internal returns (address aaveOracleBatch, BatchReports.AaveOracleBatchReport memory report) {
    // the CREATE2 factory drops revert reasons, so repeat the batch's input checks here
    require(owner != address(0), 'invalid owner');
    require(oracleDecimals > 0, 'invalid oracle decimals');
    aaveOracleBatch = Create2Utils.create2Deploy({
      salt: salt,
      bytecode: abi.encodePacked(
        type(AaveV4AaveOracleBatch).creationCode,
        abi.encode(owner, oracleDecimals, salt)
      )
    });
    report = AaveV4AaveOracleBatch(aaveOracleBatch).getReport();
  }

  /// @notice Binds a Spoke's AaveOracle to the Spoke through the batch that deployed it.
  /// @dev Must be called by the batch owner, after the Spoke proxy is deployed.
  /// @param aaveOracleBatch The AaveOracle batch.
  /// @param spoke The address of the Spoke proxy.
  function setAaveOracleSpoke(address aaveOracleBatch, address spoke) internal {
    AaveV4AaveOracleBatch(aaveOracleBatch).setSpoke(spoke);
  }

  /// @notice Deploys the Spoke proxy batch containing the Spoke proxy.
  /// @param proxyAdminOwner The owner of the proxy admin.
  /// @param authority The access-control authority for the Spoke.
  /// @param spokeImplementation The address of the deployed Spoke implementation.
  /// @param spokeInitCodeHash The keccak256 hash of the Spoke implementation creation bytecode, constructor
  ///        arguments included.
  /// @param salt The CREATE2 salt for deterministic deployment.
  /// @return The Spoke proxy batch report.
  function deploySpokeProxyBatch(
    address proxyAdminOwner,
    address authority,
    address spokeImplementation,
    bytes32 spokeInitCodeHash,
    bytes32 salt
  ) internal returns (BatchReports.SpokeProxyBatchReport memory) {
    AaveV4SpokeProxyBatch spokeProxyBatch = new AaveV4SpokeProxyBatch({
      proxyAdminOwner_: proxyAdminOwner,
      authority_: authority,
      spokeImplementation_: spokeImplementation,
      spokeInitCodeHash_: spokeInitCodeHash,
      salt_: salt
    });
    return spokeProxyBatch.getReport();
  }

  /// @notice Deploys the batch containing GiverPositionManager and TakerPositionManager.
  /// @param owner The owner of the GiverPositionManager and TakerPositionManager.
  /// @param salt The CREATE2 salt for deterministic deployment.
  /// @return The GiverPositionManager and TakerPositionManager batch report.
  function deployGiverTakerPositionManagerBatch(
    address owner,
    bytes32 salt
  ) internal returns (BatchReports.GiverTakerPositionManagerBatchReport memory) {
    AaveV4GiverTakerPositionManagerBatch giverTakerPositionManagerBatch = new AaveV4GiverTakerPositionManagerBatch({
        owner_: owner,
        salt_: salt
      });
    return giverTakerPositionManagerBatch.getReport();
  }

  /// @notice Deploys the ConfigPositionManager batch.
  /// @param owner The owner of the ConfigPositionManager.
  /// @param salt The CREATE2 salt for deterministic deployment.
  /// @return The ConfigPositionManager batch report.
  function deployConfigPositionManagerBatch(
    address owner,
    bytes32 salt
  ) internal returns (BatchReports.ConfigPositionManagerBatchReport memory) {
    AaveV4ConfigPositionManagerBatch configPositionManagerBatch = new AaveV4ConfigPositionManagerBatch({
        owner_: owner,
        salt_: salt
      });
    return configPositionManagerBatch.getReport();
  }

  /// @notice Deploys the gateways batch containing NativeTokenGateway and SignatureGateway.
  /// @param owner The owner of the gateway contracts.
  /// @param nativeWrapper The address of the native token wrapper.
  /// @param deployNativeTokenGateway Whether to deploy the NativeTokenGateway.
  /// @param deploySignatureGateway Whether to deploy the SignatureGateway.
  /// @param salt The CREATE2 salt for deterministic deployment.
  /// @return The gateways batch report.
  function deployGatewaysBatch(
    address owner,
    address nativeWrapper,
    bool deployNativeTokenGateway,
    bool deploySignatureGateway,
    bytes32 salt
  ) internal returns (BatchReports.GatewaysBatchReport memory) {
    AaveV4GatewayBatch gatewayBatch = new AaveV4GatewayBatch({
      owner_: owner,
      nativeWrapper_: nativeWrapper,
      deployNativeTokenGateway_: deployNativeTokenGateway,
      deploySignatureGateway_: deploySignatureGateway,
      salt_: salt
    });
    return gatewayBatch.getReport();
  }

  /// @notice Deploys the Tokenization Spoke batch containing the TokenizationSpoke proxy and implementation.
  /// @param hub The address of the Hub the tokenization spoke connects to.
  /// @param underlying The address of the underlying asset to tokenize.
  /// @param proxyAdminOwner The owner of the proxy admin.
  /// @param shareName The name of the share token.
  /// @param shareSymbol The symbol of the share token.
  /// @param salt The CREATE2 salt for deterministic deployment.
  /// @return The Tokenization Spoke batch report.
  function deployTokenizationSpokeBatch(
    address hub,
    address underlying,
    address proxyAdminOwner,
    string memory shareName,
    string memory shareSymbol,
    bytes32 salt
  ) internal returns (BatchReports.TokenizationSpokeBatchReport memory) {
    AaveV4TokenizationSpokeBatch tokenizationSpokeBatch = new AaveV4TokenizationSpokeBatch({
      hub_: hub,
      underlying_: underlying,
      proxyAdminOwner_: proxyAdminOwner,
      shareName_: shareName,
      shareSymbol_: shareSymbol,
      salt_: salt
    });
    return tokenizationSpokeBatch.getReport();
  }
}
