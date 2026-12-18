// SPDX-License-Identifier: LicenseRef-BUSL
pragma solidity ^0.8.0;

import {IGate} from 'src/gate/interfaces/IGate.sol';

/// @title ISpokeGate
/// @author Aave Labs
/// @notice Base interface for gates checking user actions on a Spoke.
interface ISpokeGate is IGate {
  /// @notice Spoke actions checked by the gate.
  enum Action {
    Supply,
    Withdraw,
    Borrow,
    Repay,
    SetUsingAsCollateral,
    LiquidationCall,
    UpdateUserRiskPremium,
    UpdateUserDynamicConfig,
    SetUserPositionManager,
    SetUserPositionManagersWithSig,
    RenouncePositionManagerRole,
    PermitReserve
  }

  /// @notice Thrown when the Spoke calldata has a selector which does not match any action.
  /// @param selector The selector of the Spoke calldata.
  error UnsupportedSelector(bytes4 selector);
}
