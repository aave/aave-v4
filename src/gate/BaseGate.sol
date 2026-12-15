// SPDX-License-Identifier: LicenseRef-BUSL
pragma solidity 0.8.28;

import {SpokeCalldataDecoder} from 'src/gate/libraries/SpokeCalldataDecoder.sol';
import {IGate} from 'src/gate/interfaces/IGate.sol';
import {IBaseGate} from 'src/gate/interfaces/IBaseGate.sol';

/// @title BaseGate
/// @author Aave Labs
/// @notice Base implementation of a gate, routing the Spoke calldata to the check of its action.
/// @dev Spoke calldata with an unsupported selector is rejected.
abstract contract BaseGate is IBaseGate {
  using SpokeCalldataDecoder for bytes;

  /// @inheritdoc IGate
  function gateCheck(address caller, bytes calldata data) external view virtual {
    _checkAction({caller: caller, action: data.decodeAction(), data: data});
  }

  /// @dev Must revert if `caller` is not allowed to perform `action` with the Spoke calldata `data`.
  function _checkAction(address caller, Action action, bytes calldata data) internal view virtual;
}
