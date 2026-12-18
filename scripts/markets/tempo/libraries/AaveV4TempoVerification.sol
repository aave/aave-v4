// SPDX-License-Identifier: LicenseRef-BUSL
pragma solidity ^0.8.0;

import {Vm} from 'forge-std/Vm.sol';
import {AaveV4TempoAddresses} from 'scripts/markets/tempo/libraries/AaveV4TempoAddresses.sol';
import {AaveV4TempoConfigInputs} from 'scripts/markets/tempo/libraries/AaveV4TempoConfigInputs.sol';
import {AaveV4TempoParameters} from 'scripts/markets/tempo/libraries/AaveV4TempoParameters.sol';
import {
  IACLManager,
  IPoolAddressesProvider
} from 'scripts/markets/tempo/libraries/AaveV4TempoSafeBatch.sol';
import {IAccessManagerEnumerable} from 'src/access/interfaces/IAccessManagerEnumerable.sol';
import {ERC1967Utils} from 'src/dependencies/openzeppelin/ERC1967Utils.sol';
import {IAccessManaged} from 'src/dependencies/openzeppelin/IAccessManaged.sol';
import {IERC20Metadata} from 'src/dependencies/openzeppelin/IERC20Metadata.sol';
import {Ownable} from 'src/dependencies/openzeppelin/Ownable.sol';
import {Ownable2Step} from 'src/dependencies/openzeppelin/Ownable2Step.sol';
import {AaveV4AaveOracleBatch} from 'src/deployments/batches/AaveV4AaveOracleBatch.sol';
import {DeployConstants} from 'src/deployments/utils/libraries/DeployConstants.sol';
import {InputUtils} from 'src/deployments/utils/libraries/InputUtils.sol';
import {Roles} from 'src/deployments/utils/libraries/Roles.sol';
import {IAssetInterestRateStrategy} from 'src/hub/interfaces/IAssetInterestRateStrategy.sol';
import {IHub} from 'src/hub/interfaces/IHub.sol';
import {IPositionManagerBase} from 'src/position-manager/interfaces/IPositionManagerBase.sol';
import {IAaveOracle} from 'src/spoke/interfaces/IAaveOracle.sol';
import {IPriceFeed} from 'src/spoke/interfaces/IPriceFeed.sol';
import {ISpoke} from 'src/spoke/interfaces/ISpoke.sol';
import {ITokenizationSpoke} from 'src/spoke/interfaces/ITokenizationSpoke.sol';

/// @title AaveV4TempoVerification Library
/// @author Aave Labs
/// @notice Asserts the whole state of the Tempo market at a given point of its rollout, against the deploy
///         inputs and scripts/markets/tempo/config/config.json. Reverts on the first difference.
/// @dev The runs check themselves with it too: a run asserts the stage before it, then the stage it produces.
library AaveV4TempoVerification {
  Vm internal constant vm = Vm(address(uint160(uint256(keccak256('hevm cheat code')))));

  /// @dev In rollout order. `SafeRound1` and `Activated` are the Security Council's two transactions.
  enum Stage {
    DeployRun1,
    DeployRun2,
    DeployRun3,
    DeployRun4,
    ConfigureRun1,
    Configured,
    Relinquished,
    SafeRound1,
    Activated
  }

  error MissingCode(string what, address target);
  error UnexpectedCode(string what, address target);
  error UnexpectedAddress(string what, address actual, address expected);
  error UnexpectedUint(string what, uint256 actual, uint256 expected);
  error UnexpectedInt(string what, int256 actual, int256 expected);
  error UnexpectedFlag(string what, bool actual, bool expected);
  error UnexpectedString(string what, string actual, string expected);
  error UnexpectedBytes32(string what, bytes32 actual, bytes32 expected);
  error RoleNotHeld(uint64 role, address account);
  error RoleDelayed(uint64 role, address account, uint32 executionDelay);
  error RoleNotRelinquished(uint64 role, address account);
  error NonPositivePrice(string symbol, int256 answer);

  /// @param riskSteward Read at the `Activated` stage only.
  function verify(
    AaveV4TempoConfigInputs.Market memory m,
    Stage stage,
    address riskSteward
  ) internal view {
    verifyDeployment(m, stage);
    verifyRoleTargets(m, stage);
    verifyRoleMembers(m, stage, riskSteward);
    verifyOwners(m, stage);
    if (stage >= Stage.ConfigureRun1) {
      verifySpokeConfiguration(m);
      for (uint256 assetId; assetId < m.assets.length; ++assetId) {
        verifyAsset(m, stage, assetId);
      }
    }
    if (stage >= Stage.SafeRound1) {
      verifyAcl(m, stage, riskSteward);
    }
  }

  function verifyConfigEngine(
    AaveV4TempoConfigInputs.EngineContract[] memory contracts
  ) internal view {
    for (uint256 i; i < contracts.length; ++i) {
      _requireCode(contracts[i].name, contracts[i].addr);
      _requireBytes32({
        what: contracts[i].name,
        actual: contracts[i].addr.codehash,
        expected: contracts[i].codeHash
      });
    }
  }

  /// @dev A contract a later run creates must not be there yet: that run reverts if it is.
  function verifyDeployment(AaveV4TempoConfigInputs.Market memory m, Stage stage) internal view {
    AaveV4TempoAddresses.Addresses memory a = m.core;
    uint8 run = _deployRun(stage);
    InputUtils.FullDeployInputs memory inputs = AaveV4TempoConfigInputs.readDeployInputs();
    AaveV4TempoAddresses.Entry[] memory entries = AaveV4TempoAddresses.entries(a, inputs);
    for (uint256 i; i < entries.length; ++i) {
      if (entries[i].run <= run) {
        _requireCode(entries[i].name, entries[i].addr);
      } else {
        require(entries[i].addr.code.length == 0, UnexpectedCode(entries[i].name, entries[i].addr));
      }
    }

    _requireProxy({
      name: 'TreasurySpoke',
      proxy: a.run1.treasurySpoke,
      implementation: a.run1.treasurySpokeImplementation,
      proxyAdmin: a.run1.treasurySpokeProxyAdmin
    });
    _requireAuthority({
      name: 'HubConfigurator',
      managed: a.run1.hubConfigurator,
      expected: a.run1.accessManager
    });
    _requireAuthority({
      name: 'SpokeConfigurator',
      managed: a.run1.spokeConfigurator,
      expected: a.run1.accessManager
    });
    _requireUint({
      what: 'AaveOracle decimals',
      actual: IAaveOracle(a.run1.aaveOracle).decimals(),
      expected: DeployConstants.ORACLE_DECIMALS
    });
    _requireAddress({
      what: 'AaveOracleBatch owner',
      actual: AaveV4AaveOracleBatch(a.run1.aaveOracleBatch).OWNER(),
      expected: m.deployer
    });
    _requireAddress({
      what: 'AaveOracle spoke',
      actual: IAaveOracle(a.run1.aaveOracle).spoke(),
      expected: run >= 4 ? a.run3.spoke : address(0)
    });

    if (run >= 2) {
      _requireProxy({
        name: 'Hub',
        proxy: a.run2.hub,
        implementation: a.run1.hubImplementation,
        proxyAdmin: a.run2.hubProxyAdmin
      });
      _requireAuthority({name: 'Hub', managed: a.run2.hub, expected: a.run1.accessManager});
      _requireAddress({
        what: 'AssetInterestRateStrategy hub',
        actual: IAssetInterestRateStrategy(a.run2.irStrategy).HUB(),
        expected: a.run2.hub
      });
    }
    if (run >= 3) {
      _requireProxy({
        name: 'Spoke',
        proxy: a.run3.spoke,
        implementation: a.run2.spokeImplementation,
        proxyAdmin: a.run3.spokeProxyAdmin
      });
      _requireAuthority({name: 'Spoke', managed: a.run3.spoke, expected: a.run1.accessManager});
      _requireAddress({
        what: 'Spoke oracle',
        actual: ISpoke(a.run3.spoke).ORACLE(),
        expected: a.run1.aaveOracle
      });
      _requireUint({
        what: 'Spoke max user reserves',
        actual: ISpoke(a.run3.spoke).MAX_USER_RESERVES_LIMIT(),
        expected: AaveV4TempoAddresses.maxUserReservesLimit(inputs)
      });
    }
  }

  /// @dev The selector to role map, and the label of each role.
  function verifyRoleTargets(AaveV4TempoConfigInputs.Market memory m, Stage stage) internal view {
    AaveV4TempoAddresses.Addresses memory a = m.core;
    IAccessManagerEnumerable accessManager = IAccessManagerEnumerable(a.run1.accessManager);
    uint8 run = _deployRun(stage);
    uint64[9] memory roles = labelledRoles();

    _requireUint({
      what: 'role count',
      actual: accessManager.getRoleCount(),
      expected: run >= 2 ? roles.length : 0
    });
    for (uint256 i; i < roles.length; ++i) {
      (string memory label, bytes4[] memory selectors, address target, uint8 wiredInRun) = _role(
        a,
        roles[i]
      );
      if (run >= 2) {
        _requireString({
          what: label,
          actual: accessManager.getLabelOfRole(roles[i]),
          expected: label
        });
      }
      if (selectors.length == 0 || run < wiredInRun) {
        _requireUint({
          what: label,
          actual: accessManager.getRoleTargetCount(roles[i]),
          expected: 0
        });
        continue;
      }
      _requireUint({what: label, actual: accessManager.getRoleTargetCount(roles[i]), expected: 1});
      _requireAddress({
        what: label,
        actual: accessManager.getRoleTarget(roles[i], 0),
        expected: target
      });
      _requireUint({
        what: label,
        actual: accessManager.getRoleTargetSelectorCount(roles[i], target),
        expected: selectors.length
      });
      for (uint256 j; j < selectors.length; ++j) {
        _requireUint({
          what: label,
          actual: accessManager.getTargetFunctionRole(target, selectors[j]),
          expected: roles[i]
        });
      }
    }
  }

  /// @dev The exact members of each role, none with an execution delay.
  function verifyRoleMembers(
    AaveV4TempoConfigInputs.Market memory m,
    Stage stage,
    address riskSteward
  ) internal view {
    IAccessManagerEnumerable accessManager = IAccessManagerEnumerable(m.core.run1.accessManager);
    _requireMembers(
      accessManager,
      Roles.ACCESS_MANAGER_ADMIN_ROLE,
      expectedRoleMembers(m, stage, riskSteward, Roles.ACCESS_MANAGER_ADMIN_ROLE)
    );
    uint64[9] memory roles = labelledRoles();
    for (uint256 i; i < roles.length; ++i) {
      _requireMembers(
        accessManager,
        roles[i],
        expectedRoleMembers(m, stage, riskSteward, roles[i])
      );
    }

    if (stage >= Stage.Relinquished) {
      (bool isAdmin, ) = accessManager.hasRole(Roles.ACCESS_MANAGER_ADMIN_ROLE, m.deployer);
      require(!isAdmin, RoleNotRelinquished(Roles.ACCESS_MANAGER_ADMIN_ROLE, m.deployer));
      for (uint256 i; i < roles.length; ++i) {
        (bool isMember, ) = accessManager.hasRole(roles[i], m.deployer);
        require(!isMember, RoleNotRelinquished(roles[i], m.deployer));
      }
    }
  }

  /// @dev The deployer holds roles 0, 200 and 400 from configuration to the relinquish run. The risk steward
  ///      gets roles 200 and 400 from the activation payload.
  function expectedRoleMembers(
    AaveV4TempoConfigInputs.Market memory m,
    Stage stage,
    address riskSteward,
    uint64 role
  ) internal pure returns (address[] memory) {
    bool configured = stage >= Stage.ConfigureRun1;
    bool relinquished = stage >= Stage.Relinquished;
    address council = m.securityCouncil;
    address executor = m.securityCouncilExecutor;

    if (role == Roles.ACCESS_MANAGER_ADMIN_ROLE) {
      return relinquished ? _list(council, executor) : _list(m.deployer);
    }
    if (role == Roles.HUB_CONFIGURATOR_ROLE || role == Roles.SPOKE_CONFIGURATOR_ROLE) {
      address configurator = role == Roles.HUB_CONFIGURATOR_ROLE
        ? m.core.run1.hubConfigurator
        : m.core.run1.spokeConfigurator;
      if (relinquished) {
        return _list(configurator, council);
      }
      return configured ? _list(configurator) : new address[](0);
    }
    if (
      role == Roles.HUB_FEE_MINTER_ROLE ||
      role == Roles.HUB_DEFICIT_ELIMINATOR_ROLE ||
      role == Roles.SPOKE_USER_POSITION_UPDATER_ROLE
    ) {
      return relinquished ? _list(council) : new address[](0);
    }
    if (role == Roles.HUB_CONFIGURATOR_DOMAIN_ADMIN_ROLE) {
      if (stage == Stage.Activated) {
        return _list(executor, riskSteward);
      }
      if (relinquished) {
        return _list(executor);
      }
      return configured ? _list(m.deployer) : new address[](0);
    }
    if (role == Roles.SPOKE_CONFIGURATOR_DOMAIN_ADMIN_ROLE) {
      if (stage == Stage.Activated) {
        return _list(executor, council, riskSteward);
      }
      if (relinquished) {
        return _list(executor, council);
      }
      return configured ? _list(m.deployer) : new address[](0);
    }
    return new address[](0);
  }

  /// @dev Every ProxyAdmin moves to the Security Council in the relinquish run, in one step. The five
  ///      `Ownable2Step` contracts get it as pending owner there, and it accepts in its first transaction.
  function verifyOwners(AaveV4TempoConfigInputs.Market memory m, Stage stage) internal view {
    AaveV4TempoAddresses.Addresses memory a = m.core;
    uint8 run = _deployRun(stage);
    address proxyAdminOwner = stage >= Stage.Relinquished ? m.securityCouncil : m.deployer;

    _requireOwner({
      name: 'TreasurySpoke ProxyAdmin',
      ownable: a.run1.treasurySpokeProxyAdmin,
      expected: proxyAdminOwner
    });
    if (run >= 2) {
      _requireOwner({
        name: 'Hub ProxyAdmin',
        ownable: a.run2.hubProxyAdmin,
        expected: proxyAdminOwner
      });
    }
    if (run >= 3) {
      _requireOwner({
        name: 'Spoke ProxyAdmin',
        ownable: a.run3.spokeProxyAdmin,
        expected: proxyAdminOwner
      });
    }
    if (stage >= Stage.Configured) {
      for (uint256 i; i < m.assets.length; ++i) {
        if (m.assets[i].tokenize) {
          _requireOwner({
            name: string.concat(m.assets[i].symbol, ' TokenizationSpoke ProxyAdmin'),
            ownable: AaveV4TempoConfigInputs.tokenizationSpoke(m, m.assets[i]).proxyAdmin,
            expected: proxyAdminOwner
          });
        }
      }
    }

    address owner = stage >= Stage.SafeRound1 ? m.securityCouncil : m.deployer;
    address pendingOwner = stage == Stage.Relinquished ? m.securityCouncil : address(0);
    (string[5] memory names, address[5] memory ownables) = twoStepOwnables(m);
    for (uint256 i; i < ownables.length; ++i) {
      _requireOwner({name: names[i], ownable: ownables[i], expected: owner});
      _requireAddress({
        what: string.concat(names[i], ' pending owner'),
        actual: Ownable2Step(ownables[i]).pendingOwner(),
        expected: pendingOwner
      });
    }
  }

  function twoStepOwnables(
    AaveV4TempoConfigInputs.Market memory m
  ) internal pure returns (string[5] memory names, address[5] memory ownables) {
    names = [
      'TreasurySpoke',
      'SignatureGateway',
      'GiverPositionManager',
      'TakerPositionManager',
      'ConfigPositionManager'
    ];
    ownables = [
      m.core.run1.treasurySpoke,
      m.core.run1.signatureGateway,
      m.core.run1.giverPositionManager,
      m.core.run1.takerPositionManager,
      m.core.run1.configPositionManager
    ];
  }

  /// @dev The managers the Arc and Base markets registered on their Spokes.
  function positionManagers(
    AaveV4TempoConfigInputs.Market memory m
  ) internal pure returns (string[4] memory names, address[4] memory managers) {
    names = [
      'GiverPositionManager',
      'TakerPositionManager',
      'ConfigPositionManager',
      'SignatureGateway'
    ];
    managers = [
      m.core.run1.giverPositionManager,
      m.core.run1.takerPositionManager,
      m.core.run1.configPositionManager,
      m.core.run1.signatureGateway
    ];
  }

  function verifySpokeConfiguration(AaveV4TempoConfigInputs.Market memory m) internal view {
    ISpoke spoke = ISpoke(m.core.run3.spoke);
    ISpoke.LiquidationConfig memory expected = AaveV4TempoParameters.liquidationConfig();
    ISpoke.LiquidationConfig memory actual = spoke.getLiquidationConfig();
    _requireUint({
      what: 'targetHealthFactor',
      actual: actual.targetHealthFactor,
      expected: expected.targetHealthFactor
    });
    _requireUint({
      what: 'healthFactorForMaxBonus',
      actual: actual.healthFactorForMaxBonus,
      expected: expected.healthFactorForMaxBonus
    });
    _requireUint({
      what: 'liquidationBonusFactor',
      actual: actual.liquidationBonusFactor,
      expected: expected.liquidationBonusFactor
    });

    (string[4] memory names, address[4] memory managers) = positionManagers(m);
    for (uint256 i; i < managers.length; ++i) {
      _requireFlag({
        what: string.concat(names[i], ' active on the Spoke'),
        actual: spoke.isPositionManagerActive(managers[i]),
        expected: true
      });
      _requireFlag({
        what: string.concat('Spoke registered on ', names[i]),
        actual: IPositionManagerBase(managers[i]).isSpokeRegistered(address(spoke)),
        expected: true
      });
    }

    _requireUint({
      what: 'Hub asset count',
      actual: IHub(m.core.run2.hub).getAssetCount(),
      expected: m.assets.length
    });
    _requireUint({
      what: 'Spoke reserve count',
      actual: spoke.getReserveCount(),
      expected: m.assets.length
    });
  }

  /// @dev What can be read before the asset is listed: the token and its price source.
  function verifyListable(AaveV4TempoConfigInputs.Asset memory asset) internal view {
    string memory symbol = asset.symbol;
    _requireCode(symbol, asset.underlying);
    _requireUint({
      what: string.concat(symbol, ' decimals'),
      actual: IERC20Metadata(asset.underlying).decimals(),
      expected: asset.decimals
    });
    _requireString({
      what: string.concat(symbol, ' symbol'),
      actual: IERC20Metadata(asset.underlying).symbol(),
      expected: symbol
    });

    _requireCode(string.concat(symbol, ' price source'), asset.priceSource);
    _requireUint({
      what: string.concat(symbol, ' price source decimals'),
      actual: IPriceFeed(asset.priceSource).decimals(),
      expected: DeployConstants.ORACLE_DECIMALS
    });
    int256 answer = IPriceFeed(asset.priceSource).latestAnswer();
    require(answer > 0, NonPositivePrice(symbol, answer));
    if (asset.fixedPrice != 0) {
      _requireInt({
        what: string.concat(symbol, ' fixed price'),
        actual: answer,
        expected: asset.fixedPrice
      });
    }
  }

  function verifyAsset(
    AaveV4TempoConfigInputs.Market memory m,
    Stage stage,
    uint256 assetId
  ) internal view {
    AaveV4TempoConfigInputs.Asset memory asset = m.assets[assetId];
    verifyListable(asset);
    _verifyHubAsset(m, asset, assetId);
    _verifyHubSpokes(m, asset, assetId, stage);
    _verifyReserve(m, asset, assetId);
    if (asset.tokenize) {
      _verifyTokenizationSpoke(m, asset, assetId, stage);
    }
  }

  /// @dev The Aave V3 ACL the risk steward reads, set up by the Security Council in its first transaction.
  function verifyAcl(
    AaveV4TempoConfigInputs.Market memory m,
    Stage stage,
    address riskSteward
  ) internal view {
    IACLManager aclManager = IACLManager(m.aclManager);
    _requireAddress({
      what: 'PoolAddressesProvider ACL manager',
      actual: IPoolAddressesProvider(m.poolAddressesProvider).getACLManager(),
      expected: m.aclManager
    });
    bytes32 defaultAdmin = aclManager.DEFAULT_ADMIN_ROLE();
    _requireFlag({
      what: 'ACL DEFAULT_ADMIN Security Council',
      actual: aclManager.hasRole(defaultAdmin, m.securityCouncil),
      expected: true
    });
    _requireFlag({
      what: 'ACL DEFAULT_ADMIN Security Council Executor',
      actual: aclManager.hasRole(defaultAdmin, m.securityCouncilExecutor),
      expected: true
    });
    _requireFlag({
      what: 'ACL RISK_ADMIN Security Council',
      actual: aclManager.isRiskAdmin(m.securityCouncil),
      expected: true
    });

    if (stage == Stage.Activated) {
      _requireCode('risk steward', riskSteward);
      _requireOwner({
        name: 'risk steward',
        ownable: riskSteward,
        expected: m.securityCouncilExecutor
      });
      _requireFlag({
        what: 'ACL RISK_ADMIN risk steward',
        actual: aclManager.isRiskAdmin(riskSteward),
        expected: true
      });
    }
  }

  function _verifyHubAsset(
    AaveV4TempoConfigInputs.Market memory m,
    AaveV4TempoConfigInputs.Asset memory asset,
    uint256 assetId
  ) private view {
    string memory symbol = asset.symbol;
    IHub hub = IHub(m.core.run2.hub);

    _requireUint({
      what: string.concat(symbol, ' asset id'),
      actual: hub.getAssetId(asset.underlying),
      expected: assetId
    });
    (address underlying, uint8 decimals) = hub.getAssetUnderlyingAndDecimals(assetId);
    _requireAddress({
      what: string.concat(symbol, ' underlying'),
      actual: underlying,
      expected: asset.underlying
    });
    _requireUint({
      what: string.concat(symbol, ' Hub decimals'),
      actual: decimals,
      expected: asset.decimals
    });

    IHub.AssetConfig memory assetConfig = hub.getAssetConfig(assetId);
    _requireAddress({
      what: string.concat(symbol, ' feeReceiver'),
      actual: assetConfig.feeReceiver,
      expected: m.core.run1.treasurySpoke
    });
    _requireUint({
      what: string.concat(symbol, ' liquidityFee'),
      actual: assetConfig.liquidityFee,
      expected: asset.liquidityFee
    });
    _requireAddress({
      what: string.concat(symbol, ' irStrategy'),
      actual: assetConfig.irStrategy,
      expected: m.core.run2.irStrategy
    });
    _requireAddress({
      what: string.concat(symbol, ' reinvestmentController'),
      actual: assetConfig.reinvestmentController,
      expected: address(0)
    });

    IAssetInterestRateStrategy.InterestRateData memory rate = IAssetInterestRateStrategy(
      m.core.run2.irStrategy
    ).getInterestRateData(assetId);
    _requireUint({
      what: string.concat(symbol, ' optimalUsageRatio'),
      actual: rate.optimalUsageRatio,
      expected: asset.optimalUsageRatio
    });
    _requireUint({
      what: string.concat(symbol, ' baseDrawnRate'),
      actual: rate.baseDrawnRate,
      expected: asset.baseDrawnRate
    });
    _requireUint({
      what: string.concat(symbol, ' rateGrowthBeforeOptimal'),
      actual: rate.rateGrowthBeforeOptimal,
      expected: asset.rateGrowthBeforeOptimal
    });
    _requireUint({
      what: string.concat(symbol, ' rateGrowthAfterOptimal'),
      actual: rate.rateGrowthAfterOptimal,
      expected: asset.rateGrowthAfterOptimal
    });
  }

  /// @dev The Hub registers the fee receiver of an asset as a spoke with the maximum add cap when it lists it.
  function _verifyHubSpokes(
    AaveV4TempoConfigInputs.Market memory m,
    AaveV4TempoConfigInputs.Asset memory asset,
    uint256 assetId,
    Stage stage
  ) private view {
    IHub hub = IHub(m.core.run2.hub);
    bool halted = stage < Stage.Activated;

    _requireUint({
      what: string.concat(asset.symbol, ' spoke count'),
      actual: hub.getSpokeCount(assetId),
      expected: asset.tokenize && stage >= Stage.Configured ? 3 : 2
    });
    _requireSpokeConfig({
      name: string.concat(asset.symbol, ' TreasurySpoke'),
      actual: hub.getSpokeConfig(assetId, m.core.run1.treasurySpoke),
      expected: IHub.SpokeConfig({
        addCap: hub.MAX_ALLOWED_SPOKE_CAP(),
        drawCap: 0,
        riskPremiumThreshold: 0,
        active: true,
        halted: halted
      })
    });
    _requireSpokeConfig({
      name: string.concat(asset.symbol, ' Spoke'),
      actual: hub.getSpokeConfig(assetId, m.core.run3.spoke),
      expected: IHub.SpokeConfig({
        addCap: asset.addCap,
        drawCap: asset.drawCap,
        riskPremiumThreshold: asset.riskPremiumThreshold,
        active: true,
        halted: halted
      })
    });
  }

  function _verifyReserve(
    AaveV4TempoConfigInputs.Market memory m,
    AaveV4TempoConfigInputs.Asset memory asset,
    uint256 assetId
  ) private view {
    string memory symbol = asset.symbol;
    ISpoke spoke = ISpoke(m.core.run3.spoke);

    _requireUint({
      what: string.concat(symbol, ' reserve id'),
      actual: spoke.getReserveId(m.core.run2.hub, assetId),
      expected: assetId
    });
    ISpoke.Reserve memory reserve = spoke.getReserve(assetId);
    _requireAddress({
      what: string.concat(symbol, ' reserve underlying'),
      actual: reserve.underlying,
      expected: asset.underlying
    });
    _requireAddress({
      what: string.concat(symbol, ' reserve hub'),
      actual: address(reserve.hub),
      expected: m.core.run2.hub
    });
    _requireUint({
      what: string.concat(symbol, ' reserve asset id'),
      actual: reserve.assetId,
      expected: assetId
    });
    _requireUint({
      what: string.concat(symbol, ' reserve decimals'),
      actual: reserve.decimals,
      expected: asset.decimals
    });
    _requireUint({
      what: string.concat(symbol, ' dynamic config key'),
      actual: reserve.dynamicConfigKey,
      expected: 0
    });

    ISpoke.ReserveConfig memory config = spoke.getReserveConfig(assetId);
    _requireUint({
      what: string.concat(symbol, ' collateralRisk'),
      actual: config.collateralRisk,
      expected: AaveV4TempoParameters.COLLATERAL_RISK
    });
    _requireFlag({what: string.concat(symbol, ' paused'), actual: config.paused, expected: false});
    _requireFlag({what: string.concat(symbol, ' frozen'), actual: config.frozen, expected: false});
    _requireFlag({
      what: string.concat(symbol, ' borrowable'),
      actual: config.borrowable,
      expected: asset.borrowable
    });
    _requireFlag({
      what: string.concat(symbol, ' receiveSharesEnabled'),
      actual: config.receiveSharesEnabled,
      expected: asset.receiveSharesEnabled
    });

    ISpoke.DynamicReserveConfig memory dynamicConfig = spoke.getDynamicReserveConfig(assetId, 0);
    _requireUint({
      what: string.concat(symbol, ' collateralFactor'),
      actual: dynamicConfig.collateralFactor,
      expected: asset.collateralFactor
    });
    _requireUint({
      what: string.concat(symbol, ' maxLiquidationBonus'),
      actual: dynamicConfig.maxLiquidationBonus,
      expected: asset.maxLiquidationBonus
    });
    _requireUint({
      what: string.concat(symbol, ' liquidationFee'),
      actual: dynamicConfig.liquidationFee,
      expected: asset.liquidationFee
    });

    _requireAddress({
      what: string.concat(symbol, ' price source'),
      actual: IAaveOracle(m.core.run1.aaveOracle).getReserveSource(assetId),
      expected: asset.priceSource
    });
  }

  function _verifyTokenizationSpoke(
    AaveV4TempoConfigInputs.Market memory m,
    AaveV4TempoConfigInputs.Asset memory asset,
    uint256 assetId,
    Stage stage
  ) private view {
    string memory name = string.concat(asset.symbol, ' TokenizationSpoke');
    IHub hub = IHub(m.core.run2.hub);
    AaveV4TempoConfigInputs.TokenizationSpoke memory t = AaveV4TempoConfigInputs.tokenizationSpoke(
      m,
      asset
    );

    if (stage < Stage.Configured) {
      require(t.proxy.code.length == 0, UnexpectedCode(name, t.proxy));
      _requireFlag({
        what: string.concat(name, ' listed'),
        actual: hub.isSpokeListed(assetId, t.proxy),
        expected: false
      });
      return;
    }

    _requireCode(string.concat(name, ' implementation'), t.implementation);
    _requireProxy({
      name: name,
      proxy: t.proxy,
      implementation: t.implementation,
      proxyAdmin: t.proxyAdmin
    });
    ITokenizationSpoke spoke = ITokenizationSpoke(t.proxy);
    _requireAddress({
      what: string.concat(name, ' hub'),
      actual: spoke.hub(),
      expected: address(hub)
    });
    _requireAddress({
      what: string.concat(name, ' asset'),
      actual: spoke.asset(),
      expected: asset.underlying
    });
    _requireUint({
      what: string.concat(name, ' asset id'),
      actual: spoke.assetId(),
      expected: assetId
    });
    _requireString({
      what: string.concat(name, ' name'),
      actual: spoke.name(),
      expected: AaveV4TempoParameters.tokenizationShareName(asset.symbol)
    });
    _requireString({
      what: string.concat(name, ' symbol'),
      actual: spoke.symbol(),
      expected: AaveV4TempoParameters.tokenizationShareSymbol(asset.symbol)
    });
    _requireUint({
      what: string.concat(name, ' decimals'),
      actual: spoke.decimals(),
      expected: asset.decimals
    });

    _requireSpokeConfig({
      name: name,
      actual: hub.getSpokeConfig(assetId, t.proxy),
      expected: IHub.SpokeConfig({
        addCap: asset.tokenizationAddCap,
        drawCap: AaveV4TempoParameters.TOKENIZATION_DRAW_CAP,
        riskPremiumThreshold: AaveV4TempoParameters.TOKENIZATION_RISK_PREMIUM_THRESHOLD,
        active: true,
        // the activation leaves it halted as a precaution, the Security Council enables it later
        halted: true
      })
    });
  }

  function _deployRun(Stage stage) private pure returns (uint8) {
    return stage >= Stage.DeployRun4 ? 4 : uint8(stage) + 1;
  }

  /// @dev Every role but the AccessManager admin role, which has no label.
  function labelledRoles() internal pure returns (uint64[9] memory) {
    return
      [
        Roles.HUB_DOMAIN_ADMIN_ROLE,
        Roles.HUB_CONFIGURATOR_ROLE,
        Roles.HUB_FEE_MINTER_ROLE,
        Roles.HUB_DEFICIT_ELIMINATOR_ROLE,
        Roles.HUB_CONFIGURATOR_DOMAIN_ADMIN_ROLE,
        Roles.SPOKE_DOMAIN_ADMIN_ROLE,
        Roles.SPOKE_CONFIGURATOR_ROLE,
        Roles.SPOKE_USER_POSITION_UPDATER_ROLE,
        Roles.SPOKE_CONFIGURATOR_DOMAIN_ADMIN_ROLE
      ];
  }

  /// @dev wiredInRun The deploy run that maps the selectors of `target` to the role.
  function _role(
    AaveV4TempoAddresses.Addresses memory a,
    uint64 role
  )
    private
    pure
    returns (string memory label, bytes4[] memory selectors, address target, uint8 wiredInRun)
  {
    if (role == Roles.HUB_DOMAIN_ADMIN_ROLE) {
      return ('HUB_DOMAIN_ADMIN_ROLE', new bytes4[](0), address(0), 0);
    } else if (role == Roles.HUB_CONFIGURATOR_ROLE) {
      return ('HUB_CONFIGURATOR_ROLE', Roles.getHubConfiguratorRoleSelectors(), a.run2.hub, 3);
    } else if (role == Roles.HUB_FEE_MINTER_ROLE) {
      return ('HUB_FEE_MINTER_ROLE', Roles.getHubFeeMinterRoleSelectors(), a.run2.hub, 3);
    } else if (role == Roles.HUB_DEFICIT_ELIMINATOR_ROLE) {
      return (
        'HUB_DEFICIT_ELIMINATOR_ROLE',
        Roles.getHubDeficitEliminatorRoleSelectors(),
        a.run2.hub,
        3
      );
    } else if (role == Roles.HUB_CONFIGURATOR_DOMAIN_ADMIN_ROLE) {
      return (
        'HUB_CONFIGURATOR_DOMAIN_ADMIN_ROLE',
        Roles.getHubConfiguratorDomainAdminRoleSelectors(),
        a.run1.hubConfigurator,
        2
      );
    } else if (role == Roles.SPOKE_DOMAIN_ADMIN_ROLE) {
      return ('SPOKE_DOMAIN_ADMIN_ROLE', new bytes4[](0), address(0), 0);
    } else if (role == Roles.SPOKE_CONFIGURATOR_ROLE) {
      return (
        'SPOKE_CONFIGURATOR_ROLE',
        Roles.getSpokeConfiguratorRoleSelectors(),
        a.run3.spoke,
        4
      );
    } else if (role == Roles.SPOKE_USER_POSITION_UPDATER_ROLE) {
      return (
        'SPOKE_USER_POSITION_UPDATER_ROLE',
        Roles.getSpokePositionUpdaterRoleSelectors(),
        a.run3.spoke,
        4
      );
    }
    return (
      'SPOKE_CONFIGURATOR_DOMAIN_ADMIN_ROLE',
      Roles.getSpokeConfiguratorDomainAdminRoleSelectors(),
      a.run1.spokeConfigurator,
      2
    );
  }

  function _requireMembers(
    IAccessManagerEnumerable accessManager,
    uint64 role,
    address[] memory members
  ) private view {
    _requireUint({
      what: string.concat('members of role ', vm.toString(uint256(role))),
      actual: accessManager.getRoleMemberCount(role),
      expected: members.length
    });
    for (uint256 i; i < members.length; ++i) {
      (bool isMember, uint32 executionDelay) = accessManager.hasRole(role, members[i]);
      require(isMember, RoleNotHeld(role, members[i]));
      require(executionDelay == 0, RoleDelayed(role, members[i], executionDelay));
    }
  }

  function _requireProxy(
    string memory name,
    address proxy,
    address implementation,
    address proxyAdmin
  ) private view {
    _requireAddress({
      what: string.concat(name, ' implementation'),
      actual: address(uint160(uint256(vm.load(proxy, ERC1967Utils.IMPLEMENTATION_SLOT)))),
      expected: implementation
    });
    _requireAddress({
      what: string.concat(name, ' ProxyAdmin'),
      actual: address(uint160(uint256(vm.load(proxy, ERC1967Utils.ADMIN_SLOT)))),
      expected: proxyAdmin
    });
  }

  function _requireSpokeConfig(
    string memory name,
    IHub.SpokeConfig memory actual,
    IHub.SpokeConfig memory expected
  ) private pure {
    _requireUint({
      what: string.concat(name, ' addCap'),
      actual: actual.addCap,
      expected: expected.addCap
    });
    _requireUint({
      what: string.concat(name, ' drawCap'),
      actual: actual.drawCap,
      expected: expected.drawCap
    });
    _requireUint({
      what: string.concat(name, ' riskPremiumThreshold'),
      actual: actual.riskPremiumThreshold,
      expected: expected.riskPremiumThreshold
    });
    _requireFlag({
      what: string.concat(name, ' active'),
      actual: actual.active,
      expected: expected.active
    });
    _requireFlag({
      what: string.concat(name, ' halted'),
      actual: actual.halted,
      expected: expected.halted
    });
  }

  function _requireAuthority(string memory name, address managed, address expected) private view {
    _requireAddress({
      what: string.concat(name, ' authority'),
      actual: IAccessManaged(managed).authority(),
      expected: expected
    });
  }

  function _requireOwner(string memory name, address ownable, address expected) private view {
    _requireCode(name, ownable);
    _requireAddress({
      what: string.concat(name, ' owner'),
      actual: Ownable(ownable).owner(),
      expected: expected
    });
  }

  function _requireCode(string memory what, address target) private view {
    require(target.code.length > 0, MissingCode(what, target));
  }

  function _requireAddress(string memory what, address actual, address expected) private pure {
    require(actual == expected, UnexpectedAddress(what, actual, expected));
  }

  function _requireUint(string memory what, uint256 actual, uint256 expected) private pure {
    require(actual == expected, UnexpectedUint(what, actual, expected));
  }

  function _requireInt(string memory what, int256 actual, int256 expected) private pure {
    require(actual == expected, UnexpectedInt(what, actual, expected));
  }

  function _requireFlag(string memory what, bool actual, bool expected) private pure {
    require(actual == expected, UnexpectedFlag(what, actual, expected));
  }

  function _requireString(
    string memory what,
    string memory actual,
    string memory expected
  ) private pure {
    require(
      keccak256(bytes(actual)) == keccak256(bytes(expected)),
      UnexpectedString(what, actual, expected)
    );
  }

  function _requireBytes32(string memory what, bytes32 actual, bytes32 expected) private pure {
    require(actual == expected, UnexpectedBytes32(what, actual, expected));
  }

  function _list(address a) private pure returns (address[] memory list) {
    list = new address[](1);
    list[0] = a;
  }

  function _list(address a, address b) private pure returns (address[] memory list) {
    list = new address[](2);
    (list[0], list[1]) = (a, b);
  }

  function _list(address a, address b, address c) private pure returns (address[] memory list) {
    list = new address[](3);
    (list[0], list[1], list[2]) = (a, b, c);
  }
}
