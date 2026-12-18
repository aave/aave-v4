// SPDX-License-Identifier: LicenseRef-BUSL
pragma solidity ^0.8.0;

import {AaveV4TempoRunBase} from 'scripts/markets/tempo/AaveV4TempoRunBase.sol';
import {AaveV4TempoConfigInputs} from 'scripts/markets/tempo/libraries/AaveV4TempoConfigInputs.sol';
import {AaveV4TempoConfiguration} from 'scripts/markets/tempo/libraries/AaveV4TempoConfiguration.sol';
import {AaveV4TempoParameters} from 'scripts/markets/tempo/libraries/AaveV4TempoParameters.sol';
import {AaveV4TempoVerification} from 'scripts/markets/tempo/libraries/AaveV4TempoVerification.sol';
import {AaveV4TokenizationSpokeBatch} from 'src/deployments/batches/AaveV4TokenizationSpokeBatch.sol';
import {Logger} from 'src/deployments/utils/Logger.sol';
import {MetadataLogger} from 'src/deployments/utils/MetadataLogger.sol';
import {IHub} from 'src/hub/interfaces/IHub.sol';
import {IMulticall} from 'src/interfaces/IMulticall.sol';
import {IPositionManagerBase} from 'src/position-manager/interfaces/IPositionManagerBase.sol';

/// @title AaveV4ConfigureTempo
/// @author Aave Labs
/// @notice Configures the Tempo market from scripts/markets/tempo/config/config.json in two runs, `run1()` then
///         `run2()`, and leaves every asset halted.
/// @dev `run1()` lists the assets and halts them, `run2()` deploys the TokenizationSpokes and registers them
///      halted. They are two runs because a TokenizationSpoke reads its asset off the Hub when it is created,
///      so its creation cannot be estimated before the asset is listed.
contract AaveV4ConfigureTempo is AaveV4TempoRunBase {
  error AlreadyListed(uint256 assetCount);
  error AssetsNotListed(uint256 assetCount, uint256 expected);
  error AlreadyDeployed(string name, address deployed);

  function run1() external {
    AaveV4TempoConfigInputs.Market memory m = AaveV4TempoConfigInputs.readMarket();
    MetadataLogger logger = _startRun(m.deployer);

    AaveV4TempoVerification.verifyDeployment(m, AaveV4TempoVerification.Stage.DeployRun4);
    uint256 assetCount = IHub(m.core.run2.hub).getAssetCount();
    require(assetCount == 0, AlreadyListed(assetCount));
    AaveV4TempoVerification.verify(m, AaveV4TempoVerification.Stage.DeployRun4, address(0));

    _appendSummary(
      'Tempo configure run 1 of 2: roles, liquidation config, position managers, assets'
    );
    for (uint256 i; i < m.assets.length; ++i) {
      AaveV4TempoVerification.verifyListable(m.assets[i]);
      _appendSummary(
        string.concat(
          '  ',
          m.assets[i].symbol,
          ': ',
          vm.toString(m.assets[i].underlying),
          ', price source ',
          vm.toString(m.assets[i].priceSource)
        )
      );
    }
    _appendSummary('  every asset is halted in the transaction that lists it');
    _confirm();

    IMulticall(m.core.run1.accessManager).multicall(AaveV4TempoConfiguration.listingCalls(m));
    (, address[4] memory managers) = AaveV4TempoVerification.positionManagers(m);
    for (uint256 i; i < managers.length; ++i) {
      IPositionManagerBase(managers[i]).registerSpoke({spoke: m.core.run3.spoke, registered: true});
    }
    vm.stopBroadcast();

    AaveV4TempoVerification.verify(m, AaveV4TempoVerification.Stage.ConfigureRun1, address(0));

    Logger.ValueEntry[] memory assetIds = new Logger.ValueEntry[](m.assets.length);
    Logger.AddressEntry[] memory priceSources = new Logger.AddressEntry[](m.assets.length);
    for (uint256 i; i < m.assets.length; ++i) {
      assetIds[i] = Logger.ValueEntry({label: m.assets[i].symbol, value: i});
      priceSources[i] = Logger.AddressEntry({
        label: m.assets[i].symbol,
        value: m.assets[i].priceSource
      });
    }
    logger.writeGroup('assetId', assetIds);
    logger.writeGroup('priceSource', priceSources);
    _finishRun(logger, 'tempo-configure-run1');
  }

  function run2() external {
    AaveV4TempoConfigInputs.Market memory m = AaveV4TempoConfigInputs.readMarket();
    MetadataLogger logger = _startRun(m.deployer);

    AaveV4TempoVerification.verifyDeployment(m, AaveV4TempoVerification.Stage.DeployRun4);
    uint256 assetCount = IHub(m.core.run2.hub).getAssetCount();
    require(assetCount == m.assets.length, AssetsNotListed(assetCount, m.assets.length));

    _appendSummary('Tempo configure run 2 of 2: TokenizationSpokes, then every asset halted again');
    for (uint256 i; i < m.assets.length; ++i) {
      if (!m.assets[i].tokenize) {
        continue;
      }
      string memory name = string.concat(m.assets[i].symbol, ' TokenizationSpoke');
      address proxy = AaveV4TempoConfigInputs.tokenizationSpoke(m, m.assets[i]).proxy;
      require(proxy.code.length == 0, AlreadyDeployed(name, proxy));
      _appendSummary(string.concat('  ', name, ': ', vm.toString(proxy)));
    }
    AaveV4TempoVerification.verify(m, AaveV4TempoVerification.Stage.ConfigureRun1, address(0));
    _confirm();

    for (uint256 i; i < m.assets.length; ++i) {
      if (m.assets[i].tokenize) {
        new AaveV4TokenizationSpokeBatch({
          hub_: m.core.run2.hub,
          underlying_: m.assets[i].underlying,
          proxyAdminOwner_: m.proxyAdminOwner,
          shareName_: AaveV4TempoParameters.tokenizationShareName(m.assets[i].symbol),
          shareSymbol_: AaveV4TempoParameters.tokenizationShareSymbol(m.assets[i].symbol),
          salt_: AaveV4TempoParameters.tokenizationSalt({
            hub: m.core.run2.hub,
            underlying: m.assets[i].underlying
          })
        });
      }
    }
    IMulticall(m.core.run1.accessManager).multicall(AaveV4TempoConfiguration.tokenizationCalls(m));
    vm.stopBroadcast();

    AaveV4TempoVerification.verify(m, AaveV4TempoVerification.Stage.Configured, address(0));

    _writeTokenizationSpokes(logger, m);
    _finishRun(logger, 'tempo-configure-run2');
  }

  function _writeTokenizationSpokes(
    MetadataLogger logger,
    AaveV4TempoConfigInputs.Market memory m
  ) private {
    uint256 count;
    for (uint256 i; i < m.assets.length; ++i) {
      if (m.assets[i].tokenize) {
        ++count;
      }
    }
    Logger.AddressEntry[] memory proxies = new Logger.AddressEntry[](count);
    Logger.AddressEntry[] memory implementations = new Logger.AddressEntry[](count);
    Logger.AddressEntry[] memory proxyAdmins = new Logger.AddressEntry[](count);
    uint256 n;
    for (uint256 i; i < m.assets.length; ++i) {
      if (!m.assets[i].tokenize) {
        continue;
      }
      string memory symbol = m.assets[i].symbol;
      AaveV4TempoConfigInputs.TokenizationSpoke memory t = AaveV4TempoConfigInputs
        .tokenizationSpoke(m, m.assets[i]);
      proxies[n] = Logger.AddressEntry({label: symbol, value: t.proxy});
      implementations[n] = Logger.AddressEntry({label: symbol, value: t.implementation});
      proxyAdmins[n++] = Logger.AddressEntry({label: symbol, value: t.proxyAdmin});
    }
    logger.writeGroup('tokenizationSpoke', proxies);
    logger.writeGroup('tokenizationSpokeImplementation', implementations);
    logger.writeGroup('tokenizationSpokeProxyAdmin', proxyAdmins);
  }
}
