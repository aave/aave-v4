# Aave V4 Deployment Infrastructure

Infrastructure for deploying and configuring Aave V4.

## Quickstart

Deploys all contracts and grants basic roles. No assets are listed, no spokes are registered, no reserves are configured.

### 1. Configure `.env`

Copy `.env.example` and set:

| Variable  | Description                                          |
| --------- | ---------------------------------------------------- |
| `account` | Foundry keystore account name for the deployer       |
| `dry`     | Leave blank to broadcast; set to a value to simulate |
| `chain`   | String describing the chain, e.g. "mainnet"          |

The deploy script constructs a `FullDeployInputs` struct (see `src/deployments/utils/libraries/InputUtils.sol`) with admin addresses, hub/spoke labels, CREATE2 salt, and gateway flags. Override `_getDeployInputs()` in your chain-specific script (extends `AaveV4DeployBatchBase.s.sol`) to provide these values. Any zero-address admin fields default to the deployer.

### 2. Pre-deploy LiquidationLogic (required for spokes)

```bash
make deploy-precompile
```

This deploys `LiquidationLogic` via CREATE2 and writes `FOUNDRY_LIBRARIES` to `.env` so Foundry can link `SpokeInstance` bytecode on the next compilation. See [LiquidationLogic Pre-deployment](#liquidationlogic-pre-deployment) for details.

### 3. Deploy Remaining Contracts

```bash
make deploy-contracts
```

This runs `AaveV4DeployOrchestration.deployAaveV4()`, which deploys batches in order: AccessManager → role labeling → Configurators → EmergencySteward → Configurator role setup → EmergencySteward role setup → TreasurySpoke → Hubs → Spokes → Gateways → PositionManagers → role grants → DEFAULT_ADMIN transfer.

### TokenizationSpoke

`TokenizationSpoke` is **not** deployed by the orchestration, because it requires an asset to already be listed on a Hub and Spoke. Each `TokenizationSpoke` instance should be deployed separately after asset listing, one per asset.

### LiquidationLogic Pre-deployment

`LiquidationLogic` is an external Solidity library used by `Spoke.sol` (via `SpokeInstance`). Because it has `external` functions, the compiler emits it as a separate contract that `SpokeInstance` calls via `DELEGATECALL` at runtime. When Solidity compiles `SpokeInstance`, it leaves placeholder references (`__$<hash>$__`) in the bytecode where the library address should go. You cannot deploy `SpokeInstance` until those placeholders are replaced with a real on-chain address.

This requires a **two-step deploy** because Foundry needs to re-compile with the library address baked into the bytecode:

**Step 1 — `LibraryPreCompile.s.sol`** (separate transaction):

1. `SpokeDeployUtils.deployLiquidationLogic()` deploys it via CREATE2 with `salt=0`
2. Writes `FOUNDRY_LIBRARIES=src/spoke/libraries/LiquidationLogic.sol:LiquidationLogic:0x<address>` to `.env` via FFI
3. On re-run: if the library is already deployed (has code), skips. If `FOUNDRY_LIBRARIES` exists but the library isn't deployed (wrong chain/fork), deletes the stale entry and asks you to run again

**Step 2 — Main deploy script** (next invocation):

1. Foundry reads `.env` at startup, sees `FOUNDRY_LIBRARIES`, and at compile time replaces all `__$<hash>$__` placeholders in `SpokeInstance`'s bytecode with the library address
2. `AaveV4SpokeInstanceBatch` deploys `SpokeInstance` with fully linked bytecode

## Architecture

```
scripts/deploy/
  AaveV4DeployBatchBase.s.sol     Base: deploy-only run()

src/deployments/
  batches/                    Batch constructors -- deploy related contracts together
    AaveV4AuthorityBatch        AccessManagerEnumerable
    AaveV4ConfiguratorBatch     HubConfiguratorInstance, SpokeConfiguratorInstance (proxy + impl each)
    AaveV4EmergencyStewardBatch EmergencySteward
    AaveV4TreasurySpokeBatch    TreasurySpoke (single instance, proxy + impl)
    AaveV4HubInstanceBatch      HubInstance (proxy + impl), InterestRateStrategy
    AaveV4SpokeInstanceBatch    SpokeInstance (proxy + impl), AaveOracle
    AaveV4GatewayBatch          NativeTokenGateway, SignatureGateway
    AaveV4PositionManagerBatch  GiverPositionManager, TakerPositionManager, ConfigPositionManager

  orchestration/              High-level orchestrators
    AaveV4DeployOrchestration   Main entry: deployAaveV4() -- calls batches in order
    AaveV4DeployBase            Static deploy helpers for each batch

  procedures/                 Granular operations
    deploy/                   Individual contract deploy procedures
    roles/                    Role setup procedures per component

  libraries/
    BatchReports              Report structs for each batch
    OrchestrationReports      Full deployment report aggregation
    ConfigData                Parameter structs for config operations

  utils/
    interfaces/               Required interfaces for full deployment
    libraries/
      InputUtils              FullDeployInputs struct and label validation
      Roles                   Role ID constants and selector getters
      Create2Utils            Deterministic deployment helpers
      BytecodeHelper          Hub/Spoke/configurator bytecode retrieval
      DeployConstants         Shared deploy constants
    Logger & MetadataLogger    Deployment logging and JSON output
```

### Labels and Deterministic Deployment

Hub and spoke labels (provided via `FullDeployInputs.hubLabels` / `spokeLabels`) drive deterministic addressing and identify instances in deployment reports.

**Salt derivation** — Deployed addresses are deterministic, derived from three inputs: the deployer address, the user-provided salt, and the instance label. First, `_deriveSalt` combines the deployer address and user salt into a root salt. Then, for each hub or spoke, `_deriveChildSalt` hashes the root salt with the contract type (`"hub"` or `"spoke"`) and the label to produce a unique child salt. This child salt is passed to `Create2Utils.create2Deploy()`. Because the deployer address is embedded in the root salt, different deployers produce valid, unique deployed contract addresses even with identical labels and user salt.

**Duplicate label protection** — Before deploying any hubs or spokes, the orchestration validates unique labels for each array. Duplicate hub labels or duplicate spoke labels will revert. Hub and spoke labels are validated independently. A hub and a spoke can share the same label since they use different `contractType` strings in salt derivation.

**CREATE2 collision protection** — `Create2Utils.create2Deploy()` computes the deterministic address from the salt and bytecode before deploying. If a contract already exists at that address (e.g. same salt and bytecode were used in a previous deployment), it reverts with `ContractAlreadyDeployed()`. This prevents silent no-ops or collisions when re-running a deploy script.

### Roles (`Roles.sol`)

Roles are namespaced by contract domain: Hub (100-199), HubConfigurator (200-299), Spoke (300-399), SpokeConfigurator (400-499). The EmergencySteward's levers use the SpokeConfigurator roles.

For configurators, a Domain Admin role per domain (HUB_CONFIGURATOR_DOMAIN_ADMIN_ROLE = 200, SPOKE_CONFIGURATOR_DOMAIN_ADMIN_ROLE = 400) holds the target selectors that no granular role (201+ / 401+) covers. As more granular roles are introduced, they should be added at the next available ID and the corresponding selectors reassigned from the Domain Admin role to the new granular role:

- Existing role IDs should never be overwritten or reused for a different purpose.
- New roles are always appended with an incremented ID.
- The Domain Admin role (200/400) only ever has its selector set shrink over time as selectors are divided into more granular roles.
- Addresses holding the Domain Admin role should be granted the new granular role being added to retain their existing access.

See `Roles.sol` NatSpec for the full role strategy and evolution guidelines. All roles are labeled on the `AccessManagerEnumerable` during deployment via `AaveV4AccessManagerRolesProcedure.labelAllRoles()`. Each role is labeled with its `Roles.sol` constant name (e.g., role 101 is labeled `"HUB_CONFIGURATOR_ROLE"`). Labels are queryable on-chain via `getLabelOfRole()` and `getRoleOfLabel()`.

#### `AccessManager` Role

| ID  | Name               | Granted To         | Notes                                                             |
| --- | ------------------ | ------------------ | ----------------------------------------------------------------- |
| 0   | DEFAULT_ADMIN_ROLE | accessManagerAdmin | OpenZeppelin built-in. Transferred from deployer at end of deploy |

#### `Hub` Roles

| ID  | Name                        | Granted To                         | Functions                                                                     |
| --- | --------------------------- | ---------------------------------- | ----------------------------------------------------------------------------- |
| 100 | HUB_DOMAIN_ADMIN_ROLE       | hubAdmin                           | (reserved for future use)                                                     |
| 101 | HUB_CONFIGURATOR_ROLE       | hubAdmin, HubConfigurator contract | addAsset, updateAssetConfig, addSpoke, updateSpokeConfig, setInterestRateData |
| 102 | HUB_FEE_MINTER_ROLE         | hubAdmin                           | mintFeeShares                                                                 |
| 103 | HUB_DEFICIT_ELIMINATOR_ROLE | hubAdmin                           | eliminateDeficit                                                              |

#### `HubConfigurator` Roles

| ID  | Name                               | Granted To           | Functions                                                                                                                                                                         |
| --- | ---------------------------------- | -------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 200 | HUB_CONFIGURATOR_DOMAIN_ADMIN_ROLE | hubConfiguratorAdmin | updateLiquidityFee, updateFeeReceiver, updateFeeConfig, updateInterestRateStrategy, updateReinvestmentController, resetAssetCaps, updateSpokeRiskPremiumThreshold, resetSpokeCaps |
| 201 | HUB_CONFIGURATOR_LISTING_ROLE      | hubConfiguratorAdmin | addAsset, addAssetWithDecimals, addSpoke, addSpokeToAssets                                                                                                                        |
| 202 | HUB_CONFIGURATOR_HALT_ROLE         | hubConfiguratorAdmin | haltAsset, haltSpoke, haltHub                                                                                                                                                     |
| 203 | HUB_CONFIGURATOR_CAPS_BRAKE_ROLE   | hubConfiguratorAdmin | zeroAssetCaps, zeroSpokeCaps                                                                                                                                                      |
| 204 | HUB_CONFIGURATOR_RELEASE_ROLE      | hubConfiguratorAdmin | restoreAssetCaps, unhaltAsset, updateSpokeHalted, unhaltSpoke, restoreSpokeCaps, unhaltHub                                                                                        |
| 205 | HUB_CONFIGURATOR_RATES_ROLE        | hubConfiguratorAdmin | updateInterestRateData                                                                                                                                                            |
| 206 | HUB_CONFIGURATOR_CAPS_ROLE         | hubConfiguratorAdmin | updateSpokeAddCap, updateSpokeDrawCap, updateSpokeCaps                                                                                                                            |
| 207 | HUB_CONFIGURATOR_ACTIVE_FLAG_ROLE  | hubConfiguratorAdmin | deactivateAsset, updateSpokeActive, deactivateSpoke                                                                                                                               |

#### `Spoke` Roles (on Spoke contract)

| ID  | Name                             | Granted To                             | Functions                                                                                                                                                      |
| --- | -------------------------------- | -------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 300 | SPOKE_DOMAIN_ADMIN_ROLE          | spokeAdmin                             | (reserved for future use)                                                                                                                                      |
| 301 | SPOKE_CONFIGURATOR_ROLE          | spokeAdmin, SpokeConfigurator contract | updateLiquidationConfig, addReserve, updateReserveConfig, updateDynamicReserveConfig, addDynamicReserveConfig, updatePositionManager, updateReservePriceSource |
| 302 | SPOKE_USER_POSITION_UPDATER_ROLE | spokeAdmin                             | updateUserDynamicConfig, updateUserRiskPremium                                                                                                                 |

#### `SpokeConfigurator` Roles (on SpokeConfigurator contract)

| ID  | Name                                           | Granted To                                        | Functions                                                                                                                 |
| --- | ---------------------------------------------- | ------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------- |
| 400 | SPOKE_CONFIGURATOR_DOMAIN_ADMIN_ROLE           | spokeConfiguratorAdmin                            | updateReservePriceSource, updateReceiveSharesEnabled, addLiquidationFee, updateLiquidationFee, updatePositionManager      |
| 401 | SPOKE_CONFIGURATOR_EMERGENCY_STEWARD_ROLE      | spokeConfiguratorAdmin, EmergencySteward contract | holdPaused, releasePaused, holdFrozen, releaseFrozen, holdZeroCollateralFactor, releaseZeroCollateralFactor               |
| 402 | SPOKE_CONFIGURATOR_PAUSE_ROLE                  | spokeConfiguratorAdmin                            | pauseReserve, pauseReserveAndZeroCF                                                                                       |
| 403 | SPOKE_CONFIGURATOR_FREEZE_ROLE                 | spokeConfiguratorAdmin, EmergencySteward contract | freezeReserve, disableBorrowing, zeroCollateralFactor                                                                     |
| 404 | SPOKE_CONFIGURATOR_RELEASE_ROLE                | spokeConfiguratorAdmin                            | unfreezeReserve, restoreCollateralFactor                                                                                  |
| 405 | SPOKE_CONFIGURATOR_COLLATERAL_ROLE             | spokeConfiguratorAdmin                            | updateCollateralRisk, addDynamicReserveConfig, updateDynamicReserveConfig                                                 |
| 406 | SPOKE_CONFIGURATOR_LIQUIDATION_ROLE            | spokeConfiguratorAdmin                            | updateLiquidationTargetHealthFactor, updateHealthFactorForMaxBonus, updateLiquidationBonusFactor, updateLiquidationConfig |
| 407 | SPOKE_CONFIGURATOR_LISTING_ROLE                | spokeConfiguratorAdmin                            | addReserve                                                                                                                |
| 408 | SPOKE_CONFIGURATOR_POSITION_MANAGER_BRAKE_ROLE | spokeConfiguratorAdmin                            | deactivatePositionManager                                                                                                 |
| 409 | SPOKE_CONFIGURATOR_RESERVE_SETTERS_ROLE        | spokeConfiguratorAdmin                            | updateFrozen, updateBorrowable, addMaxLiquidationBonus, updateMaxLiquidationBonus                                         |
| 410 | SPOKE_CONFIGURATOR_COLLATERAL_FACTOR_ROLE      | spokeConfiguratorAdmin                            | addCollateralFactor, updateCollateralFactor                                                                               |
| 411 | SPOKE_CONFIGURATOR_PAUSE_FLAG_ROLE             | spokeConfiguratorAdmin                            | updatePaused                                                                                                              |

The EmergencySteward holds 403 so `disableAssetBorrowing` can call `disableBorrowing`. That also lets it call `freezeReserve`, `zeroCollateralFactor` and its own freeze levers, which its code never does.

`restoreCollateralFactor` and the EmergencySteward's unfreeze, unpause and collateral factor restores (404) write back the whole saved dynamic config. A liquidation fee or max liquidation bonus changed on the zero collateral factor config while it was zero is rolled back. A change made on the saved config survives the restore.

`addDynamicReserveConfig` and `updateDynamicReserveConfig` (405) write the whole dynamic config: collateral factor, max liquidation bonus and liquidation fee. Grant 405 only to the DAO or to a contract that bounds every field, since it bypasses the field setters on 400, 409 and 410.

The listing roles set every initial value of what they list: `addAsset` (201) the fees and interest rates, `addSpoke` / `addSpokeToAssets` (201) the caps, risk premium threshold and active and halted flags, and `addReserve` (407) the price source, reserve flags and dynamic config. Grant 201 and 407 only to accounts trusted with every role that later controls those values, i.e. the DAO.

#### `EmergencySteward` Selectors (on EmergencySteward contract)

The EmergencySteward's levers map to the matching SpokeConfigurator roles, so holders of a role can call both the single-reserve and the bulk lever. The exception is unpausing: `unpauseAllReserves` is on 404, while a single reserve is unpaused with `updatePaused` (411).

| ID  | Name                            | Functions                                                                                                    |
| --- | ------------------------------- | ------------------------------------------------------------------------------------------------------------ |
| 402 | SPOKE_CONFIGURATOR_PAUSE_ROLE   | pauseAllReserves, pauseAllReservesAndZeroCF                                                                  |
| 403 | SPOKE_CONFIGURATOR_FREEZE_ROLE  | freezeSpoke, freezeAsset, zeroAssetCollateralFactor, disableAssetBorrowing                                   |
| 404 | SPOKE_CONFIGURATOR_RELEASE_ROLE | unpauseAllReserves, unfreezeSpoke, restoreSpokeCollateralFactor, unfreezeAsset, restoreAssetCollateralFactor |

## Data Flow

```
AaveV4DeployBatchBase.s.sol                         (Foundry script entry point)
  run()
    _validateChainId()                              revert if block.chainid != expected
    _getDeployInputs()                              override per chain in extended script
    vm.startBroadcast()
    _loadWarningsAndSanitizeInputs()                validate labels, default zero addresses to deployer
    |
    +-- AaveV4DeployOrchestration.deployAaveV4     (library — all calls execute as deployer)
    |     |
    |     +-- _deriveSalt(deployer, salt)           Combines deployer address (upper 160 bits) with hash of the BASE SALT (keccak256('AAVE_V4')) and
    |     |                                         the user-provided salt (lower 96 bits) into a single deterministic salt
    |     |
    |     +-- _deployAuthorityBatch()
    |     |     AaveV4DeployBase.deployAuthorityBatch()
    |     |       new AaveV4AuthorityBatch(admin, salt)
    |     |         AaveV4AccessManagerEnumerableDeployProcedure._deployAccessManagerEnumerable()
    |     |           Create2Utils.create2Deploy() --> AccessManagerEnumerable
    |     |
    |     +-- _labelRoles()
    |     |     AaveV4AccessManagerRolesProcedure.labelAllRoles()
    |     |       AccessManager.labelRole()  (labels all roles with the associated Roles.sol constant names)
    |     |
    |     +-- _deployConfiguratorBatch()
    |     |     AaveV4DeployBase.deployConfiguratorBatch()
    |     |       new AaveV4ConfiguratorBatch(proxyAdminOwner, hubAuth, spokeAuth, hubConfiguratorBytecode, spokeConfiguratorBytecode, salt)
    |     |         AaveV4HubConfiguratorDeployProcedure._deployUpgradeableHubConfiguratorInstance()
    |     |           Create2Utils.create2Deploy() --> HubConfiguratorInstance (impl)
    |     |           Create2Utils.proxify() --> TransparentUpgradeableProxy (initialize(hubAuth))
    |     |         AaveV4SpokeConfiguratorDeployProcedure._deployUpgradeableSpokeConfiguratorInstance()
    |     |           Create2Utils.create2Deploy() --> SpokeConfiguratorInstance (impl)
    |     |           Create2Utils.proxify() --> TransparentUpgradeableProxy (initialize(spokeAuth))
    |     |
    |     +-- _deployEmergencyStewardBatch()
    |     |     AaveV4DeployBase.deployEmergencyStewardBatch()
    |     |       new AaveV4EmergencyStewardBatch(authority, spokeConfigurator, salt)
    |     |         AaveV4EmergencyStewardDeployProcedure._deployEmergencySteward()
    |     |           Create2Utils.create2Deploy() --> EmergencySteward
    |     |
    |     +-- _setupConfiguratorRoles()
    |     |     AaveV4HubConfiguratorRolesProcedure.setupHubConfiguratorAllRoles()
    |     |       AccessManager.setTargetFunctionRole()  (selector -> role mappings for HubConfigurator)
    |     |     AaveV4SpokeConfiguratorRolesProcedure.setupSpokeConfiguratorAllRoles()
    |     |       AccessManager.setTargetFunctionRole()  (selector -> role mappings for SpokeConfigurator, roles 400-411)
    |     |
    |     +-- _setupEmergencyStewardRoles()
    |     |     AaveV4EmergencyStewardRolesProcedure.setupEmergencyStewardAllRoles()
    |     |       AccessManager.setTargetFunctionRole()  (EmergencySteward selectors -> roles 402-404)
    |     |
    |     +-- _deployTreasurySpokeBatch()
    |     |     AaveV4DeployBase.deployTreasurySpokeBatch()
    |     |       new AaveV4TreasurySpokeBatch(owner, salt)
    |     |         Create2Utils.create2Deploy() --> TreasurySpoke
    |     |
    |     +-- InputUtils.validateUniqueLabels()      revert on duplicate hub or spoke labels
    |     |
    |     +-- _deployHubs(hubLabels)                for each hub label:
    |     |     _deployHub()
    |     |       _deployHubInstanceBatch()
    |     |         AaveV4DeployBase.deployHubInstanceBatch()
    |     |           new AaveV4HubInstanceBatch(proxyAdmin, authority, hubBytecode, salt)
    |     |             Create2Utils.proxify()    --> HubInstance (proxy + impl)
    |     |             Create2Utils.create2Deploy() --> InterestRateStrategy
    |     |       _setupHubRoles()
    |     |         AaveV4HubRolesProcedure.setupHubAllRoles()
    |     |           AccessManager.setTargetFunctionRole()  (selector -> role mappings for Hub)
    |     |
    |     +-- _deploySpokes(spokeLabels)            for each spoke label:
    |     |     _deploySpoke()
    |     |       _deploySpokeInstanceBatch()
    |     |         AaveV4DeployBase.deploySpokeInstanceBatch()
    |     |           new AaveV4SpokeInstanceBatch(proxyAdmin, authority, bytecode, ...)
    |     |             new AaveOracle()             (non-deterministic, needs setSpoke post-deploy)
    |     |             Create2Utils.proxify()    --> SpokeInstance (proxy + impl)
    |     |       _setupSpokeRoles()
    |     |         AaveV4SpokeRolesProcedure.setupSpokeAllRoles()
    |     |           AccessManager.setTargetFunctionRole()  (selector -> role mappings for Spoke)
    |     |
    |     +-- _deployGatewayBatch()                 (if deployNativeTokenGateway || deploySignatureGateway)
    |     |     AaveV4DeployBase.deployGatewaysBatch()
    |     |       new AaveV4GatewayBatch(owner, nativeWrapper, deployNativeTokenGateway, deploySignatureGateway, salt)
    |     |         Create2Utils.create2Deploy() --> NativeTokenGateway, SignatureGateway
    |     |
    |     +-- _deployPositionManagerBatch()         (if deployPositionManagers)
    |     |     AaveV4DeployBase.deployPositionManagerBatch()
    |     |       new AaveV4PositionManagerBatch(owner, salt)
    |     |         Create2Utils.create2Deploy() --> GiverPositionManager
    |     |         Create2Utils.create2Deploy() --> TakerPositionManager
    |     |         Create2Utils.create2Deploy() --> ConfigPositionManager
    |     |
    |     +-- grantRoles (if grantRoles == true)
    |     |     _grantHubRoles()                    (if hubLabels.length > 0)
    |     |       AaveV4HubRolesProcedure.grantHubAllRoles()         hubAdmin gets roles 101-103
    |     |       AaveV4HubRolesProcedure.grantHubRole()             HubConfigurator gets role 101
    |     |       AaveV4HubConfiguratorRolesProcedure.grantHubConfiguratorAllRoles()
    |     |                                                          hubConfiguratorAdmin gets roles 200-207
    |     |     _grantSpokeRoles()                  (if spokeLabels.length > 0)
    |     |       AaveV4SpokeRolesProcedure.grantSpokeAllRoles()     spokeAdmin gets roles 301-302
    |     |       AaveV4SpokeRolesProcedure.grantSpokeRole()         SpokeConfigurator gets role 301
    |     |       AaveV4SpokeConfiguratorRolesProcedure.grantSpokeConfiguratorAllRoles()
    |     |                                                          spokeConfiguratorAdmin gets roles 400-411
    |     |       AaveV4SpokeConfiguratorRolesProcedure.grantSpokeConfiguratorRole()
    |     |                                                          EmergencySteward gets roles 401 and 403
    |     |     AaveV4AccessManagerRolesProcedure.replaceDefaultAdminRole()
    |     |       (if accessManagerAdmin != deployer)
    |     |       grant role 0 to accessManagerAdmin, revoke from deployer
    |     |
    |     v
    |   FullDeploymentReport                        (all deployed addresses + salt)
    |
    vm.stopBroadcast()
    logger.writeJsonReportMarket()                  write JSON report
    _logDeploySummary(logger)                       write deployment summary to logger
    logger.save()                                   save logs to output/reports/deployments/
```
