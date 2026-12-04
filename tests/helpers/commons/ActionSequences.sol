// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {Test} from 'forge-std/Test.sol';

/// @title ActionSequences
/// @notice Breadth-first walk over the states that sequences of test actions reach.
abstract contract ActionSequences is Test {
  error ActionSequenceFailed(bytes actions, string reason);

  bytes4 private constant CHEATCODE_ERROR_SELECTOR = bytes4(keccak256('CheatcodeError(string)'));
  bytes4 private constant ERROR_SELECTOR = bytes4(keccak256('Error(string)'));

  mapping(bytes32 state => bool visited) private _visited;
  bytes[] private _paths;

  /// @dev Replays the first path to each state and tries every next action from the same snapshot.
  /// The check returns zero for a reverted or inapplicable action. Fails unless the walk reaches exactly
  /// `expectedStates` states, and stops as soon as it finds more.
  function _checkActionSequences(
    bytes32 initialState,
    uint8 lastAction,
    uint256 expectedStates,
    function(bytes memory) external replay,
    function(bytes memory) external returns (bytes32) check
  ) internal {
    uint256 start = vm.snapshotState();
    _visited[initialState] = true;
    _paths.push('');
    for (uint256 i; i < _paths.length; ++i) {
      bytes memory path = _paths[i];
      uint256 initial = vm.snapshotState();
      try replay(path) {} catch (bytes memory reason) {
        revert ActionSequenceFailed(path, _reasonText(reason));
      }
      uint256 beforeAction = vm.snapshotState();
      bytes32[] memory next = new bytes32[](uint256(lastAction) + 1);
      for (uint256 j; j < next.length; ++j) {
        bytes memory actions = bytes.concat(path, bytes1(uint8(j)));
        try check(actions) returns (bytes32 state) {
          next[j] = state;
        } catch (bytes memory reason) {
          revert ActionSequenceFailed(actions, _reasonText(reason));
        }
        assertTrue(vm.revertToState(beforeAction));
      }
      assertTrue(vm.deleteStateSnapshot(beforeAction));
      assertTrue(vm.revertToStateAndDelete(initial));
      for (uint256 j; j < next.length; ++j) {
        if (next[j] == bytes32(0) || _visited[next[j]]) continue;
        _visited[next[j]] = true;
        _paths.push(bytes.concat(path, bytes1(uint8(j))));
      }
      assertLe(_paths.length, expectedStates, 'reachable states');
    }
    assertEq(_paths.length, expectedStates, 'reachable states');
    assertTrue(vm.revertToStateAndDelete(start));
  }

  /// @dev Unwraps an assertion or `require` message. Other reasons come back as hex.
  function _reasonText(bytes memory reason) private pure returns (string memory) {
    bytes4 selector = bytes4(reason);
    if (reason.length < 4 || (selector != CHEATCODE_ERROR_SELECTOR && selector != ERROR_SELECTOR)) {
      return vm.toString(reason);
    }
    bytes memory message = new bytes(reason.length - 4);
    for (uint256 k; k < message.length; ++k) message[k] = reason[k + 4];
    return abi.decode(message, (string));
  }
}
