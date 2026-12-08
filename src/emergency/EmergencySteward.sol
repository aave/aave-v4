// SPDX-License-Identifier: LicenseRef-BUSL
pragma solidity 0.8.28;

import {AccessManaged} from 'src/dependencies/openzeppelin/AccessManaged.sol';
import {Address} from 'src/dependencies/openzeppelin/Address.sol';
import {IAccessManaged} from 'src/dependencies/openzeppelin/IAccessManaged.sol';
import {BulkLeversMap} from 'src/libraries/BulkLeversMap.sol';
import {IHub} from 'src/hub/interfaces/IHub.sol';
import {ISpoke} from 'src/spoke/interfaces/ISpoke.sol';
import {ISpokeConfigurator} from 'src/spoke/interfaces/ISpokeConfigurator.sol';
import {IEmergencySteward} from 'src/emergency/interfaces/IEmergencySteward.sol';

/// @title EmergencySteward
/// @author Aave Labs
/// @notice Runs the bulk emergency levers through the SpokeConfigurator.
/// @dev Must be granted permission by the SpokeConfigurator.
contract EmergencySteward is AccessManaged, IEmergencySteward {
  /// @inheritdoc IEmergencySteward
  address public immutable SPOKE_CONFIGURATOR;

  /// @dev Constructor.
  /// @param authority_ The address of the authority contract which manages permissions.
  /// @param spokeConfigurator_ The address of the SpokeConfigurator.
  constructor(address authority_, address spokeConfigurator_) AccessManaged(authority_) {
    require(authority_ != address(0), InvalidAddress());
    require(spokeConfigurator_ != address(0), InvalidAddress());
    SPOKE_CONFIGURATOR = spokeConfigurator_;
  }

  /// @inheritdoc IEmergencySteward
  function pauseAllReserves(address spoke) external restricted {
    uint256 reserveCount = ISpoke(spoke).getReserveCount();
    for (uint256 reserveId = 0; reserveId < reserveCount; ++reserveId) {
      ISpokeConfigurator(SPOKE_CONFIGURATOR).holdPaused(spoke, reserveId, BulkLeversMap.SPOKE_MASK);
    }
  }

  /// @inheritdoc IEmergencySteward
  function pauseAllReservesAndZeroCF(address spoke) external restricted {
    uint256 reserveCount = ISpoke(spoke).getReserveCount();
    for (uint256 reserveId = 0; reserveId < reserveCount; ++reserveId) {
      ISpokeConfigurator(SPOKE_CONFIGURATOR).holdPaused(spoke, reserveId, BulkLeversMap.SPOKE_MASK);
      ISpokeConfigurator(SPOKE_CONFIGURATOR).holdZeroCollateralFactor(
        spoke,
        reserveId,
        BulkLeversMap.SPOKE_MASK
      );
    }
  }

  /// @inheritdoc IEmergencySteward
  function unpauseAllReserves(address spoke) external restricted {
    uint256 reserveCount = ISpoke(spoke).getReserveCount();
    for (uint256 reserveId = 0; reserveId < reserveCount; ++reserveId) {
      ISpokeConfigurator(SPOKE_CONFIGURATOR).releasePaused(
        spoke,
        reserveId,
        BulkLeversMap.SPOKE_MASK
      );
    }
  }

  /// @inheritdoc IEmergencySteward
  function freezeSpoke(address spoke) external restricted {
    uint256 reserveCount = ISpoke(spoke).getReserveCount();
    for (uint256 reserveId = 0; reserveId < reserveCount; ++reserveId) {
      ISpokeConfigurator(SPOKE_CONFIGURATOR).holdFrozen(spoke, reserveId, BulkLeversMap.SPOKE_MASK);
    }
  }

  /// @inheritdoc IEmergencySteward
  function unfreezeSpoke(address spoke) external restricted {
    uint256 reserveCount = ISpoke(spoke).getReserveCount();
    for (uint256 reserveId = 0; reserveId < reserveCount; ++reserveId) {
      ISpokeConfigurator(SPOKE_CONFIGURATOR).releaseFrozen(
        spoke,
        reserveId,
        BulkLeversMap.SPOKE_MASK
      );
    }
  }

  /// @inheritdoc IEmergencySteward
  function restoreSpokeCollateralFactor(address spoke) external restricted {
    uint256 reserveCount = ISpoke(spoke).getReserveCount();
    for (uint256 reserveId = 0; reserveId < reserveCount; ++reserveId) {
      ISpokeConfigurator(SPOKE_CONFIGURATOR).releaseZeroCollateralFactor(
        spoke,
        reserveId,
        BulkLeversMap.SPOKE_MASK
      );
    }
  }

  /// @inheritdoc IEmergencySteward
  function freezeAsset(address hub, address underlying) external restricted {
    IHub targetHub = IHub(hub);
    uint256 assetId = targetHub.getAssetId(underlying);
    uint256 spokeCount = targetHub.getSpokeCount(assetId);
    for (uint256 i = 0; i < spokeCount; ++i) {
      address spoke = targetHub.getSpokeAddress(assetId, i);
      (bool listed, uint256 reserveId) = _tryGetReserveId(ISpoke(spoke), hub, assetId);
      if (listed) {
        _callSpokeConfigurator(
          spoke,
          hub,
          underlying,
          abi.encodeCall(
            ISpokeConfigurator.holdFrozen,
            (spoke, reserveId, BulkLeversMap.ASSET_MASK)
          )
        );
      }
    }
  }

  /// @inheritdoc IEmergencySteward
  function unfreezeAsset(address hub, address underlying) external restricted {
    IHub targetHub = IHub(hub);
    uint256 assetId = targetHub.getAssetId(underlying);
    uint256 spokeCount = targetHub.getSpokeCount(assetId);
    for (uint256 i = 0; i < spokeCount; ++i) {
      address spoke = targetHub.getSpokeAddress(assetId, i);
      (bool listed, uint256 reserveId) = _tryGetReserveId(ISpoke(spoke), hub, assetId);
      if (listed) {
        _callSpokeConfigurator(
          spoke,
          hub,
          underlying,
          abi.encodeCall(
            ISpokeConfigurator.releaseFrozen,
            (spoke, reserveId, BulkLeversMap.ASSET_MASK)
          )
        );
      }
    }
  }

  /// @inheritdoc IEmergencySteward
  function zeroAssetCollateralFactor(address hub, address underlying) external restricted {
    IHub targetHub = IHub(hub);
    uint256 assetId = targetHub.getAssetId(underlying);
    uint256 spokeCount = targetHub.getSpokeCount(assetId);
    for (uint256 i = 0; i < spokeCount; ++i) {
      address spoke = targetHub.getSpokeAddress(assetId, i);
      (bool listed, uint256 reserveId) = _tryGetReserveId(ISpoke(spoke), hub, assetId);
      if (listed) {
        _callSpokeConfigurator(
          spoke,
          hub,
          underlying,
          abi.encodeCall(
            ISpokeConfigurator.holdZeroCollateralFactor,
            (spoke, reserveId, BulkLeversMap.ASSET_MASK)
          )
        );
      }
    }
  }

  /// @inheritdoc IEmergencySteward
  function restoreAssetCollateralFactor(address hub, address underlying) external restricted {
    IHub targetHub = IHub(hub);
    uint256 assetId = targetHub.getAssetId(underlying);
    uint256 spokeCount = targetHub.getSpokeCount(assetId);
    for (uint256 i = 0; i < spokeCount; ++i) {
      address spoke = targetHub.getSpokeAddress(assetId, i);
      (bool listed, uint256 reserveId) = _tryGetReserveId(ISpoke(spoke), hub, assetId);
      if (listed) {
        _callSpokeConfigurator(
          spoke,
          hub,
          underlying,
          abi.encodeCall(
            ISpokeConfigurator.releaseZeroCollateralFactor,
            (spoke, reserveId, BulkLeversMap.ASSET_MASK)
          )
        );
      }
    }
  }

  /// @inheritdoc IEmergencySteward
  function disableAssetBorrowing(address hub, address underlying) external restricted {
    IHub targetHub = IHub(hub);
    uint256 assetId = targetHub.getAssetId(underlying);
    uint256 spokeCount = targetHub.getSpokeCount(assetId);
    for (uint256 i = 0; i < spokeCount; ++i) {
      address spoke = targetHub.getSpokeAddress(assetId, i);
      (bool listed, ) = _tryGetReserveId(ISpoke(spoke), hub, assetId);
      if (listed) {
        _callSpokeConfigurator(
          spoke,
          hub,
          underlying,
          abi.encodeCall(ISpokeConfigurator.disableBorrowing, (spoke, hub, underlying))
        );
      }
    }
  }

  /// @dev Returns false if the Spoke has no reserve for the asset or does not implement `getReserveId`. Bubbles up
  /// any other revert.
  function _tryGetReserveId(
    ISpoke spoke,
    address hub,
    uint256 assetId
  ) internal view returns (bool, uint256) {
    (bool success, bytes memory data) = address(spoke).staticcall(
      abi.encodeCall(ISpoke.getReserveId, (hub, assetId))
    );
    // no data also comes from an address without code or a fallback that accepts any call
    if (data.length == 0) {
      return (false, 0);
    }
    if (success) {
      return (true, abi.decode(data, (uint256)));
    }
    if (data.length == 4 && bytes4(data) == ISpoke.ReserveNotListed.selector) {
      return (false, 0);
    }
    assembly ('memory-safe') {
      revert(add(data, 32), mload(data))
    }
  }

  /// @dev Skips the Spoke if it does not authorize the SpokeConfigurator. Bubbles up any other revert.
  function _callSpokeConfigurator(
    address spoke,
    address hub,
    address underlying,
    bytes memory data
  ) internal {
    (bool success, bytes memory returnData) = SPOKE_CONFIGURATOR.call(data);
    if (success) {
      require(SPOKE_CONFIGURATOR.code.length > 0, Address.AddressEmptyCode(SPOKE_CONFIGURATOR));
      return;
    }
    if (
      keccak256(returnData) ==
      keccak256(
        abi.encodeWithSelector(
          IAccessManaged.AccessManagedUnauthorized.selector,
          SPOKE_CONFIGURATOR
        )
      )
    ) {
      emit SpokeSkipped(spoke, hub, underlying);
      return;
    }
    assembly ('memory-safe') {
      revert(add(returnData, 32), mload(returnData))
    }
  }
}
