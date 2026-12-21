// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {IGate} from 'src/gate/interfaces/IGate.sol';

contract MockGate is IGate {
  error GateRejected();

  bool public rejectAll;
  bytes4 public rejectedSelector;

  function setRejectAll(bool reject) external {
    rejectAll = reject;
  }

  function setRejectedSelector(bytes4 selector) external {
    rejectedSelector = selector;
  }

  function gateCheck(address spoke, address caller, bytes calldata data) external view {
    require(isAllowed(spoke, caller, data), GateRejected());
  }

  function isAllowed(address, address, bytes calldata data) public view returns (bool) {
    return !rejectAll && bytes4(data) != rejectedSelector;
  }
}
