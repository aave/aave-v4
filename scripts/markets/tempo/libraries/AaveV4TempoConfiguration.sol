// SPDX-License-Identifier: LicenseRef-BUSL
pragma solidity ^0.8.0;

import {AaveV4TempoAddresses} from 'scripts/markets/tempo/libraries/AaveV4TempoAddresses.sol';
import {AaveV4TempoConfigInputs} from 'scripts/markets/tempo/libraries/AaveV4TempoConfigInputs.sol';
import {AaveV4TempoParameters} from 'scripts/markets/tempo/libraries/AaveV4TempoParameters.sol';
import {AaveV4TempoVerification} from 'scripts/markets/tempo/libraries/AaveV4TempoVerification.sol';
import {IAccessManager} from 'src/dependencies/openzeppelin/IAccessManager.sol';
import {Roles} from 'src/deployments/utils/libraries/Roles.sol';
import {IAssetInterestRateStrategy} from 'src/hub/interfaces/IAssetInterestRateStrategy.sol';
import {IHub} from 'src/hub/interfaces/IHub.sol';
import {IHubConfigurator} from 'src/hub/interfaces/IHubConfigurator.sol';
import {ISpoke} from 'src/spoke/interfaces/ISpoke.sol';
import {ISpokeConfigurator} from 'src/spoke/interfaces/ISpokeConfigurator.sol';

/// @title AaveV4TempoConfiguration Library
/// @author Aave Labs
/// @notice Builds the configuration of the Tempo market as calls the deployer makes in one
///         `AccessManager.multicall`: role grants, and configurator calls relayed with `AccessManager.execute`.
/// @dev One transaction where the Arc and Base markets used one per call, because on Tempo a transaction cannot
///      rely on what an earlier transaction of the same run wrote: neither on a role granted there, nor on an
///      asset listed there. It is also what keeps the market from being open between two transactions: every
///      asset is halted in the transaction that lists it.
library AaveV4TempoConfiguration {
  /// @notice The calls of the first configuration run.
  /// @dev Grants the deployer the two configurator domain admin roles, which the relinquish run revokes, and the
  ///      configurators the role they call the Hub and the Spoke with, which they keep. Then sets the liquidation
  ///      config, activates the position managers, and for each asset lists it on the Hub, registers the Spoke
  ///      with its caps, lists the reserve with its price source, and halts the asset.
  function listingCalls(
    AaveV4TempoConfigInputs.Market memory m
  ) internal pure returns (bytes[] memory calls) {
    AaveV4TempoAddresses.Addresses memory a = m.core;
    (, address[4] memory managers) = AaveV4TempoVerification.positionManagers(m);
    calls = new bytes[](5 + managers.length + 4 * m.assets.length);
    uint256 n;

    calls[n++] = _grant(Roles.HUB_CONFIGURATOR_DOMAIN_ADMIN_ROLE, m.deployer);
    calls[n++] = _grant(Roles.SPOKE_CONFIGURATOR_DOMAIN_ADMIN_ROLE, m.deployer);
    calls[n++] = _grant(Roles.HUB_CONFIGURATOR_ROLE, a.run1.hubConfigurator);
    calls[n++] = _grant(Roles.SPOKE_CONFIGURATOR_ROLE, a.run1.spokeConfigurator);

    calls[n++] = _execute(
      a.run1.spokeConfigurator,
      abi.encodeCall(
        ISpokeConfigurator.updateLiquidationConfig,
        (a.run3.spoke, AaveV4TempoParameters.liquidationConfig())
      )
    );
    bool active = true;
    for (uint256 i; i < managers.length; ++i) {
      calls[n++] = _execute(
        a.run1.spokeConfigurator,
        abi.encodeCall(
          ISpokeConfigurator.updatePositionManager,
          (a.run3.spoke, managers[i], active)
        )
      );
    }

    for (uint256 assetId; assetId < m.assets.length; ++assetId) {
      AaveV4TempoConfigInputs.Asset memory asset = m.assets[assetId];
      calls[n++] = _execute(a.run1.hubConfigurator, _addAsset(a, asset));
      calls[n++] = _execute(
        a.run1.hubConfigurator,
        abi.encodeCall(
          IHubConfigurator.addSpoke,
          (
            a.run2.hub,
            a.run3.spoke,
            assetId,
            IHub.SpokeConfig({
              addCap: asset.addCap,
              drawCap: asset.drawCap,
              riskPremiumThreshold: asset.riskPremiumThreshold,
              active: true,
              halted: false
            })
          )
        )
      );
      calls[n++] = _execute(a.run1.spokeConfigurator, _addReserve(a, asset, assetId));
      calls[n++] = _halt(a, assetId);
    }
  }

  /// @notice The calls of the second configuration run, made once the TokenizationSpokes are deployed.
  /// @dev Registers each TokenizationSpoke on the Hub, then halts every asset again: `haltAsset` halts every
  ///      spoke of an asset, so this is what halts the TokenizationSpokes.
  function tokenizationCalls(
    AaveV4TempoConfigInputs.Market memory m
  ) internal pure returns (bytes[] memory calls) {
    AaveV4TempoAddresses.Addresses memory a = m.core;
    uint256 tokenized;
    for (uint256 i; i < m.assets.length; ++i) {
      if (m.assets[i].tokenize) {
        ++tokenized;
      }
    }
    calls = new bytes[](tokenized + m.assets.length);
    uint256 n;

    for (uint256 assetId; assetId < m.assets.length; ++assetId) {
      AaveV4TempoConfigInputs.Asset memory asset = m.assets[assetId];
      if (!asset.tokenize) {
        continue;
      }
      calls[n++] = _execute(
        a.run1.hubConfigurator,
        abi.encodeCall(
          IHubConfigurator.addSpoke,
          (
            a.run2.hub,
            AaveV4TempoConfigInputs.tokenizationSpoke(m, asset).proxy,
            assetId,
            IHub.SpokeConfig({
              addCap: asset.tokenizationAddCap,
              drawCap: AaveV4TempoParameters.TOKENIZATION_DRAW_CAP,
              riskPremiumThreshold: AaveV4TempoParameters.TOKENIZATION_RISK_PREMIUM_THRESHOLD,
              active: true,
              halted: false
            })
          )
        )
      );
    }
    for (uint256 assetId; assetId < m.assets.length; ++assetId) {
      calls[n++] = _halt(a, assetId);
    }
  }

  function _addAsset(
    AaveV4TempoAddresses.Addresses memory a,
    AaveV4TempoConfigInputs.Asset memory asset
  ) private pure returns (bytes memory) {
    return
      abi.encodeCall(
        IHubConfigurator.addAsset,
        (
          a.run2.hub,
          asset.underlying,
          a.run1.treasurySpoke,
          asset.liquidityFee,
          a.run2.irStrategy,
          abi.encode(
            IAssetInterestRateStrategy.InterestRateData({
              optimalUsageRatio: asset.optimalUsageRatio,
              baseDrawnRate: asset.baseDrawnRate,
              rateGrowthBeforeOptimal: asset.rateGrowthBeforeOptimal,
              rateGrowthAfterOptimal: asset.rateGrowthAfterOptimal
            })
          )
        )
      );
  }

  function _addReserve(
    AaveV4TempoAddresses.Addresses memory a,
    AaveV4TempoConfigInputs.Asset memory asset,
    uint256 assetId
  ) private pure returns (bytes memory) {
    return
      abi.encodeCall(
        ISpokeConfigurator.addReserve,
        (
          a.run3.spoke,
          a.run2.hub,
          assetId,
          asset.priceSource,
          ISpoke.ReserveConfig({
            collateralRisk: AaveV4TempoParameters.COLLATERAL_RISK,
            paused: false,
            frozen: false,
            borrowable: asset.borrowable,
            receiveSharesEnabled: asset.receiveSharesEnabled
          }),
          ISpoke.DynamicReserveConfig({
            collateralFactor: asset.collateralFactor,
            maxLiquidationBonus: asset.maxLiquidationBonus,
            liquidationFee: asset.liquidationFee
          })
        )
      );
  }

  function _halt(
    AaveV4TempoAddresses.Addresses memory a,
    uint256 assetId
  ) private pure returns (bytes memory) {
    return
      _execute(
        a.run1.hubConfigurator,
        abi.encodeCall(IHubConfigurator.haltAsset, (a.run2.hub, assetId))
      );
  }

  function _grant(uint64 role, address account) private pure returns (bytes memory) {
    return abi.encodeCall(IAccessManager.grantRole, (role, account, 0));
  }

  function _execute(address target, bytes memory data) private pure returns (bytes memory) {
    return abi.encodeCall(IAccessManager.execute, (target, data));
  }
}
