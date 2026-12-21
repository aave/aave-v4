// SPDX-License-Identifier: LicenseRef-BUSL
pragma solidity 0.8.28;

import {SpokeCalldataDecoder} from 'src/gate/libraries/SpokeCalldataDecoder.sol';
import {IGate} from 'src/gate/interfaces/IGate.sol';
import {ISpokeGate} from 'src/gate/interfaces/ISpokeGate.sol';

/// @title BaseSpokeGate
/// @author Aave Labs
/// @notice Base implementation of a gate, routing the Spoke calldata to the check of its action.
/// @dev Spoke calldata with an unsupported selector is rejected.
abstract contract BaseSpokeGate is ISpokeGate {
  using SpokeCalldataDecoder for bytes;

  /// @inheritdoc IGate
  function gateCheck(address spoke, address caller, bytes calldata data) external view virtual {
    _checkAction({spoke: spoke, caller: caller, action: data.decodeAction(), data: data});
  }

  /// @inheritdoc IGate
  /// @dev Returns false for any revert of `gateCheck`, including an unsupported selector.
  function isAllowed(
    address spoke,
    address caller,
    bytes calldata data
  ) external view returns (bool) {
    try this.gateCheck(spoke, caller, data) {
      return true;
    } catch {
      return false;
    }
  }

  /// @dev Must revert if `caller` is not allowed to perform `action` with the calldata `data` on `spoke`.
  function _checkAction(
    address spoke,
    address caller,
    Action action,
    bytes calldata data
  ) internal view virtual;
}
