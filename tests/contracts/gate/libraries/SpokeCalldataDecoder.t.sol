// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {Test} from 'forge-std/Test.sol';
import {ISpokeGate} from 'src/gate/interfaces/ISpokeGate.sol';
import {IMulticall} from 'src/interfaces/IMulticall.sol';
import {ISpoke} from 'src/spoke/interfaces/ISpoke.sol';
import {SpokeCalldataDecoderWrapper} from 'tests/helpers/mocks/SpokeCalldataDecoderWrapper.sol';

contract SpokeCalldataDecoderTest is Test {
  SpokeCalldataDecoderWrapper internal w;

  function setUp() public {
    w = new SpokeCalldataDecoderWrapper();
  }

  function test_decodeAction_fuzz(bytes memory params) public view {
    bytes4[12] memory selectors = _selectors();
    for (uint256 i; i < selectors.length; ++i) {
      assertEq(
        uint8(w.decodeAction(abi.encodePacked(selectors[i], params))),
        i,
        'selector-only and full calldata'
      );
      assertEq(uint8(w.decodeAction(abi.encodePacked(selectors[i]))), i);
    }
  }

  function test_decodeAction_revertsWith_UnsupportedSelector_fuzz(
    bytes4 selector,
    bytes memory params
  ) public {
    bytes4[12] memory selectors = _selectors();
    for (uint256 i; i < selectors.length; ++i) {
      vm.assume(selector != selectors[i]);
    }

    vm.expectRevert(abi.encodeWithSelector(ISpokeGate.UnsupportedSelector.selector, selector));
    w.decodeAction(abi.encodePacked(selector, params));
  }

  function test_decodeAction_revertsWith_UnsupportedSelector_multicall() public {
    bytes memory data = abi.encodeCall(IMulticall.multicall, (new bytes[](0)));

    vm.expectRevert(
      abi.encodeWithSelector(ISpokeGate.UnsupportedSelector.selector, IMulticall.multicall.selector)
    );
    w.decodeAction(data);
  }

  function test_decodeAction_revertsWith_UnsupportedSelector_restrictedSelector() public {
    bytes memory data = abi.encodeCall(ISpoke.updateGate, (address(0)));

    vm.expectRevert(
      abi.encodeWithSelector(ISpokeGate.UnsupportedSelector.selector, ISpoke.updateGate.selector)
    );
    w.decodeAction(data);
  }

  function test_decodeAction_revertsWith_UnsupportedSelector_emptyData() public {
    vm.expectRevert(abi.encodeWithSelector(ISpokeGate.UnsupportedSelector.selector, bytes4(0)));
    w.decodeAction('');
  }

  function test_decodeAction_revertsWith_UnsupportedSelector_shortData_fuzz(
    bytes32 raw,
    uint256 length
  ) public {
    length = bound(length, 1, 3);
    bytes memory data = _truncate(abi.encodePacked(raw), length);

    // calldata shorter than a selector is right-padded with zeros
    vm.expectRevert(abi.encodeWithSelector(ISpokeGate.UnsupportedSelector.selector, bytes4(data)));
    w.decodeAction(data);
  }

  function test_decodeOnBehalfOf_fuzz(address caller, address onBehalfOf) public view {
    vm.assume(caller != onBehalfOf);

    uint256 count;
    for (uint8 i; i <= uint8(type(ISpokeGate.Action).max); ++i) {
      ISpokeGate.Action action = ISpokeGate.Action(i);
      if (
        action == ISpokeGate.Action.LiquidationCall ||
        action == ISpokeGate.Action.SetUserPositionManager
      ) {
        continue;
      }
      assertEq(
        w.decodeOnBehalfOf(_delegatingCalldata(action, onBehalfOf), action, caller),
        onBehalfOf
      );
      ++count;
    }
    assertEq(count, 10);
  }

  function test_decodeOnBehalfOf_liquidationCall_fuzz(
    address caller,
    uint256 collateralReserveId,
    uint256 debtReserveId,
    address user,
    uint256 debtToCover,
    bool receiveShares
  ) public view {
    vm.assume(caller != user);
    bytes memory data = abi.encodeCall(
      ISpoke.liquidationCall,
      (collateralReserveId, debtReserveId, user, debtToCover, receiveShares)
    );

    assertEq(w.decodeOnBehalfOf(data, ISpokeGate.Action.LiquidationCall, caller), caller);
  }

  function test_decodeOnBehalfOf_setUserPositionManager_fuzz(
    address caller,
    address positionManager,
    bool approve
  ) public view {
    vm.assume(caller != positionManager);
    bytes memory data = abi.encodeCall(ISpoke.setUserPositionManager, (positionManager, approve));

    assertEq(w.decodeOnBehalfOf(data, ISpokeGate.Action.SetUserPositionManager, caller), caller);
  }

  function test_decodeSupply_fuzz(
    uint256 reserveId,
    uint256 amount,
    address onBehalfOf
  ) public view {
    (uint256 decodedReserveId, uint256 decodedAmount, address decodedOnBehalfOf) = w.decodeSupply(
      abi.encodeCall(ISpoke.supply, (reserveId, amount, onBehalfOf))
    );
    assertEq(decodedReserveId, reserveId);
    assertEq(decodedAmount, amount);
    assertEq(decodedOnBehalfOf, onBehalfOf);
  }

  function test_decodeWithdraw_fuzz(
    uint256 reserveId,
    uint256 amount,
    address onBehalfOf
  ) public view {
    (uint256 decodedReserveId, uint256 decodedAmount, address decodedOnBehalfOf) = w.decodeWithdraw(
      abi.encodeCall(ISpoke.withdraw, (reserveId, amount, onBehalfOf))
    );
    assertEq(decodedReserveId, reserveId);
    assertEq(decodedAmount, amount);
    assertEq(decodedOnBehalfOf, onBehalfOf);
  }

  function test_decodeBorrow_fuzz(
    uint256 reserveId,
    uint256 amount,
    address onBehalfOf
  ) public view {
    (uint256 decodedReserveId, uint256 decodedAmount, address decodedOnBehalfOf) = w.decodeBorrow(
      abi.encodeCall(ISpoke.borrow, (reserveId, amount, onBehalfOf))
    );
    assertEq(decodedReserveId, reserveId);
    assertEq(decodedAmount, amount);
    assertEq(decodedOnBehalfOf, onBehalfOf);
  }

  function test_decodeRepay_fuzz(
    uint256 reserveId,
    uint256 amount,
    address onBehalfOf
  ) public view {
    (uint256 decodedReserveId, uint256 decodedAmount, address decodedOnBehalfOf) = w.decodeRepay(
      abi.encodeCall(ISpoke.repay, (reserveId, amount, onBehalfOf))
    );
    assertEq(decodedReserveId, reserveId);
    assertEq(decodedAmount, amount);
    assertEq(decodedOnBehalfOf, onBehalfOf);
  }

  function test_decodeSetUsingAsCollateral_fuzz(
    uint256 reserveId,
    bool usingAsCollateral,
    address onBehalfOf
  ) public view {
    (uint256 decodedReserveId, bool decodedUsingAsCollateral, address decodedOnBehalfOf) = w
      .decodeSetUsingAsCollateral(
        abi.encodeCall(ISpoke.setUsingAsCollateral, (reserveId, usingAsCollateral, onBehalfOf))
      );
    assertEq(decodedReserveId, reserveId);
    assertEq(decodedUsingAsCollateral, usingAsCollateral);
    assertEq(decodedOnBehalfOf, onBehalfOf);
  }

  function test_decodeLiquidationCall_fuzz(
    uint256 collateralReserveId,
    uint256 debtReserveId,
    address user,
    uint256 debtToCover,
    bool receiveShares
  ) public view {
    (
      uint256 decodedCollateralReserveId,
      uint256 decodedDebtReserveId,
      address decodedUser,
      uint256 decodedDebtToCover,
      bool decodedReceiveShares
    ) = w.decodeLiquidationCall(
        abi.encodeCall(
          ISpoke.liquidationCall,
          (collateralReserveId, debtReserveId, user, debtToCover, receiveShares)
        )
      );
    assertEq(decodedCollateralReserveId, collateralReserveId);
    assertEq(decodedDebtReserveId, debtReserveId);
    assertEq(decodedUser, user);
    assertEq(decodedDebtToCover, debtToCover);
    assertEq(decodedReceiveShares, receiveShares);
  }

  function test_decodeUpdateUserRiskPremium_fuzz(address onBehalfOf) public view {
    assertEq(
      w.decodeUpdateUserRiskPremium(abi.encodeCall(ISpoke.updateUserRiskPremium, (onBehalfOf))),
      onBehalfOf
    );
  }

  function test_decodeUpdateUserDynamicConfig_fuzz(address onBehalfOf) public view {
    assertEq(
      w.decodeUpdateUserDynamicConfig(abi.encodeCall(ISpoke.updateUserDynamicConfig, (onBehalfOf))),
      onBehalfOf
    );
  }

  function test_decodeSetUserPositionManager_fuzz(
    address positionManager,
    bool approve
  ) public view {
    (address decodedPositionManager, bool decodedApprove) = w.decodeSetUserPositionManager(
      abi.encodeCall(ISpoke.setUserPositionManager, (positionManager, approve))
    );
    assertEq(decodedPositionManager, positionManager);
    assertEq(decodedApprove, approve);
  }

  function test_decodeSetUserPositionManagersWithSig_fuzz(
    ISpoke.SetUserPositionManagers memory params,
    bytes memory signature
  ) public view {
    (ISpoke.SetUserPositionManagers memory decodedParams, bytes memory decodedSignature) = w
      .decodeSetUserPositionManagersWithSig(
        abi.encodeCall(ISpoke.setUserPositionManagersWithSig, (params, signature))
      );
    assertEq(decodedParams.onBehalfOf, params.onBehalfOf);
    assertEq(decodedParams.nonce, params.nonce);
    assertEq(decodedParams.deadline, params.deadline);
    assertEq(decodedParams.updates.length, params.updates.length);
    for (uint256 i; i < params.updates.length; ++i) {
      assertEq(decodedParams.updates[i].positionManager, params.updates[i].positionManager);
      assertEq(decodedParams.updates[i].approve, params.updates[i].approve);
    }
    assertEq(decodedSignature, signature);
  }

  function test_decodeRenouncePositionManagerRole_fuzz(address user) public view {
    assertEq(
      w.decodeRenouncePositionManagerRole(
        abi.encodeCall(ISpoke.renouncePositionManagerRole, (user))
      ),
      user
    );
  }

  function test_decodePermitReserve_fuzz(
    uint256 reserveId,
    address onBehalfOf,
    uint256 value,
    uint256 deadline,
    uint8 permitV,
    bytes32 permitR,
    bytes32 permitS
  ) public view {
    (
      uint256 decodedReserveId,
      address decodedOnBehalfOf,
      uint256 decodedValue,
      uint256 decodedDeadline,
      uint8 decodedPermitV,
      bytes32 decodedPermitR,
      bytes32 decodedPermitS
    ) = w.decodePermitReserve(
        abi.encodeCall(
          ISpoke.permitReserve,
          (reserveId, onBehalfOf, value, deadline, permitV, permitR, permitS)
        )
      );
    assertEq(decodedReserveId, reserveId);
    assertEq(decodedOnBehalfOf, onBehalfOf);
    assertEq(decodedValue, value);
    assertEq(decodedDeadline, deadline);
    assertEq(decodedPermitV, permitV);
    assertEq(decodedPermitR, permitR);
    assertEq(decodedPermitS, permitS);
  }

  function test_decodeSupply_revertsWith_truncatedCalldata_fuzz(uint256 length) public {
    bytes memory data = abi.encodeCall(ISpoke.supply, (1, 1e18, address(this)));
    length = bound(length, 0, data.length - 1);

    vm.expectRevert();
    w.decodeSupply(_truncate(data, length));
  }

  function test_decodeSupply_revertsWith_dirtyAddress() public {
    bytes memory data = abi.encodeWithSelector(
      ISpoke.supply.selector,
      uint256(1),
      uint256(1e18),
      uint256(type(uint160).max) + 1
    );

    vm.expectRevert();
    w.decodeSupply(data);
  }

  function test_decodeSetUserPositionManagersWithSig_revertsWith_truncatedCalldata_fuzz(
    uint256 length
  ) public {
    ISpoke.PositionManagerUpdate[] memory updates = new ISpoke.PositionManagerUpdate[](2);
    updates[0] = ISpoke.PositionManagerUpdate(address(1), true);
    updates[1] = ISpoke.PositionManagerUpdate(address(2), false);
    bytes memory data = abi.encodeCall(
      ISpoke.setUserPositionManagersWithSig,
      (
        ISpoke.SetUserPositionManagers({
          onBehalfOf: address(this),
          updates: updates,
          nonce: 1,
          deadline: 2
        }),
        new bytes(65)
      )
    );
    // the decoder does not check the trailing padding of the signature bytes
    length = bound(length, 0, data.length - 32);

    vm.expectRevert();
    w.decodeSetUserPositionManagersWithSig(_truncate(data, length));
  }

  function _selectors() internal pure returns (bytes4[12] memory) {
    return
      [
        ISpoke.supply.selector,
        ISpoke.withdraw.selector,
        ISpoke.borrow.selector,
        ISpoke.repay.selector,
        ISpoke.setUsingAsCollateral.selector,
        ISpoke.liquidationCall.selector,
        ISpoke.updateUserRiskPremium.selector,
        ISpoke.updateUserDynamicConfig.selector,
        ISpoke.setUserPositionManager.selector,
        ISpoke.setUserPositionManagersWithSig.selector,
        ISpoke.renouncePositionManagerRole.selector,
        ISpoke.permitReserve.selector
      ];
  }

  /// @dev Returns Spoke calldata for a delegating `action` acting on behalf of `onBehalfOf`.
  function _delegatingCalldata(
    ISpokeGate.Action action,
    address onBehalfOf
  ) internal pure returns (bytes memory) {
    if (action == ISpokeGate.Action.Supply) {
      return abi.encodeCall(ISpoke.supply, (1, 1e18, onBehalfOf));
    } else if (action == ISpokeGate.Action.Withdraw) {
      return abi.encodeCall(ISpoke.withdraw, (1, 1e18, onBehalfOf));
    } else if (action == ISpokeGate.Action.Borrow) {
      return abi.encodeCall(ISpoke.borrow, (1, 1e18, onBehalfOf));
    } else if (action == ISpokeGate.Action.Repay) {
      return abi.encodeCall(ISpoke.repay, (1, 1e18, onBehalfOf));
    } else if (action == ISpokeGate.Action.SetUsingAsCollateral) {
      return abi.encodeCall(ISpoke.setUsingAsCollateral, (1, true, onBehalfOf));
    } else if (action == ISpokeGate.Action.UpdateUserRiskPremium) {
      return abi.encodeCall(ISpoke.updateUserRiskPremium, (onBehalfOf));
    } else if (action == ISpokeGate.Action.UpdateUserDynamicConfig) {
      return abi.encodeCall(ISpoke.updateUserDynamicConfig, (onBehalfOf));
    } else if (action == ISpokeGate.Action.SetUserPositionManagersWithSig) {
      ISpoke.PositionManagerUpdate[] memory updates = new ISpoke.PositionManagerUpdate[](1);
      updates[0] = ISpoke.PositionManagerUpdate(address(1), true);
      return
        abi.encodeCall(
          ISpoke.setUserPositionManagersWithSig,
          (
            ISpoke.SetUserPositionManagers({
              onBehalfOf: onBehalfOf,
              updates: updates,
              nonce: 1,
              deadline: 2
            }),
            new bytes(65)
          )
        );
    } else if (action == ISpokeGate.Action.RenouncePositionManagerRole) {
      return abi.encodeCall(ISpoke.renouncePositionManagerRole, (onBehalfOf));
    } else {
      return
        abi.encodeCall(
          ISpoke.permitReserve,
          (1, onBehalfOf, 1e18, 2, 27, bytes32(uint256(3)), bytes32(uint256(4)))
        );
    }
  }

  function _truncate(bytes memory data, uint256 length) internal pure returns (bytes memory) {
    assembly ('memory-safe') {
      mstore(data, length)
    }
    return data;
  }
}
