// SPDX-License-Identifier: LicenseRef-BUSL
pragma solidity ^0.8.0;

import {IHub} from 'src/hub/interfaces/IHub.sol';
import {ISpoke} from 'src/spoke/interfaces/ISpoke.sol';
import {IHubConfigurator} from 'src/hub/interfaces/IHubConfigurator.sol';
import {ISpokeConfigurator} from 'src/spoke/interfaces/ISpokeConfigurator.sol';
import {IEmergencySteward} from 'src/emergency/interfaces/IEmergencySteward.sol';

/// @title Roles library
/// @author Aave Labs
/// @notice Defines the different roles used by the protocol and their target selectors.
///
/// Role IDs are namespaced by domain:
///   - AccessManager:     0 (default admin)
///   - Hub:               100-199
///   - HubConfigurator:   200-299
///   - Spoke:             300-399
///   - SpokeConfigurator: 400-499
///   - EmergencySteward:  500-599
///
/// ## Role strategy
///
/// A single authority contract will be used to manage the roles for all applicable contracts on a given chain.
/// Role IDs, selector mappings, and overall configuration should be kept identical
/// across chains to avoid additional overhead and role divergence.
///
/// Hub and Spoke roles remain granular (e.g. HUB_CONFIGURATOR_ROLE,
/// HUB_FEE_MINTER_ROLE, HUB_DEFICIT_ELIMINATOR_ROLE each control a distinct set
/// of selectors).
///
/// HubConfigurator, SpokeConfigurator and EmergencySteward follow a different approach: a
/// Domain Admin role per domain (HUB_CONFIGURATOR_DOMAIN_ADMIN_ROLE = 200,
/// SPOKE_CONFIGURATOR_DOMAIN_ADMIN_ROLE = 400, EMERGENCY_STEWARD_DOMAIN_ADMIN_ROLE = 500)
/// holds the target selectors that no granular role (201+ / 401+ / 501+) covers.
/// As more granular roles are introduced, they are added at the next available ID and the
/// corresponding selectors are reassigned from the Domain Admin role to the new granular role:
///   - Existing role IDs should never be overwritten or reused for a different purpose.
///   - New roles are always appended with an incremented ID.
///   - The Domain Admin role (200/400/500) only ever has its selector set shrink over
///     time as selectors are divided into more granular roles.
///   - Addresses holding the Domain Admin role should be granted the new
///     granular role to retain their existing access.
library Roles {
  // AccessManager roles
  uint64 public constant ACCESS_MANAGER_ADMIN_ROLE = 0;

  // Hub roles
  uint64 public constant HUB_DOMAIN_ADMIN_ROLE = 100;
  uint64 public constant HUB_CONFIGURATOR_ROLE = 101;
  uint64 public constant HUB_FEE_MINTER_ROLE = 102;
  uint64 public constant HUB_DEFICIT_ELIMINATOR_ROLE = 103;

  // HubConfigurator roles — granularize as needed with new roles appended
  uint64 public constant HUB_CONFIGURATOR_DOMAIN_ADMIN_ROLE = 200;
  uint64 public constant HUB_CONFIGURATOR_LISTING_ROLE = 201;
  uint64 public constant HUB_CONFIGURATOR_HALT_ROLE = 202;
  uint64 public constant HUB_CONFIGURATOR_CAP_ZERO_ROLE = 203;
  uint64 public constant HUB_CONFIGURATOR_HALT_RELEASE_ROLE = 204;
  uint64 public constant HUB_CONFIGURATOR_RATES_ROLE = 205;
  uint64 public constant HUB_CONFIGURATOR_CAPS_ROLE = 206;
  uint64 public constant HUB_CONFIGURATOR_DEACTIVATE_ROLE = 207;

  // Spoke roles
  uint64 public constant SPOKE_DOMAIN_ADMIN_ROLE = 300;
  uint64 public constant SPOKE_CONFIGURATOR_ROLE = 301;
  uint64 public constant SPOKE_USER_POSITION_UPDATER_ROLE = 302;

  // SpokeConfigurator roles — granularize as needed with new roles appended
  uint64 public constant SPOKE_CONFIGURATOR_DOMAIN_ADMIN_ROLE = 400;
  uint64 public constant SPOKE_CONFIGURATOR_EMERGENCY_STEWARD_ROLE = 401;
  uint64 public constant SPOKE_CONFIGURATOR_PAUSE_ROLE = 402;
  uint64 public constant SPOKE_CONFIGURATOR_FREEZE_ROLE = 403;
  uint64 public constant SPOKE_CONFIGURATOR_FLAG_RELEASE_ROLE = 404;
  uint64 public constant SPOKE_CONFIGURATOR_COLLATERAL_ROLE = 405;
  uint64 public constant SPOKE_CONFIGURATOR_LIQUIDATION_ROLE = 406;
  uint64 public constant SPOKE_CONFIGURATOR_LISTING_ROLE = 407;
  uint64 public constant SPOKE_CONFIGURATOR_POSITION_MANAGER_ROLE = 408;
  uint64 public constant SPOKE_CONFIGURATOR_RESERVE_SETTERS_ROLE = 409;
  uint64 public constant SPOKE_CONFIGURATOR_COLLATERAL_FACTOR_ROLE = 410;
  uint64 public constant SPOKE_CONFIGURATOR_PAUSE_RELEASE_ROLE = 411;

  // EmergencySteward roles — granularize as needed with new roles appended
  uint64 public constant EMERGENCY_STEWARD_DOMAIN_ADMIN_ROLE = 500;
  uint64 public constant EMERGENCY_STEWARD_PAUSE_ROLE = 501;
  uint64 public constant EMERGENCY_STEWARD_FREEZE_ROLE = 502;
  uint64 public constant EMERGENCY_STEWARD_RELEASE_ROLE = 503;

  // ─── Hub selector getters ───

  /// @notice Returns the function selectors associated with the Hub Configurator role.
  function getHubConfiguratorRoleSelectors() internal pure returns (bytes4[] memory) {
    bytes4[] memory selectors = new bytes4[](5);
    selectors[0] = IHub.addAsset.selector;
    selectors[1] = IHub.updateAssetConfig.selector;
    selectors[2] = IHub.addSpoke.selector;
    selectors[3] = IHub.updateSpokeConfig.selector;
    selectors[4] = IHub.setInterestRateData.selector;
    return selectors;
  }

  /// @notice Returns the function selectors associated with the Hub Fee Minter role.
  function getHubFeeMinterRoleSelectors() internal pure returns (bytes4[] memory) {
    bytes4[] memory selectors = new bytes4[](1);
    selectors[0] = IHub.mintFeeShares.selector;
    return selectors;
  }

  /// @notice Returns the function selectors associated with the Hub Deficit Eliminator role.
  function getHubDeficitEliminatorRoleSelectors() internal pure returns (bytes4[] memory) {
    bytes4[] memory selectors = new bytes4[](1);
    selectors[0] = IHub.eliminateDeficit.selector;
    return selectors;
  }

  // ─── HubConfigurator selector getters ───

  /// @notice Returns the function selectors associated with the HubConfigurator Domain Admin role.
  function getHubConfiguratorDomainAdminRoleSelectors() internal pure returns (bytes4[] memory) {
    bytes4[] memory selectors = new bytes4[](8);
    selectors[0] = IHubConfigurator.updateLiquidityFee.selector;
    selectors[1] = IHubConfigurator.updateFeeReceiver.selector;
    selectors[2] = IHubConfigurator.updateFeeConfig.selector;
    selectors[3] = IHubConfigurator.updateInterestRateStrategy.selector;
    selectors[4] = IHubConfigurator.updateReinvestmentController.selector;
    selectors[5] = IHubConfigurator.resetAssetCaps.selector;
    selectors[6] = IHubConfigurator.updateSpokeRiskPremiumThreshold.selector;
    selectors[7] = IHubConfigurator.resetSpokeCaps.selector;
    return selectors;
  }

  /// @notice Returns the function selectors associated with the HubConfigurator Listing role.
  function getHubConfiguratorListingRoleSelectors() internal pure returns (bytes4[] memory) {
    bytes4[] memory selectors = new bytes4[](4);
    selectors[0] = IHubConfigurator.addAsset.selector;
    selectors[1] = IHubConfigurator.addAssetWithDecimals.selector;
    selectors[2] = IHubConfigurator.addSpoke.selector;
    selectors[3] = IHubConfigurator.addSpokeToAssets.selector;
    return selectors;
  }

  /// @notice Returns the function selectors associated with the HubConfigurator Halt role.
  function getHubConfiguratorHaltRoleSelectors() internal pure returns (bytes4[] memory) {
    bytes4[] memory selectors = new bytes4[](3);
    selectors[0] = IHubConfigurator.haltAsset.selector;
    selectors[1] = IHubConfigurator.haltSpoke.selector;
    selectors[2] = IHubConfigurator.haltHub.selector;
    return selectors;
  }

  /// @notice Returns the function selectors associated with the HubConfigurator Cap Zero role.
  function getHubConfiguratorCapZeroRoleSelectors() internal pure returns (bytes4[] memory) {
    bytes4[] memory selectors = new bytes4[](2);
    selectors[0] = IHubConfigurator.zeroAssetCaps.selector;
    selectors[1] = IHubConfigurator.zeroSpokeCaps.selector;
    return selectors;
  }

  /// @notice Returns the function selectors associated with the HubConfigurator Halt Release role.
  function getHubConfiguratorHaltReleaseRoleSelectors() internal pure returns (bytes4[] memory) {
    bytes4[] memory selectors = new bytes4[](6);
    selectors[0] = IHubConfigurator.restoreAssetCaps.selector;
    selectors[1] = IHubConfigurator.unhaltAsset.selector;
    selectors[2] = IHubConfigurator.updateSpokeHalted.selector;
    selectors[3] = IHubConfigurator.unhaltSpoke.selector;
    selectors[4] = IHubConfigurator.restoreSpokeCaps.selector;
    selectors[5] = IHubConfigurator.unhaltHub.selector;
    return selectors;
  }

  /// @notice Returns the function selectors associated with the HubConfigurator Rates role.
  function getHubConfiguratorRatesRoleSelectors() internal pure returns (bytes4[] memory) {
    bytes4[] memory selectors = new bytes4[](1);
    selectors[0] = IHubConfigurator.updateInterestRateData.selector;
    return selectors;
  }

  /// @notice Returns the function selectors associated with the HubConfigurator Caps role.
  function getHubConfiguratorCapsRoleSelectors() internal pure returns (bytes4[] memory) {
    bytes4[] memory selectors = new bytes4[](3);
    selectors[0] = IHubConfigurator.updateSpokeAddCap.selector;
    selectors[1] = IHubConfigurator.updateSpokeDrawCap.selector;
    selectors[2] = IHubConfigurator.updateSpokeCaps.selector;
    return selectors;
  }

  /// @notice Returns the function selectors associated with the HubConfigurator Deactivate role.
  function getHubConfiguratorDeactivateRoleSelectors() internal pure returns (bytes4[] memory) {
    bytes4[] memory selectors = new bytes4[](3);
    selectors[0] = IHubConfigurator.deactivateAsset.selector;
    selectors[1] = IHubConfigurator.updateSpokeActive.selector;
    selectors[2] = IHubConfigurator.deactivateSpoke.selector;
    return selectors;
  }

  // ─── Spoke selector getters ───

  /// @notice Returns the function selectors associated with the Spoke Position Updater role.
  function getSpokePositionUpdaterRoleSelectors() internal pure returns (bytes4[] memory) {
    bytes4[] memory selectors = new bytes4[](2);
    selectors[0] = ISpoke.updateUserDynamicConfig.selector;
    selectors[1] = ISpoke.updateUserRiskPremium.selector;
    return selectors;
  }

  /// @notice Returns the function selectors associated with the Spoke Configurator role.
  function getSpokeConfiguratorRoleSelectors() internal pure returns (bytes4[] memory) {
    bytes4[] memory selectors = new bytes4[](7);
    selectors[0] = ISpoke.updateLiquidationConfig.selector;
    selectors[1] = ISpoke.addReserve.selector;
    selectors[2] = ISpoke.updateReserveConfig.selector;
    selectors[3] = ISpoke.updateDynamicReserveConfig.selector;
    selectors[4] = ISpoke.addDynamicReserveConfig.selector;
    selectors[5] = ISpoke.updatePositionManager.selector;
    selectors[6] = ISpoke.updateReservePriceSource.selector;
    return selectors;
  }

  // ─── SpokeConfigurator selector getters ───

  /// @notice Returns the function selectors associated with the SpokeConfigurator Domain Admin role.
  function getSpokeConfiguratorDomainAdminRoleSelectors() internal pure returns (bytes4[] memory) {
    bytes4[] memory selectors = new bytes4[](5);
    selectors[0] = ISpokeConfigurator.updateReservePriceSource.selector;
    selectors[1] = ISpokeConfigurator.updateReceiveSharesEnabled.selector;
    selectors[2] = ISpokeConfigurator.addLiquidationFee.selector;
    selectors[3] = ISpokeConfigurator.updateLiquidationFee.selector;
    selectors[4] = ISpokeConfigurator.updatePositionManager.selector;
    return selectors;
  }

  /// @notice Returns the function selectors associated with the SpokeConfigurator EmergencySteward role.
  function getSpokeConfiguratorEmergencyStewardRoleSelectors()
    internal
    pure
    returns (bytes4[] memory)
  {
    bytes4[] memory selectors = new bytes4[](6);
    selectors[0] = ISpokeConfigurator.holdPaused.selector;
    selectors[1] = ISpokeConfigurator.releasePaused.selector;
    selectors[2] = ISpokeConfigurator.holdFrozen.selector;
    selectors[3] = ISpokeConfigurator.releaseFrozen.selector;
    selectors[4] = ISpokeConfigurator.holdZeroCollateralFactor.selector;
    selectors[5] = ISpokeConfigurator.releaseZeroCollateralFactor.selector;
    return selectors;
  }

  /// @notice Returns the function selectors associated with the SpokeConfigurator Pause role.
  function getSpokeConfiguratorPauseRoleSelectors() internal pure returns (bytes4[] memory) {
    bytes4[] memory selectors = new bytes4[](2);
    selectors[0] = ISpokeConfigurator.pauseReserve.selector;
    selectors[1] = ISpokeConfigurator.pauseReserveAndZeroCF.selector;
    return selectors;
  }

  /// @notice Returns the function selectors associated with the SpokeConfigurator Freeze role.
  function getSpokeConfiguratorFreezeRoleSelectors() internal pure returns (bytes4[] memory) {
    bytes4[] memory selectors = new bytes4[](3);
    selectors[0] = ISpokeConfigurator.freezeReserve.selector;
    selectors[1] = ISpokeConfigurator.disableBorrowing.selector;
    selectors[2] = ISpokeConfigurator.zeroCollateralFactor.selector;
    return selectors;
  }

  /// @notice Returns the function selectors associated with the SpokeConfigurator Flag Release role.
  function getSpokeConfiguratorFlagReleaseRoleSelectors() internal pure returns (bytes4[] memory) {
    bytes4[] memory selectors = new bytes4[](2);
    selectors[0] = ISpokeConfigurator.unfreezeReserve.selector;
    selectors[1] = ISpokeConfigurator.restoreCollateralFactor.selector;
    return selectors;
  }

  /// @notice Returns the function selectors associated with the SpokeConfigurator Collateral role.
  function getSpokeConfiguratorCollateralRoleSelectors() internal pure returns (bytes4[] memory) {
    bytes4[] memory selectors = new bytes4[](3);
    selectors[0] = ISpokeConfigurator.updateCollateralRisk.selector;
    selectors[1] = ISpokeConfigurator.addDynamicReserveConfig.selector;
    selectors[2] = ISpokeConfigurator.updateDynamicReserveConfig.selector;
    return selectors;
  }

  /// @notice Returns the function selectors associated with the SpokeConfigurator Liquidation role.
  function getSpokeConfiguratorLiquidationRoleSelectors() internal pure returns (bytes4[] memory) {
    bytes4[] memory selectors = new bytes4[](4);
    selectors[0] = ISpokeConfigurator.updateLiquidationTargetHealthFactor.selector;
    selectors[1] = ISpokeConfigurator.updateHealthFactorForMaxBonus.selector;
    selectors[2] = ISpokeConfigurator.updateLiquidationBonusFactor.selector;
    selectors[3] = ISpokeConfigurator.updateLiquidationConfig.selector;
    return selectors;
  }

  /// @notice Returns the function selectors associated with the SpokeConfigurator Listing role.
  function getSpokeConfiguratorListingRoleSelectors() internal pure returns (bytes4[] memory) {
    bytes4[] memory selectors = new bytes4[](1);
    selectors[0] = ISpokeConfigurator.addReserve.selector;
    return selectors;
  }

  /// @notice Returns the function selectors associated with the SpokeConfigurator Position Manager role.
  function getSpokeConfiguratorPositionManagerRoleSelectors()
    internal
    pure
    returns (bytes4[] memory)
  {
    bytes4[] memory selectors = new bytes4[](1);
    selectors[0] = ISpokeConfigurator.deactivatePositionManager.selector;
    return selectors;
  }

  /// @notice Returns the function selectors associated with the SpokeConfigurator Reserve Setters role.
  function getSpokeConfiguratorReserveSettersRoleSelectors()
    internal
    pure
    returns (bytes4[] memory)
  {
    bytes4[] memory selectors = new bytes4[](4);
    selectors[0] = ISpokeConfigurator.updateFrozen.selector;
    selectors[1] = ISpokeConfigurator.updateBorrowable.selector;
    selectors[2] = ISpokeConfigurator.addMaxLiquidationBonus.selector;
    selectors[3] = ISpokeConfigurator.updateMaxLiquidationBonus.selector;
    return selectors;
  }

  /// @notice Returns the function selectors associated with the SpokeConfigurator Collateral Factor role.
  function getSpokeConfiguratorCollateralFactorRoleSelectors()
    internal
    pure
    returns (bytes4[] memory)
  {
    bytes4[] memory selectors = new bytes4[](2);
    selectors[0] = ISpokeConfigurator.addCollateralFactor.selector;
    selectors[1] = ISpokeConfigurator.updateCollateralFactor.selector;
    return selectors;
  }

  /// @notice Returns the function selectors associated with the SpokeConfigurator Pause Release role.
  function getSpokeConfiguratorPauseReleaseRoleSelectors() internal pure returns (bytes4[] memory) {
    bytes4[] memory selectors = new bytes4[](1);
    selectors[0] = ISpokeConfigurator.updatePaused.selector;
    return selectors;
  }

  // ─── EmergencySteward selector getters ───

  /// @notice Returns the function selectors associated with the EmergencySteward Pause role.
  function getEmergencyStewardPauseRoleSelectors() internal pure returns (bytes4[] memory) {
    bytes4[] memory selectors = new bytes4[](2);
    selectors[0] = IEmergencySteward.pauseAllReserves.selector;
    selectors[1] = IEmergencySteward.pauseAllReservesAndZeroCF.selector;
    return selectors;
  }

  /// @notice Returns the function selectors associated with the EmergencySteward Freeze role.
  function getEmergencyStewardFreezeRoleSelectors() internal pure returns (bytes4[] memory) {
    bytes4[] memory selectors = new bytes4[](4);
    selectors[0] = IEmergencySteward.freezeSpoke.selector;
    selectors[1] = IEmergencySteward.freezeAsset.selector;
    selectors[2] = IEmergencySteward.zeroAssetCollateralFactor.selector;
    selectors[3] = IEmergencySteward.disableAssetBorrowing.selector;
    return selectors;
  }

  /// @notice Returns the function selectors associated with the EmergencySteward Release role.
  function getEmergencyStewardReleaseRoleSelectors() internal pure returns (bytes4[] memory) {
    bytes4[] memory selectors = new bytes4[](5);
    selectors[0] = IEmergencySteward.unpauseAllReserves.selector;
    selectors[1] = IEmergencySteward.unfreezeSpoke.selector;
    selectors[2] = IEmergencySteward.restoreSpokeCollateralFactor.selector;
    selectors[3] = IEmergencySteward.unfreezeAsset.selector;
    selectors[4] = IEmergencySteward.restoreAssetCollateralFactor.selector;
    return selectors;
  }
}
