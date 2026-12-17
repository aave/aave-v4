// SPDX-License-Identifier: LicenseRef-BUSL
pragma solidity ^0.8.0;

import {Vm} from 'forge-std/Vm.sol';
import {AaveV4TempoAddresses} from 'scripts/markets/tempo/libraries/AaveV4TempoAddresses.sol';
import {AaveV4TempoParameters} from 'scripts/markets/tempo/libraries/AaveV4TempoParameters.sol';
import {SafeCast} from 'src/dependencies/openzeppelin/SafeCast.sol';
import {TransparentUpgradeableProxy} from 'src/dependencies/openzeppelin/TransparentUpgradeableProxy.sol';
import {ITokenizationSpokeInstance} from 'src/deployments/utils/interfaces/ITokenizationSpokeInstance.sol';
import {BytecodeHelper} from 'src/deployments/utils/libraries/BytecodeHelper.sol';
import {Create2Utils} from 'src/deployments/utils/libraries/Create2Utils.sol';
import {InputUtils} from 'src/deployments/utils/libraries/InputUtils.sol';
import {TokenizationSpokeInstance} from 'src/spoke/instances/TokenizationSpokeInstance.sol';

/// @title AaveV4TempoConfigInputs Library
/// @author Aave Labs
/// @notice Reads the Tempo market inputs: scripts/markets/tempo/config/deploy.json for the deployment and
///         scripts/markets/tempo/config/config.json for everything configured or handed over after it.
/// @dev The market addresses are recomputed from the deploy inputs, never read from a run report.
library AaveV4TempoConfigInputs {
  using SafeCast for uint256;

  Vm internal constant vm = Vm(address(uint160(uint256(keccak256('hevm cheat code')))));

  string internal constant DEPLOY_CONFIG_PATH = 'scripts/markets/tempo/config/deploy.json';
  string internal constant CONFIG_PATH = 'scripts/markets/tempo/config/config.json';

  /// @dev fixedPrice The exact answer the price source must give, zero for a live feed.
  /// @dev tokenizationAddCap The add cap of the asset's TokenizationSpoke, read only when `tokenize` is true.
  struct Asset {
    string symbol;
    address underlying;
    uint8 decimals;
    address priceSource;
    int256 fixedPrice;
    uint16 liquidityFee;
    uint16 optimalUsageRatio;
    uint32 baseDrawnRate;
    uint32 rateGrowthBeforeOptimal;
    uint32 rateGrowthAfterOptimal;
    uint40 addCap;
    uint40 drawCap;
    uint24 riskPremiumThreshold;
    uint16 collateralFactor;
    uint32 maxLiquidationBonus;
    uint16 liquidationFee;
    bool borrowable;
    bool receiveSharesEnabled;
    bool tokenize;
    uint40 tokenizationAddCap;
  }

  /// @dev assets In listing order: the index of an asset is its Hub asset id and its Spoke reserve id.
  struct Market {
    address deployer;
    address securityCouncil;
    address securityCouncilExecutor;
    address aclManager;
    address poolAddressesProvider;
    address proxyAdminOwner;
    AaveV4TempoAddresses.Addresses core;
    Asset[] assets;
  }

  struct TokenizationSpoke {
    bytes32 salt;
    address implementation;
    address proxy;
    address proxyAdmin;
  }

  struct EngineContract {
    string name;
    string artifact;
    address addr;
    bytes32 codeHash;
  }

  function readDeployer() internal view returns (address) {
    return vm.parseJsonAddress(vm.readFile(DEPLOY_CONFIG_PATH), '.deployer');
  }

  /// @dev The admin fields stay zero: they are only read when `grantRoles` is true, which no run supports.
  function readDeployInputs() internal view returns (InputUtils.FullDeployInputs memory inputs) {
    string memory json = vm.readFile(DEPLOY_CONFIG_PATH);

    uint256[] memory rawLimits = vm.parseJsonUintArray(json, '.spokeMaxReservesLimits');
    inputs.spokeMaxReservesLimits = new uint16[](rawLimits.length);
    for (uint256 i; i < rawLimits.length; ++i) {
      inputs.spokeMaxReservesLimits[i] = rawLimits[i].toUint16();
    }

    inputs.proxyAdminOwner = vm.parseJsonAddress(json, '.proxyAdminOwner');
    inputs.treasurySpokeOwner = vm.parseJsonAddress(json, '.treasurySpokeOwner');
    inputs.gatewayOwner = vm.parseJsonAddress(json, '.gatewayOwner');
    inputs.positionManagerOwner = vm.parseJsonAddress(json, '.positionManagerOwner');
    inputs.nativeWrapper = vm.parseJsonAddress(json, '.nativeWrapper');
    inputs.deployNativeTokenGateway = vm.parseJsonBool(json, '.deployNativeTokenGateway');
    inputs.deploySignatureGateway = vm.parseJsonBool(json, '.deploySignatureGateway');
    inputs.deployPositionManagers = vm.parseJsonBool(json, '.deployPositionManagers');
    inputs.grantRoles = vm.parseJsonBool(json, '.grantRoles');
    inputs.hubLabels = vm.parseJsonStringArray(json, '.hubLabels');
    inputs.spokeLabels = vm.parseJsonStringArray(json, '.spokeLabels');
    inputs.salt = vm.parseJsonBytes32(json, '.salt');
  }

  function readMarket() internal view returns (Market memory market) {
    string memory json = vm.readFile(CONFIG_PATH);
    InputUtils.FullDeployInputs memory inputs = readDeployInputs();

    market.deployer = readDeployer();
    market.securityCouncil = vm.parseJsonAddress(json, '.securityCouncil');
    market.securityCouncilExecutor = vm.parseJsonAddress(json, '.securityCouncilExecutor');
    market.aclManager = vm.parseJsonAddress(json, '.aclManager');
    market.poolAddressesProvider = vm.parseJsonAddress(json, '.poolAddressesProvider');
    market.proxyAdminOwner = inputs.proxyAdminOwner;
    market.core = AaveV4TempoAddresses.predict({
      deployer: market.deployer,
      inputs: inputs,
      hubBytecode: BytecodeHelper.getHubBytecode(),
      spokeBytecode: BytecodeHelper.getSpokeBytecode()
    });

    uint256 count;
    while (vm.keyExistsJson(json, _path('.assets', count))) {
      ++count;
    }
    market.assets = new Asset[](count);
    for (uint256 i; i < count; ++i) {
      market.assets[i] = _readAsset(json, _path('.assets', i));
    }
  }

  /// @dev In deployment order: a library is listed before the contract linked to it.
  function readEngineContracts() internal view returns (EngineContract[] memory contracts) {
    string memory json = vm.readFile(CONFIG_PATH);

    uint256 count;
    while (vm.keyExistsJson(json, _path('.configEngine.contracts', count))) {
      ++count;
    }
    contracts = new EngineContract[](count);
    for (uint256 i; i < count; ++i) {
      string memory path = _path('.configEngine.contracts', i);
      contracts[i] = EngineContract({
        name: vm.parseJsonString(json, string.concat(path, '.name')),
        artifact: vm.parseJsonString(json, string.concat(path, '.artifact')),
        addr: vm.parseJsonAddress(json, string.concat(path, '.address')),
        codeHash: vm.parseJsonBytes32(json, string.concat(path, '.codeHash'))
      });
    }
  }

  function readEngineSalt() internal view returns (bytes32) {
    return vm.parseJsonBytes32(vm.readFile(CONFIG_PATH), '.configEngine.salt');
  }

  /// @dev The address of the proxy follows from the Hub, the underlying, the ProxyAdmin owner and the share
  ///      name and symbol, the last two being built from the symbol in the config.
  function tokenizationSpoke(
    Market memory market,
    Asset memory asset
  ) internal pure returns (TokenizationSpoke memory t) {
    address hub = market.core.run2.hub;
    t.salt = AaveV4TempoParameters.tokenizationSalt({hub: hub, underlying: asset.underlying});
    t.implementation = Create2Utils.computeCreate2Address(
      t.salt,
      abi.encodePacked(
        type(TokenizationSpokeInstance).creationCode,
        abi.encode(hub, asset.underlying)
      )
    );
    t.proxy = Create2Utils.computeCreate2Address(
      t.salt,
      abi.encodePacked(
        type(TransparentUpgradeableProxy).creationCode,
        abi.encode(
          t.implementation,
          market.proxyAdminOwner,
          abi.encodeCall(
            ITokenizationSpokeInstance.initialize,
            (
              AaveV4TempoParameters.tokenizationShareName(asset.symbol),
              AaveV4TempoParameters.tokenizationShareSymbol(asset.symbol)
            )
          )
        )
      )
    );
    // the proxy creates its ProxyAdmin in its constructor, with its first nonce
    t.proxyAdmin = vm.computeCreateAddress({deployer: t.proxy, nonce: 1});
  }

  function _readAsset(
    string memory json,
    string memory path
  ) private pure returns (Asset memory asset) {
    asset.symbol = vm.parseJsonString(json, string.concat(path, '.symbol'));
    asset.underlying = vm.parseJsonAddress(json, string.concat(path, '.underlying'));
    asset.decimals = _uint(json, path, 'decimals').toUint8();
    asset.priceSource = vm.parseJsonAddress(json, string.concat(path, '.priceSource'));
    asset.fixedPrice = vm.parseJsonInt(json, string.concat(path, '.fixedPrice'));

    asset.liquidityFee = _uint(json, path, 'liquidityFee').toUint16();
    asset.optimalUsageRatio = _uint(json, path, 'optimalUsageRatio').toUint16();
    asset.baseDrawnRate = _uint(json, path, 'baseDrawnRate').toUint32();
    asset.rateGrowthBeforeOptimal = _uint(json, path, 'rateGrowthBeforeOptimal').toUint32();
    asset.rateGrowthAfterOptimal = _uint(json, path, 'rateGrowthAfterOptimal').toUint32();

    asset.addCap = _uint(json, path, 'addCap').toUint40();
    asset.drawCap = _uint(json, path, 'drawCap').toUint40();
    asset.riskPremiumThreshold = _uint(json, path, 'riskPremiumThreshold').toUint24();

    asset.collateralFactor = _uint(json, path, 'collateralFactor').toUint16();
    asset.maxLiquidationBonus = _uint(json, path, 'maxLiquidationBonus').toUint32();
    asset.liquidationFee = _uint(json, path, 'liquidationFee').toUint16();
    asset.borrowable = vm.parseJsonBool(json, string.concat(path, '.borrowable'));
    asset.receiveSharesEnabled = vm.parseJsonBool(
      json,
      string.concat(path, '.receiveSharesEnabled')
    );

    asset.tokenize = vm.parseJsonBool(json, string.concat(path, '.tokenize'));
    asset.tokenizationAddCap = _uint(json, path, 'tokenizationAddCap').toUint40();
  }

  function _uint(
    string memory json,
    string memory path,
    string memory field
  ) private pure returns (uint256) {
    return vm.parseJsonUint(json, string.concat(path, '.', field));
  }

  function _path(string memory array, uint256 index) private pure returns (string memory) {
    return string.concat(array, '[', vm.toString(index), ']');
  }
}
