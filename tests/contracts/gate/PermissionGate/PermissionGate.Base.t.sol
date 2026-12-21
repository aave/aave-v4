// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import 'tests/setup/Base.t.sol';
import {PermissionGate} from 'src/gate/PermissionGate.sol';
import {ISpokeGate} from 'src/gate/interfaces/ISpokeGate.sol';
import {IGate} from 'src/gate/interfaces/IGate.sol';
import {IPermissionGate} from 'src/gate/interfaces/IPermissionGate.sol';
import {IMulticall} from 'src/interfaces/IMulticall.sol';

contract PermissionGateBaseTest is Base {
  uint8 internal constant MAX_ACTION = uint8(type(ISpokeGate.Action).max);

  PermissionGate internal gate;
  uint256 internal daiReserveId;
  uint256 internal usdxReserveId;

  function setUp() public virtual override {
    super.setUp();
    daiReserveId = _daiReserveId(spoke1);
    usdxReserveId = _usdxReserveId(spoke1);

    _openSupplyPosition(spoke1, daiReserveId, 500_000e18);
    SpokeActions.supplyCollateral({
      spoke: spoke1,
      reserveId: usdxReserveId,
      caller: alice,
      amount: 1_000_000e6,
      onBehalfOf: alice
    });
    SpokeActions.borrow({
      spoke: spoke1,
      reserveId: daiReserveId,
      caller: alice,
      amount: 100_000e18,
      onBehalfOf: alice
    });

    vm.prank(SPOKE_ADMIN);
    spoke1.updatePositionManager(POSITION_MANAGER, true, false);

    gate = PermissionGate(
      AaveV4TestOrchestration.proxify(
        address(new PermissionGate()),
        ADMIN,
        abi.encodeCall(PermissionGate.initialize, (ADMIN))
      )
    );
    vm.prank(SPOKE_ADMIN);
    spoke1.updateGate(address(gate));
  }

  function _setPermissioned(ISpokeGate.Action action, bool permissioned) internal {
    vm.prank(ADMIN);
    gate.setPermissionedAction(action, permissioned);
  }

  function _setPermissioned(ISpokeGate.Action action) internal {
    _setPermissioned(action, true);
  }

  function _setAllPermissioned() internal {
    for (uint8 i; i <= MAX_ACTION; ++i) {
      _setPermissioned(ISpokeGate.Action(i));
    }
  }

  function _setApproved(address account, bool approved) internal {
    vm.prank(ADMIN);
    gate.setApprovedAccount(account, approved);
  }

  function _approve(address account) internal {
    _setApproved(account, true);
  }

  function _authorize(address positionManager) internal {
    vm.prank(ADMIN);
    gate.setAuthorizedPositionManager(address(spoke1), positionManager, true);
  }

  /// @dev Returns whether `action` is only checked on the caller.
  function _isCallerOnly(ISpokeGate.Action action) internal pure returns (bool) {
    return
      action == ISpokeGate.Action.LiquidationCall ||
      action == ISpokeGate.Action.SetUserPositionManager;
  }

  /// @dev Returns Spoke calldata for `action` where `account` is the address parameter checked by the gate, i.e.
  /// the position owner, or the liquidated user and the position manager for caller only actions.
  function _calldata(
    ISpokeGate.Action action,
    address account
  ) internal view returns (bytes memory) {
    if (action == ISpokeGate.Action.Supply) {
      return abi.encodeCall(ISpoke.supply, (usdxReserveId, 1e6, account));
    } else if (action == ISpokeGate.Action.Withdraw) {
      return abi.encodeCall(ISpoke.withdraw, (usdxReserveId, 1e6, account));
    } else if (action == ISpokeGate.Action.Borrow) {
      return abi.encodeCall(ISpoke.borrow, (daiReserveId, 1e18, account));
    } else if (action == ISpokeGate.Action.Repay) {
      return abi.encodeCall(ISpoke.repay, (daiReserveId, 1e18, account));
    } else if (action == ISpokeGate.Action.SetUsingAsCollateral) {
      return abi.encodeCall(ISpoke.setUsingAsCollateral, (daiReserveId, true, account));
    } else if (action == ISpokeGate.Action.LiquidationCall) {
      return
        abi.encodeCall(
          ISpoke.liquidationCall,
          (usdxReserveId, daiReserveId, account, 1_000e18, false)
        );
    } else if (action == ISpokeGate.Action.UpdateUserRiskPremium) {
      return abi.encodeCall(ISpoke.updateUserRiskPremium, (account));
    } else if (action == ISpokeGate.Action.UpdateUserDynamicConfig) {
      return abi.encodeCall(ISpoke.updateUserDynamicConfig, (account));
    } else if (action == ISpokeGate.Action.SetUserPositionManager) {
      return abi.encodeCall(ISpoke.setUserPositionManager, (account, true));
    } else if (action == ISpokeGate.Action.SetUserPositionManagersWithSig) {
      ISpoke.PositionManagerUpdate[] memory updates = new ISpoke.PositionManagerUpdate[](1);
      updates[0] = ISpoke.PositionManagerUpdate(POSITION_MANAGER, true);
      return
        abi.encodeCall(
          ISpoke.setUserPositionManagersWithSig,
          (
            ISpoke.SetUserPositionManagers({
              onBehalfOf: account,
              updates: updates,
              nonce: 0,
              deadline: vm.getBlockTimestamp()
            }),
            new bytes(65)
          )
        );
    } else if (action == ISpokeGate.Action.RenouncePositionManagerRole) {
      return abi.encodeCall(ISpoke.renouncePositionManagerRole, (account));
    } else {
      return
        abi.encodeCall(
          ISpoke.permitReserve,
          (usdxReserveId, account, 1e6, vm.getBlockTimestamp(), 0, bytes32(0), bytes32(0))
        );
    }
  }

  /// @dev Returns an intent signed by alice approving `POSITION_MANAGER`.
  function _signedSetUserPositionManagers()
    internal
    view
    returns (ISpoke.SetUserPositionManagers memory params, bytes memory signature)
  {
    ISpoke.PositionManagerUpdate[] memory updates = new ISpoke.PositionManagerUpdate[](1);
    updates[0] = ISpoke.PositionManagerUpdate(POSITION_MANAGER, true);
    params = ISpoke.SetUserPositionManagers({
      onBehalfOf: alice,
      updates: updates,
      nonce: spoke1.nonces(alice, 0),
      deadline: vm.getBlockTimestamp()
    });
    signature = _sign(alicePk, _getTypedDataHash(spoke1, params));
  }

  /// @dev Makes alice liquidatable by dropping the price of her collateral.
  function _makeAliceLiquidatable() internal {
    _mockReservePrice({spoke: spoke1, reserveId: usdxReserveId, price: 0.1e8});
    assertLt(_getUserHealthFactor(spoke1, alice), HEALTH_FACTOR_LIQUIDATION_THRESHOLD);
  }
}
