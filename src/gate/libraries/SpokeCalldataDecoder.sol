// SPDX-License-Identifier: LicenseRef-BUSL
pragma solidity ^0.8.20;

import {ISpoke} from 'src/spoke/interfaces/ISpoke.sol';
import {ISpokeGate} from 'src/gate/interfaces/ISpokeGate.sol';

/// @title SpokeCalldataDecoder Library
/// @author Aave Labs
/// @notice Decodes the Spoke calldata, function selector and parameters, forwarded to a gate.
/// @dev Parameter decoders do not check the selector, callers are expected to route on `decodeAction` first.
library SpokeCalldataDecoder {
  /// @dev Length in bytes of a function selector.
  uint256 internal constant SELECTOR_LENGTH = 4;

  /// @notice Returns the action matching the selector of the Spoke calldata.
  /// @dev Reverts with `UnsupportedSelector` if the selector does not match any action.
  /// @param data The Spoke calldata.
  /// @return The action.
  function decodeAction(bytes calldata data) internal pure returns (ISpokeGate.Action) {
    bytes4 selector = bytes4(data);
    if (selector == ISpoke.supply.selector) {
      return ISpokeGate.Action.Supply;
    }
    if (selector == ISpoke.withdraw.selector) {
      return ISpokeGate.Action.Withdraw;
    }
    if (selector == ISpoke.borrow.selector) {
      return ISpokeGate.Action.Borrow;
    }
    if (selector == ISpoke.repay.selector) {
      return ISpokeGate.Action.Repay;
    }
    if (selector == ISpoke.setUsingAsCollateral.selector) {
      return ISpokeGate.Action.SetUsingAsCollateral;
    }
    if (selector == ISpoke.liquidationCall.selector) {
      return ISpokeGate.Action.LiquidationCall;
    }
    if (selector == ISpoke.updateUserRiskPremium.selector) {
      return ISpokeGate.Action.UpdateUserRiskPremium;
    }
    if (selector == ISpoke.updateUserDynamicConfig.selector) {
      return ISpokeGate.Action.UpdateUserDynamicConfig;
    }
    if (selector == ISpoke.setUserPositionManager.selector) {
      return ISpokeGate.Action.SetUserPositionManager;
    }
    if (selector == ISpoke.setUserPositionManagersWithSig.selector) {
      return ISpokeGate.Action.SetUserPositionManagersWithSig;
    }
    if (selector == ISpoke.renouncePositionManagerRole.selector) {
      return ISpokeGate.Action.RenouncePositionManagerRole;
    }
    if (selector == ISpoke.permitReserve.selector) {
      return ISpokeGate.Action.PermitReserve;
    }
    revert ISpokeGate.UnsupportedSelector(selector);
  }

  /// @notice Returns the account the Spoke call acts on behalf of.
  /// @dev It is `caller` for `liquidationCall` and `setUserPositionManager`, which act on the caller's own behalf:
  /// the liquidated user and the position manager being set are targets of the call, not accounts acted on behalf of.
  /// @dev `action` must be the action of `data` as returned by `decodeAction`, it is not re-derived.
  /// @param data The Spoke calldata.
  /// @param action The action of the Spoke calldata.
  /// @param caller The address of the caller of the Spoke.
  /// @return onBehalfOf The account the Spoke call acts on behalf of.
  function decodeOnBehalfOf(
    bytes calldata data,
    ISpokeGate.Action action,
    address caller
  ) internal pure returns (address onBehalfOf) {
    if (action == ISpokeGate.Action.Supply) {
      (, , onBehalfOf) = decodeSupply(data);
    } else if (action == ISpokeGate.Action.Withdraw) {
      (, , onBehalfOf) = decodeWithdraw(data);
    } else if (action == ISpokeGate.Action.Borrow) {
      (, , onBehalfOf) = decodeBorrow(data);
    } else if (action == ISpokeGate.Action.Repay) {
      (, , onBehalfOf) = decodeRepay(data);
    } else if (action == ISpokeGate.Action.SetUsingAsCollateral) {
      (, , onBehalfOf) = decodeSetUsingAsCollateral(data);
    } else if (action == ISpokeGate.Action.UpdateUserRiskPremium) {
      onBehalfOf = decodeUpdateUserRiskPremium(data);
    } else if (action == ISpokeGate.Action.UpdateUserDynamicConfig) {
      onBehalfOf = decodeUpdateUserDynamicConfig(data);
    } else if (action == ISpokeGate.Action.SetUserPositionManagersWithSig) {
      (ISpoke.SetUserPositionManagers memory params, ) = decodeSetUserPositionManagersWithSig(data);
      onBehalfOf = params.onBehalfOf;
    } else if (action == ISpokeGate.Action.RenouncePositionManagerRole) {
      onBehalfOf = decodeRenouncePositionManagerRole(data);
    } else if (action == ISpokeGate.Action.PermitReserve) {
      (, onBehalfOf, , , , , ) = decodePermitReserve(data);
    } else if (
      action == ISpokeGate.Action.LiquidationCall ||
      action == ISpokeGate.Action.SetUserPositionManager
    ) {
      onBehalfOf = caller;
    }
  }

  /// @notice Decodes the parameters of a `supply` call.
  /// @param data The Spoke calldata.
  /// @return reserveId The reserve identifier.
  /// @return amount The amount of asset to supply.
  /// @return onBehalfOf The owner of the position.
  function decodeSupply(
    bytes calldata data
  ) internal pure returns (uint256 reserveId, uint256 amount, address onBehalfOf) {
    return abi.decode(data[SELECTOR_LENGTH:], (uint256, uint256, address));
  }

  /// @notice Decodes the parameters of a `withdraw` call.
  /// @param data The Spoke calldata.
  /// @return reserveId The reserve identifier.
  /// @return amount The amount of asset to withdraw.
  /// @return onBehalfOf The owner of the position.
  function decodeWithdraw(
    bytes calldata data
  ) internal pure returns (uint256 reserveId, uint256 amount, address onBehalfOf) {
    return abi.decode(data[SELECTOR_LENGTH:], (uint256, uint256, address));
  }

  /// @notice Decodes the parameters of a `borrow` call.
  /// @param data The Spoke calldata.
  /// @return reserveId The reserve identifier.
  /// @return amount The amount of asset to borrow.
  /// @return onBehalfOf The owner of the position.
  function decodeBorrow(
    bytes calldata data
  ) internal pure returns (uint256 reserveId, uint256 amount, address onBehalfOf) {
    return abi.decode(data[SELECTOR_LENGTH:], (uint256, uint256, address));
  }

  /// @notice Decodes the parameters of a `repay` call.
  /// @param data The Spoke calldata.
  /// @return reserveId The reserve identifier.
  /// @return amount The amount of asset to repay.
  /// @return onBehalfOf The owner of the position.
  function decodeRepay(
    bytes calldata data
  ) internal pure returns (uint256 reserveId, uint256 amount, address onBehalfOf) {
    return abi.decode(data[SELECTOR_LENGTH:], (uint256, uint256, address));
  }

  /// @notice Decodes the parameters of a `setUsingAsCollateral` call.
  /// @param data The Spoke calldata.
  /// @return reserveId The reserve identifier.
  /// @return usingAsCollateral True if the user wants to use the supply as collateral.
  /// @return onBehalfOf The owner of the position.
  function decodeSetUsingAsCollateral(
    bytes calldata data
  ) internal pure returns (uint256 reserveId, bool usingAsCollateral, address onBehalfOf) {
    return abi.decode(data[SELECTOR_LENGTH:], (uint256, bool, address));
  }

  /// @notice Decodes the parameters of a `liquidationCall` call.
  /// @param data The Spoke calldata.
  /// @return collateralReserveId The reserveId of the underlying asset used as collateral by the liquidated user.
  /// @return debtReserveId The reserveId of the underlying asset borrowed by the liquidated user.
  /// @return user The address of the user to liquidate.
  /// @return debtToCover The desired amount of debt to cover.
  /// @return receiveShares True to receive collateral in supplied shares, false to receive in underlying assets.
  function decodeLiquidationCall(
    bytes calldata data
  )
    internal
    pure
    returns (
      uint256 collateralReserveId,
      uint256 debtReserveId,
      address user,
      uint256 debtToCover,
      bool receiveShares
    )
  {
    return abi.decode(data[SELECTOR_LENGTH:], (uint256, uint256, address, uint256, bool));
  }

  /// @notice Decodes the parameters of an `updateUserRiskPremium` call.
  /// @param data The Spoke calldata.
  /// @return onBehalfOf The owner of the position.
  function decodeUpdateUserRiskPremium(
    bytes calldata data
  ) internal pure returns (address onBehalfOf) {
    return abi.decode(data[SELECTOR_LENGTH:], (address));
  }

  /// @notice Decodes the parameters of an `updateUserDynamicConfig` call.
  /// @param data The Spoke calldata.
  /// @return onBehalfOf The owner of the position.
  function decodeUpdateUserDynamicConfig(
    bytes calldata data
  ) internal pure returns (address onBehalfOf) {
    return abi.decode(data[SELECTOR_LENGTH:], (address));
  }

  /// @notice Decodes the parameters of a `setUserPositionManager` call.
  /// @param data The Spoke calldata.
  /// @return positionManager The address of the position manager.
  /// @return approve True to approve the position manager, false to revoke approval.
  function decodeSetUserPositionManager(
    bytes calldata data
  ) internal pure returns (address positionManager, bool approve) {
    return abi.decode(data[SELECTOR_LENGTH:], (address, bool));
  }

  /// @notice Decodes the parameters of a `setUserPositionManagersWithSig` call.
  /// @param data The Spoke calldata.
  /// @return params The structured setUserPositionManagers parameter.
  /// @return signature The EIP712-compliant signature bytes.
  function decodeSetUserPositionManagersWithSig(
    bytes calldata data
  ) internal pure returns (ISpoke.SetUserPositionManagers memory params, bytes memory signature) {
    return abi.decode(data[SELECTOR_LENGTH:], (ISpoke.SetUserPositionManagers, bytes));
  }

  /// @notice Decodes the parameters of a `renouncePositionManagerRole` call.
  /// @param data The Spoke calldata.
  /// @return user The address of the user.
  function decodeRenouncePositionManagerRole(
    bytes calldata data
  ) internal pure returns (address user) {
    return abi.decode(data[SELECTOR_LENGTH:], (address));
  }

  /// @notice Decodes the parameters of a `permitReserve` call.
  /// @param data The Spoke calldata.
  /// @return reserveId The reserve identifier.
  /// @return onBehalfOf The address of the user on whose behalf the permit is being used.
  /// @return value The amount of the underlying asset to permit.
  /// @return deadline The deadline for the permit.
  /// @return permitV The v parameter of the permit signature.
  /// @return permitR The r parameter of the permit signature.
  /// @return permitS The s parameter of the permit signature.
  function decodePermitReserve(
    bytes calldata data
  )
    internal
    pure
    returns (
      uint256 reserveId,
      address onBehalfOf,
      uint256 value,
      uint256 deadline,
      uint8 permitV,
      bytes32 permitR,
      bytes32 permitS
    )
  {
    return
      abi.decode(
        data[SELECTOR_LENGTH:],
        (uint256, address, uint256, uint256, uint8, bytes32, bytes32)
      );
  }
}
