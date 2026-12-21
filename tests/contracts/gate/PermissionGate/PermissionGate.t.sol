// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import 'tests/contracts/gate/PermissionGate/PermissionGate.Base.t.sol';

contract PermissionGateTest is PermissionGateBaseTest {
  function test_initialize() public {
    assertEq(gate.owner(), ADMIN);
    assertEq(_getProxyInitializedVersion(address(gate)), gate.GATE_REVISION());
    assertEq(gate.GATE_REVISION(), 1);

    vm.expectRevert(Initializable.InvalidInitialization.selector);
    gate.initialize(alice);
  }

  function test_implementation_initialize_revertsWith_InvalidInitialization() public {
    PermissionGate implementation = new PermissionGate();

    vm.expectRevert(Initializable.InvalidInitialization.selector);
    implementation.initialize(alice);
  }

  function test_setPermissionedAction_fuzz(uint256 actionSeed, bool permissioned) public {
    ISpokeGate.Action action = ISpokeGate.Action(bound(actionSeed, 0, MAX_ACTION));

    vm.expectEmit(address(gate));
    emit IPermissionGate.SetPermissionedAction(action, permissioned);
    vm.prank(ADMIN);
    gate.setPermissionedAction(action, permissioned);

    for (uint8 i; i <= MAX_ACTION; ++i) {
      ISpokeGate.Action other = ISpokeGate.Action(i);
      assertEq(gate.isActionPermissioned(other), other == action && permissioned);
    }
  }

  function test_setPermissionedAction_unset() public {
    _setPermissioned(ISpokeGate.Action.Borrow);
    _setPermissioned(ISpokeGate.Action.PermitReserve);

    vm.expectEmit(address(gate));
    emit IPermissionGate.SetPermissionedAction(ISpokeGate.Action.Borrow, false);
    vm.prank(ADMIN);
    gate.setPermissionedAction(ISpokeGate.Action.Borrow, false);

    assertFalse(gate.isActionPermissioned(ISpokeGate.Action.Borrow));
    assertTrue(gate.isActionPermissioned(ISpokeGate.Action.PermitReserve));
  }

  function test_setPermissionedAction_revertsWith_OwnableUnauthorizedAccount_fuzz(
    address caller
  ) public {
    vm.assume(caller != ADMIN && caller != _getProxyAdminAddress(address(gate)));

    vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, caller));
    vm.prank(caller);
    gate.setPermissionedAction(ISpokeGate.Action.Supply, true);
  }

  function test_setApprovedAccount_fuzz(address account, bool approved) public {
    vm.expectEmit(address(gate));
    emit IPermissionGate.SetApprovedAccount(account, approved);
    vm.prank(ADMIN);
    gate.setApprovedAccount(account, approved);

    assertEq(gate.isApprovedAccount(account), approved);
  }

  function test_setApprovedAccount_revoke() public {
    _approve(alice);
    _approve(bob);

    vm.expectEmit(address(gate));
    emit IPermissionGate.SetApprovedAccount(alice, false);
    vm.prank(ADMIN);
    gate.setApprovedAccount(alice, false);

    assertFalse(gate.isApprovedAccount(alice));
    assertTrue(gate.isApprovedAccount(bob));
  }

  function test_setApprovedAccount_revertsWith_OwnableUnauthorizedAccount_fuzz(
    address caller
  ) public {
    vm.assume(caller != ADMIN && caller != _getProxyAdminAddress(address(gate)));

    vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, caller));
    vm.prank(caller);
    gate.setApprovedAccount(caller, true);
  }

  function test_setAuthorizedPositionManager_fuzz(
    address spoke,
    address positionManager,
    bool authorized
  ) public {
    vm.expectEmit(address(gate));
    emit IPermissionGate.SetAuthorizedPositionManager(spoke, positionManager, authorized);
    vm.prank(ADMIN);
    gate.setAuthorizedPositionManager(spoke, positionManager, authorized);

    assertEq(gate.isAuthorizedPositionManager(spoke, positionManager), authorized);
  }

  function test_setAuthorizedPositionManager_onlyAppliesToSpoke_fuzz(
    address spoke,
    address otherSpoke,
    address positionManager
  ) public {
    vm.assume(spoke != otherSpoke);

    vm.prank(ADMIN);
    gate.setAuthorizedPositionManager(spoke, positionManager, true);

    assertTrue(gate.isAuthorizedPositionManager(spoke, positionManager));
    assertFalse(gate.isAuthorizedPositionManager(otherSpoke, positionManager));
  }

  function test_setAuthorizedPositionManager_revertsWith_OwnableUnauthorizedAccount_fuzz(
    address caller
  ) public {
    vm.assume(caller != ADMIN && caller != _getProxyAdminAddress(address(gate)));

    vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, caller));
    vm.prank(caller);
    gate.setAuthorizedPositionManager(address(spoke1), caller, true);
  }

  function test_gateCheck_notPermissioned_fuzz(address caller, address account) public view {
    for (uint8 i; i <= MAX_ACTION; ++i) {
      gate.gateCheck(address(spoke1), caller, _calldata(ISpokeGate.Action(i), account));
      gate.gateCheck(address(spoke1), ADMIN, _calldata(ISpokeGate.Action(i), account));
    }
  }

  function test_gateCheck_revertsWith_AccountNotApproved_caller_fuzz(
    address caller,
    address account
  ) public {
    vm.assume(caller != account);
    _setAllPermissioned();
    _approve(account);

    for (uint8 i; i <= MAX_ACTION; ++i) {
      vm.expectRevert(abi.encodeWithSelector(IPermissionGate.AccountNotApproved.selector, caller));
      gate.gateCheck(address(spoke1), caller, _calldata(ISpokeGate.Action(i), account));
    }
  }

  function test_gateCheck_revertsWith_AccountNotApproved_onBehalfOf_fuzz(
    address caller,
    address onBehalfOf
  ) public {
    vm.assume(caller != onBehalfOf);
    _setAllPermissioned();
    _approve(caller);

    uint256 reverts;
    vm.startPrank(address(spoke1));
    for (uint8 i; i <= MAX_ACTION; ++i) {
      ISpokeGate.Action action = ISpokeGate.Action(i);
      if (_isCallerOnly(action)) {
        gate.gateCheck(address(spoke1), caller, _calldata(action, onBehalfOf));
      } else {
        vm.expectRevert(
          abi.encodeWithSelector(IPermissionGate.AccountNotApproved.selector, onBehalfOf)
        );
        gate.gateCheck(address(spoke1), caller, _calldata(action, onBehalfOf));
        ++reverts;
      }
    }
    vm.stopPrank();
    assertEq(reverts, 10);
  }

  function test_gateCheck_authorizedPositionManager_onBehalfOfNotApproved_fuzz(
    address onBehalfOf
  ) public {
    address positionManager = makeAddr('authorizedPositionManager');
    vm.assume(onBehalfOf != positionManager);
    _setAllPermissioned();
    _approve(positionManager);
    _authorize(positionManager);

    for (uint8 i; i <= MAX_ACTION; ++i) {
      gate.gateCheck(address(spoke1), positionManager, _calldata(ISpokeGate.Action(i), onBehalfOf));
    }
  }

  function test_gateCheck_authorizedPositionManager_otherSpoke_revertsWith_AccountNotApproved_fuzz(
    address otherSpoke,
    address onBehalfOf
  ) public {
    address positionManager = makeAddr('authorizedPositionManager');
    vm.assume(otherSpoke != address(spoke1) && onBehalfOf != positionManager);
    _setPermissioned(ISpokeGate.Action.Withdraw);
    _approve(positionManager);
    _authorize(positionManager);
    bytes memory data = _calldata(ISpokeGate.Action.Withdraw, onBehalfOf);

    gate.gateCheck(address(spoke1), positionManager, data);
    vm.expectRevert(
      abi.encodeWithSelector(IPermissionGate.AccountNotApproved.selector, onBehalfOf)
    );
    gate.gateCheck(otherSpoke, positionManager, data);
  }

  function test_gateCheck_authorizedPositionManagerNotApproved_revertsWith_AccountNotApproved_fuzz(
    address onBehalfOf
  ) public {
    address positionManager = makeAddr('authorizedPositionManager');
    _setPermissioned(ISpokeGate.Action.Withdraw);
    _approve(onBehalfOf);
    _authorize(positionManager);

    vm.expectRevert(
      abi.encodeWithSelector(IPermissionGate.AccountNotApproved.selector, positionManager)
    );
    gate.gateCheck(
      address(spoke1),
      positionManager,
      _calldata(ISpokeGate.Action.Withdraw, onBehalfOf)
    );
  }

  function test_gateCheck_positionManagerNotAuthorized_revertsWith_AccountNotApproved_fuzz(
    address onBehalfOf
  ) public {
    address positionManager = makeAddr('positionManager');
    vm.assume(onBehalfOf != positionManager);
    vm.prank(SPOKE_ADMIN);
    spoke1.updatePositionManager(positionManager, true, true);
    _setPermissioned(ISpokeGate.Action.Withdraw);
    _approve(positionManager);

    vm.expectRevert(
      abi.encodeWithSelector(IPermissionGate.AccountNotApproved.selector, onBehalfOf)
    );
    gate.gateCheck(
      address(spoke1),
      positionManager,
      _calldata(ISpokeGate.Action.Withdraw, onBehalfOf)
    );
  }

  function test_gateCheck_bothApproved_fuzz(address caller, address onBehalfOf) public {
    _setAllPermissioned();
    _approve(caller);
    _approve(onBehalfOf);

    for (uint8 i; i <= MAX_ACTION; ++i) {
      gate.gateCheck(address(spoke1), caller, _calldata(ISpokeGate.Action(i), onBehalfOf));
    }
  }

  function test_gateCheck_callerIsOnBehalfOf_fuzz(address caller) public {
    _setAllPermissioned();
    _approve(caller);

    for (uint8 i; i <= MAX_ACTION; ++i) {
      gate.gateCheck(address(spoke1), caller, _calldata(ISpokeGate.Action(i), caller));
    }
  }

  function test_gateCheck_liquidationCall_onlyChecksCaller_fuzz(
    address caller,
    uint256 collateralReserveId,
    uint256 debtReserveId,
    address user,
    uint256 debtToCover,
    bool receiveShares
  ) public {
    vm.assume(caller != user);
    _setPermissioned(ISpokeGate.Action.LiquidationCall);
    bytes memory data = abi.encodeCall(
      ISpoke.liquidationCall,
      (collateralReserveId, debtReserveId, user, debtToCover, receiveShares)
    );

    vm.expectRevert(abi.encodeWithSelector(IPermissionGate.AccountNotApproved.selector, caller));
    gate.gateCheck(address(spoke1), caller, data);

    _approve(caller);
    gate.gateCheck(address(spoke1), caller, data);
  }

  function test_gateCheck_liquidationCall_receiveShares_fuzz(
    address caller,
    address user,
    bool supplyPermissioned,
    bool receiveShares
  ) public {
    vm.assume(caller != user);
    _setPermissioned(ISpokeGate.Action.Supply, supplyPermissioned);
    bytes memory data = abi.encodeCall(
      ISpoke.liquidationCall,
      (usdxReserveId, daiReserveId, user, 1_000e18, receiveShares)
    );

    if (supplyPermissioned && receiveShares) {
      vm.expectRevert(abi.encodeWithSelector(IPermissionGate.AccountNotApproved.selector, caller));
      gate.gateCheck(address(spoke1), caller, data);
      _approve(caller);
    }
    gate.gateCheck(address(spoke1), caller, data);
  }

  function test_gateCheck_setUserPositionManager_onlyChecksCaller_fuzz(
    address caller,
    address positionManager,
    bool approve
  ) public {
    vm.assume(caller != positionManager);
    _setPermissioned(ISpokeGate.Action.SetUserPositionManager);
    bytes memory data = abi.encodeCall(ISpoke.setUserPositionManager, (positionManager, approve));

    vm.expectRevert(abi.encodeWithSelector(IPermissionGate.AccountNotApproved.selector, caller));
    gate.gateCheck(address(spoke1), caller, data);

    _approve(caller);
    gate.gateCheck(address(spoke1), caller, data);
  }

  function test_gateCheck_permissionedActionOnlyRestrictsItself_fuzz(
    address caller,
    address account
  ) public {
    for (uint8 i; i <= MAX_ACTION; ++i) {
      _setPermissioned(ISpokeGate.Action(i), true);
      for (uint8 j; j <= MAX_ACTION; ++j) {
        if (i == j) {
          vm.expectRevert(
            abi.encodeWithSelector(IPermissionGate.AccountNotApproved.selector, caller)
          );
        }
        gate.gateCheck(address(spoke1), caller, _calldata(ISpokeGate.Action(j), account));
      }
      _setPermissioned(ISpokeGate.Action(i), false);
    }
  }

  function test_gateCheck_revertsWith_UnsupportedSelector_fuzz(
    address caller,
    bytes4 selector,
    bytes memory params
  ) public {
    for (uint8 i; i <= MAX_ACTION; ++i) {
      vm.assume(selector != bytes4(_calldata(ISpokeGate.Action(i), caller)));
    }

    vm.expectRevert(abi.encodeWithSelector(ISpokeGate.UnsupportedSelector.selector, selector));
    gate.gateCheck(address(spoke1), caller, abi.encodePacked(selector, params));
  }

  function test_gateCheck_revertsWith_UnsupportedSelector_multicall() public {
    bytes[] memory calls = new bytes[](1);
    calls[0] = _calldata(ISpokeGate.Action.Supply, alice);

    vm.expectRevert(
      abi.encodeWithSelector(ISpokeGate.UnsupportedSelector.selector, IMulticall.multicall.selector)
    );
    gate.gateCheck(address(spoke1), alice, abi.encodeCall(IMulticall.multicall, (calls)));
  }

  function test_isAllowed_fuzz(address caller, address onBehalfOf) public {
    vm.assume(caller != onBehalfOf);
    for (uint8 i; i <= MAX_ACTION; ++i) {
      assertTrue(
        gate.isAllowed(address(spoke1), caller, _calldata(ISpokeGate.Action(i), onBehalfOf))
      );
    }

    _setAllPermissioned();
    for (uint8 i; i <= MAX_ACTION; ++i) {
      assertFalse(
        gate.isAllowed(address(spoke1), caller, _calldata(ISpokeGate.Action(i), onBehalfOf))
      );
    }

    _approve(caller);
    for (uint8 i; i <= MAX_ACTION; ++i) {
      ISpokeGate.Action action = ISpokeGate.Action(i);
      assertEq(
        gate.isAllowed(address(spoke1), caller, _calldata(action, onBehalfOf)),
        _isCallerOnly(action)
      );
    }

    _approve(onBehalfOf);
    for (uint8 i; i <= MAX_ACTION; ++i) {
      assertTrue(
        gate.isAllowed(address(spoke1), caller, _calldata(ISpokeGate.Action(i), onBehalfOf))
      );
    }
  }

  function test_isAllowed_unsupportedSelector_fuzz(
    address caller,
    bytes4 selector,
    bytes memory params
  ) public view {
    for (uint8 i; i <= MAX_ACTION; ++i) {
      vm.assume(selector != bytes4(_calldata(ISpokeGate.Action(i), caller)));
    }

    assertFalse(gate.isAllowed(address(spoke1), caller, abi.encodePacked(selector, params)));
  }
}
