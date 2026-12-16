// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {SpokeCalldataDecoder} from 'src/gate/libraries/SpokeCalldataDecoder.sol';
import {ISpokeGate} from 'src/gate/interfaces/ISpokeGate.sol';
import {ISpoke} from 'src/spoke/interfaces/ISpoke.sol';

contract SpokeCalldataDecoderWrapper {
  using SpokeCalldataDecoder for bytes;

  function decodeAction(bytes calldata data) external pure returns (ISpokeGate.Action) {
    return data.decodeAction();
  }

  function decodeOnBehalfOf(
    bytes calldata data,
    ISpokeGate.Action action,
    address caller
  ) external pure returns (address) {
    return data.decodeOnBehalfOf(action, caller);
  }

  function decodeSupply(bytes calldata data) external pure returns (uint256, uint256, address) {
    return data.decodeSupply();
  }

  function decodeWithdraw(bytes calldata data) external pure returns (uint256, uint256, address) {
    return data.decodeWithdraw();
  }

  function decodeBorrow(bytes calldata data) external pure returns (uint256, uint256, address) {
    return data.decodeBorrow();
  }

  function decodeRepay(bytes calldata data) external pure returns (uint256, uint256, address) {
    return data.decodeRepay();
  }

  function decodeSetUsingAsCollateral(
    bytes calldata data
  ) external pure returns (uint256, bool, address) {
    return data.decodeSetUsingAsCollateral();
  }

  function decodeLiquidationCall(
    bytes calldata data
  ) external pure returns (uint256, uint256, address, uint256, bool) {
    return data.decodeLiquidationCall();
  }

  function decodeUpdateUserRiskPremium(bytes calldata data) external pure returns (address) {
    return data.decodeUpdateUserRiskPremium();
  }

  function decodeUpdateUserDynamicConfig(bytes calldata data) external pure returns (address) {
    return data.decodeUpdateUserDynamicConfig();
  }

  function decodeSetUserPositionManager(bytes calldata data) external pure returns (address, bool) {
    return data.decodeSetUserPositionManager();
  }

  function decodeSetUserPositionManagersWithSig(
    bytes calldata data
  ) external pure returns (ISpoke.SetUserPositionManagers memory, bytes memory) {
    return data.decodeSetUserPositionManagersWithSig();
  }

  function decodeRenouncePositionManagerRole(bytes calldata data) external pure returns (address) {
    return data.decodeRenouncePositionManagerRole();
  }

  function decodePermitReserve(
    bytes calldata data
  ) external pure returns (uint256, address, uint256, uint256, uint8, bytes32, bytes32) {
    return data.decodePermitReserve();
  }
}
