// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import 'tests/contracts/gate/PermissionGate/PermissionGate.Base.t.sol';

contract PermissionGateSpokeTest is PermissionGateBaseTest {
  function test_supply_revertsWith_AccountNotApproved() public {
    _setPermissioned(ISpokeGate.Action.Supply);

    vm.expectRevert(abi.encodeWithSelector(IPermissionGate.AccountNotApproved.selector, alice));
    vm.prank(alice);
    spoke1.supply(usdxReserveId, 1e6, alice);
  }

  function test_supply_approved() public {
    _setPermissioned(ISpokeGate.Action.Supply);
    _approve(alice);
    uint256 suppliedAssets = spoke1.getUserSuppliedAssets(usdxReserveId, alice);

    vm.prank(alice);
    spoke1.supply(usdxReserveId, 1e6, alice);

    assertEq(spoke1.getUserSuppliedAssets(usdxReserveId, alice), suppliedAssets + 1e6);
  }

  function test_withdraw_revertsWith_AccountNotApproved() public {
    _setPermissioned(ISpokeGate.Action.Withdraw);

    vm.expectRevert(abi.encodeWithSelector(IPermissionGate.AccountNotApproved.selector, alice));
    vm.prank(alice);
    spoke1.withdraw(usdxReserveId, 1e6, alice);
  }

  function test_withdraw_approved() public {
    _setPermissioned(ISpokeGate.Action.Withdraw);
    _approve(alice);
    uint256 suppliedAssets = spoke1.getUserSuppliedAssets(usdxReserveId, alice);

    vm.prank(alice);
    spoke1.withdraw(usdxReserveId, 1e6, alice);

    assertEq(spoke1.getUserSuppliedAssets(usdxReserveId, alice), suppliedAssets - 1e6);
  }

  function test_borrow_revertsWith_AccountNotApproved() public {
    _setPermissioned(ISpokeGate.Action.Borrow);

    vm.expectRevert(abi.encodeWithSelector(IPermissionGate.AccountNotApproved.selector, alice));
    vm.prank(alice);
    spoke1.borrow(daiReserveId, 1e18, alice);
  }

  function test_borrow_approved() public {
    _setPermissioned(ISpokeGate.Action.Borrow);
    _approve(alice);
    uint256 totalDebt = spoke1.getUserTotalDebt(daiReserveId, alice);

    vm.prank(alice);
    spoke1.borrow(daiReserveId, 1e18, alice);

    assertApproxEqAbs(spoke1.getUserTotalDebt(daiReserveId, alice), totalDebt + 1e18, 1);
  }

  function test_repay_revertsWith_AccountNotApproved() public {
    _setPermissioned(ISpokeGate.Action.Repay);

    vm.expectRevert(abi.encodeWithSelector(IPermissionGate.AccountNotApproved.selector, alice));
    vm.prank(alice);
    spoke1.repay(daiReserveId, 1e18, alice);
  }

  function test_repay_approved() public {
    _setPermissioned(ISpokeGate.Action.Repay);
    _approve(alice);
    uint256 totalDebt = spoke1.getUserTotalDebt(daiReserveId, alice);

    vm.prank(alice);
    spoke1.repay(daiReserveId, 1e18, alice);

    assertApproxEqAbs(spoke1.getUserTotalDebt(daiReserveId, alice), totalDebt - 1e18, 1);
  }

  function test_setUsingAsCollateral_revertsWith_AccountNotApproved() public {
    _setPermissioned(ISpokeGate.Action.SetUsingAsCollateral);

    vm.expectRevert(abi.encodeWithSelector(IPermissionGate.AccountNotApproved.selector, alice));
    vm.prank(alice);
    spoke1.setUsingAsCollateral(daiReserveId, true, alice);
  }

  function test_setUsingAsCollateral_approved() public {
    _setPermissioned(ISpokeGate.Action.SetUsingAsCollateral);
    _approve(alice);

    vm.prank(alice);
    spoke1.setUsingAsCollateral(daiReserveId, true, alice);

    assertTrue(_isUsingAsCollateral(spoke1, daiReserveId, alice));
  }

  function test_liquidationCall_revertsWith_AccountNotApproved() public {
    _setPermissioned(ISpokeGate.Action.LiquidationCall);
    // the liquidated user being approved does not matter
    _approve(alice);
    _makeAliceLiquidatable();

    vm.expectRevert(abi.encodeWithSelector(IPermissionGate.AccountNotApproved.selector, bob));
    vm.prank(bob);
    spoke1.liquidationCall(usdxReserveId, daiReserveId, alice, 1_000e18, false);
  }

  function test_liquidationCall_receiveShares_revertsWith_AccountNotApproved() public {
    _setPermissioned(ISpokeGate.Action.Supply);
    _makeAliceLiquidatable();

    vm.expectRevert(abi.encodeWithSelector(IPermissionGate.AccountNotApproved.selector, bob));
    vm.prank(bob);
    spoke1.liquidationCall(usdxReserveId, daiReserveId, alice, 1_000e18, true);

    vm.prank(bob);
    spoke1.liquidationCall(usdxReserveId, daiReserveId, alice, 1_000e18, false);
  }

  function test_liquidationCall_receiveShares_approved() public {
    _setPermissioned(ISpokeGate.Action.Supply);
    _approve(bob);
    _makeAliceLiquidatable();
    uint256 suppliedShares = spoke1.getUserSuppliedShares(usdxReserveId, bob);

    vm.prank(bob);
    spoke1.liquidationCall(usdxReserveId, daiReserveId, alice, 1_000e18, true);

    assertGt(spoke1.getUserSuppliedShares(usdxReserveId, bob), suppliedShares);
  }

  function test_liquidationCall_approved_userNotApproved() public {
    _setAllPermissioned();
    _approve(bob);
    _assertBobLiquidatesAlice();
  }

  function test_liquidationCall_approved_userNoLongerApproved() public {
    _setAllPermissioned();
    _approve(alice);
    _approve(bob);
    _setApproved(alice, false);
    _assertBobLiquidatesAlice();
  }

  function test_updateUserRiskPremium_revertsWith_AccountNotApproved() public {
    _setPermissioned(ISpokeGate.Action.UpdateUserRiskPremium);

    vm.expectRevert(abi.encodeWithSelector(IPermissionGate.AccountNotApproved.selector, alice));
    vm.prank(alice);
    spoke1.updateUserRiskPremium(alice);
  }

  function test_updateUserRiskPremium_approved() public {
    _setPermissioned(ISpokeGate.Action.UpdateUserRiskPremium);
    _approve(alice);

    vm.expectEmit(address(spoke1));
    emit ISpoke.UpdateUserRiskPremium(alice, _getUserRiskPremium(spoke1, alice));
    vm.prank(alice);
    spoke1.updateUserRiskPremium(alice);
  }

  function test_updateUserRiskPremium_restrictedCaller_requiresBothApproved() public {
    _setPermissioned(ISpokeGate.Action.UpdateUserRiskPremium);
    _approve(alice);

    vm.expectRevert(
      abi.encodeWithSelector(IPermissionGate.AccountNotApproved.selector, SPOKE_ADMIN)
    );
    vm.prank(SPOKE_ADMIN);
    spoke1.updateUserRiskPremium(alice);

    _setApproved(alice, false);
    _approve(SPOKE_ADMIN);
    vm.expectRevert(abi.encodeWithSelector(IPermissionGate.AccountNotApproved.selector, alice));
    vm.prank(SPOKE_ADMIN);
    spoke1.updateUserRiskPremium(alice);

    _approve(alice);
    vm.expectEmit(address(spoke1));
    emit ISpoke.UpdateUserRiskPremium(alice, _getUserRiskPremium(spoke1, alice));
    vm.prank(SPOKE_ADMIN);
    spoke1.updateUserRiskPremium(alice);
  }

  function test_updateUserDynamicConfig_revertsWith_AccountNotApproved() public {
    _setPermissioned(ISpokeGate.Action.UpdateUserDynamicConfig);

    vm.expectRevert(abi.encodeWithSelector(IPermissionGate.AccountNotApproved.selector, alice));
    vm.prank(alice);
    spoke1.updateUserDynamicConfig(alice);
  }

  function test_updateUserDynamicConfig_approved() public {
    _setPermissioned(ISpokeGate.Action.UpdateUserDynamicConfig);
    _approve(alice);

    vm.expectEmit(address(spoke1));
    emit ISpoke.RefreshAllUserDynamicConfig(alice);
    vm.prank(alice);
    spoke1.updateUserDynamicConfig(alice);
  }

  function test_setUserPositionManager_revertsWith_AccountNotApproved() public {
    _setPermissioned(ISpokeGate.Action.SetUserPositionManager);
    // the position manager being approved does not matter
    _approve(POSITION_MANAGER);

    vm.expectRevert(abi.encodeWithSelector(IPermissionGate.AccountNotApproved.selector, alice));
    vm.prank(alice);
    spoke1.setUserPositionManager(POSITION_MANAGER, true);
  }

  function test_setUserPositionManager_approved_positionManagerNotApproved() public {
    _setPermissioned(ISpokeGate.Action.SetUserPositionManager);
    _approve(alice);

    vm.prank(alice);
    spoke1.setUserPositionManager(POSITION_MANAGER, true);

    assertTrue(spoke1.isPositionManager(alice, POSITION_MANAGER));
  }

  function test_setUserPositionManagersWithSig_requiresBothApproved() public {
    _setPermissioned(ISpokeGate.Action.SetUserPositionManagersWithSig);
    (
      ISpoke.SetUserPositionManagers memory params,
      bytes memory signature
    ) = _signedSetUserPositionManagers();

    _approve(alice);
    vm.expectRevert(abi.encodeWithSelector(IPermissionGate.AccountNotApproved.selector, bob));
    vm.prank(bob);
    spoke1.setUserPositionManagersWithSig(params, signature);

    _setApproved(alice, false);
    _approve(bob);
    vm.expectRevert(abi.encodeWithSelector(IPermissionGate.AccountNotApproved.selector, alice));
    vm.prank(bob);
    spoke1.setUserPositionManagersWithSig(params, signature);

    _approve(alice);
    vm.prank(bob);
    spoke1.setUserPositionManagersWithSig(params, signature);

    assertTrue(spoke1.isPositionManager(alice, POSITION_MANAGER));
  }

  function test_renouncePositionManagerRole_requiresBothApproved() public {
    vm.prank(alice);
    spoke1.setUserPositionManager(POSITION_MANAGER, true);
    _setPermissioned(ISpokeGate.Action.RenouncePositionManagerRole);

    _approve(alice);
    vm.expectRevert(
      abi.encodeWithSelector(IPermissionGate.AccountNotApproved.selector, POSITION_MANAGER)
    );
    vm.prank(POSITION_MANAGER);
    spoke1.renouncePositionManagerRole(alice);

    _setApproved(alice, false);
    _approve(POSITION_MANAGER);
    vm.expectRevert(abi.encodeWithSelector(IPermissionGate.AccountNotApproved.selector, alice));
    vm.prank(POSITION_MANAGER);
    spoke1.renouncePositionManagerRole(alice);

    _approve(alice);
    vm.prank(POSITION_MANAGER);
    spoke1.renouncePositionManagerRole(alice);

    assertFalse(spoke1.isPositionManager(alice, POSITION_MANAGER));
  }

  function test_permitReserve_requiresBothApproved() public {
    _setPermissioned(ISpokeGate.Action.PermitReserve);
    (address user, uint256 userPk) = makeAddrAndKey('user');
    EIP712Types.Permit memory params = EIP712Types.Permit({
      owner: user,
      spender: address(spoke1),
      value: 100e18,
      deadline: vm.getBlockTimestamp(),
      nonce: tokenList.dai.nonces(user)
    });
    (uint8 v, bytes32 r, bytes32 s) = vm.sign(userPk, _getTypedDataHash(tokenList.dai, params));

    _approve(user);
    vm.expectRevert(abi.encodeWithSelector(IPermissionGate.AccountNotApproved.selector, bob));
    vm.prank(bob);
    spoke1.permitReserve(daiReserveId, user, params.value, params.deadline, v, r, s);

    _setApproved(user, false);
    _approve(bob);
    vm.expectRevert(abi.encodeWithSelector(IPermissionGate.AccountNotApproved.selector, user));
    vm.prank(bob);
    spoke1.permitReserve(daiReserveId, user, params.value, params.deadline, v, r, s);

    _approve(user);
    vm.prank(bob);
    spoke1.permitReserve(daiReserveId, user, params.value, params.deadline, v, r, s);

    assertEq(tokenList.dai.allowance(user, address(spoke1)), params.value);
  }

  function test_borrow_userApprovedPositionManager_requiresBothApproved() public {
    vm.prank(alice);
    spoke1.setUserPositionManager(POSITION_MANAGER, true);

    _assertPositionManagerBorrowRequiresBothApproved(POSITION_MANAGER);
  }

  function test_borrow_authorizedPositionManager_userNotApproved() public {
    address positionManager = _setAuthorizedPositionManager();
    _setPermissioned(ISpokeGate.Action.Borrow);

    vm.expectRevert(
      abi.encodeWithSelector(IPermissionGate.AccountNotApproved.selector, positionManager)
    );
    vm.prank(positionManager);
    spoke1.borrow(daiReserveId, 1e18, alice);

    _approve(positionManager);
    uint256 totalDebt = spoke1.getUserTotalDebt(daiReserveId, alice);
    vm.prank(positionManager);
    spoke1.borrow(daiReserveId, 1e18, alice);

    assertApproxEqAbs(spoke1.getUserTotalDebt(daiReserveId, alice), totalDebt + 1e18, 1);
  }

  function test_withdraw_authorizedPositionManager_userNoLongerApproved() public {
    address positionManager = _setAuthorizedPositionManager();
    _setPermissioned(ISpokeGate.Action.Withdraw);
    _approve(positionManager);
    _approve(alice);
    _setApproved(alice, false);

    vm.expectRevert(abi.encodeWithSelector(IPermissionGate.AccountNotApproved.selector, alice));
    vm.prank(alice);
    spoke1.withdraw(usdxReserveId, 1e6, alice);

    uint256 suppliedAssets = spoke1.getUserSuppliedAssets(usdxReserveId, alice);
    uint256 balance = tokenList.usdx.balanceOf(positionManager);
    vm.prank(positionManager);
    spoke1.withdraw(usdxReserveId, 1e6, alice);

    assertEq(spoke1.getUserSuppliedAssets(usdxReserveId, alice), suppliedAssets - 1e6);
    assertEq(tokenList.usdx.balanceOf(positionManager), balance + 1e6);
  }

  function test_withdraw_authorizedPositionManager_otherSpoke_revertsWith_AccountNotApproved()
    public
  {
    address positionManager = _setAuthorizedPositionManager();
    _setPermissioned(ISpokeGate.Action.Withdraw);
    _approve(positionManager);
    vm.startPrank(SPOKE_ADMIN);
    spoke2.updatePositionManager(positionManager, true, true);
    spoke2.updateGate(address(gate));
    vm.stopPrank();

    vm.expectRevert(abi.encodeWithSelector(IPermissionGate.AccountNotApproved.selector, alice));
    vm.prank(positionManager);
    spoke2.withdraw(_usdxReserveId(spoke2), 1e6, alice);

    uint256 suppliedAssets = spoke1.getUserSuppliedAssets(usdxReserveId, alice);
    vm.prank(positionManager);
    spoke1.withdraw(usdxReserveId, 1e6, alice);

    assertEq(spoke1.getUserSuppliedAssets(usdxReserveId, alice), suppliedAssets - 1e6);
  }

  function test_withdraw_positionManagerDeactivated_revertsWith_Unauthorized() public {
    address positionManager = _setAuthorizedPositionManager();
    _setPermissioned(ISpokeGate.Action.Withdraw);
    _approve(positionManager);
    vm.prank(SPOKE_ADMIN);
    spoke1.updatePositionManager(positionManager, false, true);

    vm.expectRevert(ISpoke.Unauthorized.selector);
    vm.prank(positionManager);
    spoke1.withdraw(usdxReserveId, 1e6, alice);
  }

  function test_withdraw_mandatoryPositionManagerNotAuthorized_revertsWith_AccountNotApproved()
    public
  {
    address positionManager = makeAddr('mandatoryPositionManager');
    vm.prank(SPOKE_ADMIN);
    spoke1.updatePositionManager(positionManager, true, true);
    _setPermissioned(ISpokeGate.Action.Withdraw);
    _approve(positionManager);

    vm.expectRevert(abi.encodeWithSelector(IPermissionGate.AccountNotApproved.selector, alice));
    vm.prank(positionManager);
    spoke1.withdraw(usdxReserveId, 1e6, alice);
  }

  function test_setApprovedAccount_revoke_blocksNextAction() public {
    _setPermissioned(ISpokeGate.Action.Supply);
    _approve(alice);
    vm.prank(alice);
    spoke1.supply(usdxReserveId, 1e6, alice);

    _setApproved(alice, false);

    vm.expectRevert(abi.encodeWithSelector(IPermissionGate.AccountNotApproved.selector, alice));
    vm.prank(alice);
    spoke1.supply(usdxReserveId, 1e6, alice);
  }

  function test_updateGate_removeGate_reopensAllActions() public {
    _setAllPermissioned();
    vm.expectRevert(abi.encodeWithSelector(IPermissionGate.AccountNotApproved.selector, alice));
    vm.prank(alice);
    spoke1.supply(usdxReserveId, 1e6, alice);

    vm.prank(SPOKE_ADMIN);
    spoke1.updateGate(address(0));

    vm.expectCall(address(gate), abi.encodeWithSelector(IGate.gateCheck.selector), 0);
    vm.startPrank(alice);
    spoke1.supply(usdxReserveId, 1e6, alice);
    spoke1.withdraw(usdxReserveId, 1e6, alice);
    spoke1.borrow(daiReserveId, 1e18, alice);
    spoke1.repay(daiReserveId, 1e18, alice);
    spoke1.setUsingAsCollateral(daiReserveId, true, alice);
    spoke1.updateUserRiskPremium(alice);
    spoke1.updateUserDynamicConfig(alice);
    spoke1.setUserPositionManager(POSITION_MANAGER, true);
    vm.stopPrank();
    vm.prank(POSITION_MANAGER);
    spoke1.renouncePositionManagerRole(alice);
    _makeAliceLiquidatable();
    vm.prank(bob);
    spoke1.liquidationCall(usdxReserveId, daiReserveId, alice, 1_000e18, false);
  }

  function test_multicall_approvedUser() public {
    _setAllPermissioned();
    _approve(alice);
    bytes[] memory calls = _userCalls();
    uint256 suppliedAssets = spoke1.getUserSuppliedAssets(usdxReserveId, alice);
    uint256 totalDebt = spoke1.getUserTotalDebt(daiReserveId, alice);

    vm.prank(alice);
    spoke1.multicall(calls);

    assertEq(spoke1.getUserSuppliedAssets(usdxReserveId, alice), suppliedAssets + 1e6);
    assertTrue(_isUsingAsCollateral(spoke1, daiReserveId, alice));
    assertApproxEqAbs(spoke1.getUserTotalDebt(daiReserveId, alice), totalDebt + 1e18, 1);
  }

  function test_multicall_revertsWith_AccountNotApproved() public {
    _setAllPermissioned();

    _assertMulticallRevertsWithoutStateChange(alice, _userCalls(), alice);
  }

  function test_multicall_mixed_revertsWith_AccountNotApproved_fuzz(
    uint256 permissionedIndex
  ) public {
    bytes[] memory calls = _userCalls();
    ISpokeGate.Action[3] memory actions = [
      ISpokeGate.Action.Supply,
      ISpokeGate.Action.SetUsingAsCollateral,
      ISpokeGate.Action.Borrow
    ];
    _setPermissioned(actions[bound(permissionedIndex, 0, actions.length - 1)]);

    _assertMulticallRevertsWithoutStateChange(alice, calls, alice);
  }

  function test_multicall_onlyNotPermissionedActions() public {
    _setPermissioned(ISpokeGate.Action.Borrow);
    bytes[] memory calls = new bytes[](2);
    calls[0] = abi.encodeCall(ISpoke.supply, (usdxReserveId, 1e6, alice));
    calls[1] = abi.encodeCall(ISpoke.setUsingAsCollateral, (daiReserveId, true, alice));
    uint256 suppliedAssets = spoke1.getUserSuppliedAssets(usdxReserveId, alice);

    vm.prank(alice);
    spoke1.multicall(calls);

    assertEq(spoke1.getUserSuppliedAssets(usdxReserveId, alice), suppliedAssets + 1e6);
    assertTrue(_isUsingAsCollateral(spoke1, daiReserveId, alice));
  }

  function test_multicall_positionManager_revertsWith_AccountNotApproved_positionManager() public {
    vm.prank(alice);
    spoke1.setUserPositionManager(POSITION_MANAGER, true);
    _setAllPermissioned();
    _approve(alice);

    _assertMulticallRevertsWithoutStateChange(
      POSITION_MANAGER,
      _positionManagerCalls(),
      POSITION_MANAGER
    );
  }

  function test_multicall_positionManager_revertsWith_AccountNotApproved_user() public {
    vm.prank(alice);
    spoke1.setUserPositionManager(POSITION_MANAGER, true);
    _setAllPermissioned();
    _approve(POSITION_MANAGER);

    _assertMulticallRevertsWithoutStateChange(POSITION_MANAGER, _positionManagerCalls(), alice);
  }

  function test_multicall_positionManager_bothApproved() public {
    vm.prank(alice);
    spoke1.setUserPositionManager(POSITION_MANAGER, true);
    _setAllPermissioned();
    _approve(alice);
    _approve(POSITION_MANAGER);
    bytes[] memory calls = _positionManagerCalls();
    uint256 totalDebt = spoke1.getUserTotalDebt(daiReserveId, alice);

    vm.expectCall(
      address(gate),
      abi.encodeWithSelector(IGate.gateCheck.selector),
      uint64(calls.length)
    );
    vm.expectCall(
      address(gate),
      abi.encodeWithSelector(IGate.gateCheck.selector, address(spoke1), alice),
      0
    );
    for (uint256 i; i < calls.length; ++i) {
      vm.expectCall(
        address(gate),
        abi.encodeCall(IGate.gateCheck, (address(spoke1), POSITION_MANAGER, calls[i])),
        1
      );
    }
    vm.prank(POSITION_MANAGER);
    spoke1.multicall(calls);

    assertTrue(_isUsingAsCollateral(spoke1, daiReserveId, alice));
    assertApproxEqAbs(spoke1.getUserTotalDebt(daiReserveId, alice), totalDebt + 1e18, 1);
  }

  function test_multicall_nested_revertsWith_AccountNotApproved() public {
    _setPermissioned(ISpokeGate.Action.Borrow);

    _assertMulticallRevertsWithoutStateChange(alice, _nestedCalls(), alice);
  }

  function test_multicall_nested_approvedUser() public {
    _setPermissioned(ISpokeGate.Action.Borrow);
    _approve(alice);
    bytes[] memory calls = _nestedCalls();
    bytes[] memory innerCalls = _userCalls();
    uint256 totalDebt = spoke1.getUserTotalDebt(daiReserveId, alice);

    vm.expectCall(address(gate), abi.encodeWithSelector(IGate.gateCheck.selector), 4);
    vm.expectCall(
      address(gate),
      abi.encodeCall(IGate.gateCheck, (address(spoke1), alice, calls[0])),
      0
    );
    vm.expectCall(
      address(gate),
      abi.encodeCall(IGate.gateCheck, (address(spoke1), alice, calls[1])),
      1
    );
    for (uint256 i; i < innerCalls.length; ++i) {
      vm.expectCall(
        address(gate),
        abi.encodeCall(IGate.gateCheck, (address(spoke1), alice, innerCalls[i])),
        1
      );
    }
    vm.prank(alice);
    spoke1.multicall(calls);

    assertApproxEqAbs(spoke1.getUserTotalDebt(daiReserveId, alice), totalDebt + 1e18, 1);
  }

  function test_multicall_selectorNotChecked() public {
    bytes[] memory calls = _userCalls();
    bytes[] memory nestedCalls = _nestedCalls();

    vm.expectCall(
      address(gate),
      abi.encodeCall(
        IGate.gateCheck,
        (address(spoke1), alice, abi.encodeCall(IMulticall.multicall, (calls)))
      ),
      0
    );
    vm.expectCall(
      address(gate),
      abi.encodeCall(
        IGate.gateCheck,
        (address(spoke1), alice, abi.encodeCall(IMulticall.multicall, (nestedCalls)))
      ),
      0
    );
    vm.startPrank(alice);
    spoke1.multicall(new bytes[](0));
    spoke1.multicall(calls);
    spoke1.multicall(nestedCalls);
    vm.stopPrank();
  }

  function _assertBobLiquidatesAlice() internal {
    _makeAliceLiquidatable();
    uint256 totalDebt = spoke1.getUserTotalDebt(daiReserveId, alice);

    vm.prank(bob);
    spoke1.liquidationCall(usdxReserveId, daiReserveId, alice, 1_000e18, false);

    assertLt(spoke1.getUserTotalDebt(daiReserveId, alice), totalDebt);
  }

  /// @dev Sets a position manager mandatory on the Spoke and authorized in the gate.
  function _setAuthorizedPositionManager() internal returns (address positionManager) {
    positionManager = makeAddr('authorizedPositionManager');
    vm.prank(SPOKE_ADMIN);
    spoke1.updatePositionManager(positionManager, true, true);
    assertTrue(spoke1.isPositionManager(alice, positionManager));
    _authorize(positionManager);
  }

  /// @dev Asserts that `positionManager` can borrow on behalf of alice only if both are approved.
  function _assertPositionManagerBorrowRequiresBothApproved(address positionManager) internal {
    _setPermissioned(ISpokeGate.Action.Borrow);

    _approve(alice);
    vm.expectRevert(
      abi.encodeWithSelector(IPermissionGate.AccountNotApproved.selector, positionManager)
    );
    vm.prank(positionManager);
    spoke1.borrow(daiReserveId, 1e18, alice);

    _setApproved(alice, false);
    _approve(positionManager);
    vm.expectRevert(abi.encodeWithSelector(IPermissionGate.AccountNotApproved.selector, alice));
    vm.prank(positionManager);
    spoke1.borrow(daiReserveId, 1e18, alice);

    _approve(alice);
    uint256 totalDebt = spoke1.getUserTotalDebt(daiReserveId, alice);
    uint256 balance = tokenList.dai.balanceOf(positionManager);
    vm.prank(positionManager);
    spoke1.borrow(daiReserveId, 1e18, alice);

    assertApproxEqAbs(spoke1.getUserTotalDebt(daiReserveId, alice), totalDebt + 1e18, 1);
    assertEq(tokenList.dai.balanceOf(positionManager), balance + 1e18);
  }

  /// @dev Asserts that the multicall of `caller` reverts for `account` and leaves alice's position unchanged.
  function _assertMulticallRevertsWithoutStateChange(
    address caller,
    bytes[] memory calls,
    address account
  ) internal {
    uint256 suppliedShares = spoke1.getUserSuppliedShares(usdxReserveId, alice);
    uint256 totalDebt = spoke1.getUserTotalDebt(daiReserveId, alice);
    uint256 usdxBalance = tokenList.usdx.balanceOf(alice);
    uint256 daiBalance = tokenList.dai.balanceOf(caller);

    vm.expectRevert(abi.encodeWithSelector(IPermissionGate.AccountNotApproved.selector, account));
    vm.prank(caller);
    spoke1.multicall(calls);

    assertEq(spoke1.getUserSuppliedShares(usdxReserveId, alice), suppliedShares);
    assertEq(spoke1.getUserTotalDebt(daiReserveId, alice), totalDebt);
    assertEq(tokenList.usdx.balanceOf(alice), usdxBalance);
    assertEq(tokenList.dai.balanceOf(caller), daiBalance);
    assertFalse(_isUsingAsCollateral(spoke1, daiReserveId, alice));
  }

  /// @dev Returns calls by alice supplying, enabling collateral and borrowing.
  function _userCalls() internal view returns (bytes[] memory calls) {
    calls = new bytes[](3);
    calls[0] = abi.encodeCall(ISpoke.supply, (usdxReserveId, 1e6, alice));
    calls[1] = abi.encodeCall(ISpoke.setUsingAsCollateral, (daiReserveId, true, alice));
    calls[2] = abi.encodeCall(ISpoke.borrow, (daiReserveId, 1e18, alice));
  }

  /// @dev Returns calls by a position manager acting on behalf of alice.
  function _positionManagerCalls() internal view returns (bytes[] memory calls) {
    calls = new bytes[](3);
    calls[0] = abi.encodeCall(ISpoke.setUsingAsCollateral, (daiReserveId, true, alice));
    calls[1] = abi.encodeCall(ISpoke.borrow, (daiReserveId, 1e18, alice));
    calls[2] = abi.encodeCall(ISpoke.updateUserRiskPremium, (alice));
  }

  /// @dev Returns a multicall nesting `_userCalls` followed by a risk premium update.
  function _nestedCalls() internal view returns (bytes[] memory calls) {
    calls = new bytes[](2);
    calls[0] = abi.encodeCall(IMulticall.multicall, (_userCalls()));
    calls[1] = abi.encodeCall(ISpoke.updateUserRiskPremium, (alice));
  }
}
