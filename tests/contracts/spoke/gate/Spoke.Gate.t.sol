// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import 'tests/setup/Base.t.sol';
import {IGate} from 'src/gate/interfaces/IGate.sol';
import {IMulticall} from 'src/interfaces/IMulticall.sol';
import {MockGate} from 'tests/helpers/mocks/MockGate.sol';

contract SpokeGateTest is Base {
  MockGate internal gate;
  uint256 internal daiReserveId;
  uint256 internal usdxReserveId;

  function setUp() public override {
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

    gate = new MockGate();
    vm.prank(SPOKE_ADMIN);
    spoke1.updateGate(address(gate));
  }

  function test_updateGate() public {
    assertEq(spoke1.getGate(), address(gate));

    address newGate = makeAddr('newGate');
    vm.expectEmit(address(spoke1));
    emit ISpoke.UpdateGate(newGate);
    vm.prank(SPOKE_ADMIN);
    spoke1.updateGate(newGate);
    assertEq(spoke1.getGate(), newGate);

    vm.expectEmit(address(spoke1));
    emit ISpoke.UpdateGate(address(0));
    vm.prank(SPOKE_ADMIN);
    spoke1.updateGate(address(0));
    assertEq(spoke1.getGate(), address(0));
  }

  function test_updateGate_fuzz(address newGate) public {
    vm.expectEmit(address(spoke1));
    emit ISpoke.UpdateGate(newGate);
    vm.prank(SPOKE_ADMIN);
    spoke1.updateGate(newGate);
    assertEq(spoke1.getGate(), newGate);
  }

  function test_updateGate_revertsWith_AccessManagedUnauthorized() public {
    vm.expectRevert(
      abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, alice)
    );
    vm.prank(alice);
    spoke1.updateGate(makeAddr('newGate'));
  }

  function test_gateCheck_noGate() public {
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
  }

  function test_supply_gateCheck() public {
    _expectGateCheck(alice, abi.encodeCall(ISpoke.supply, (usdxReserveId, 1e6, alice)));
    vm.prank(alice);
    spoke1.supply(usdxReserveId, 1e6, alice);
  }

  function test_supply_revertsWith_GateRejected() public {
    gate.setRejectAll(true);
    vm.expectRevert(MockGate.GateRejected.selector);
    vm.prank(alice);
    spoke1.supply(usdxReserveId, 1e6, alice);
  }

  function test_withdraw_gateCheck() public {
    _expectGateCheck(alice, abi.encodeCall(ISpoke.withdraw, (usdxReserveId, 1e6, alice)));
    vm.prank(alice);
    spoke1.withdraw(usdxReserveId, 1e6, alice);
  }

  function test_withdraw_revertsWith_GateRejected() public {
    gate.setRejectAll(true);
    vm.expectRevert(MockGate.GateRejected.selector);
    vm.prank(alice);
    spoke1.withdraw(usdxReserveId, 1e6, alice);
  }

  function test_borrow_gateCheck() public {
    _expectGateCheck(alice, abi.encodeCall(ISpoke.borrow, (daiReserveId, 1e18, alice)));
    vm.prank(alice);
    spoke1.borrow(daiReserveId, 1e18, alice);
  }

  function test_borrow_revertsWith_GateRejected() public {
    gate.setRejectAll(true);
    vm.expectRevert(MockGate.GateRejected.selector);
    vm.prank(alice);
    spoke1.borrow(daiReserveId, 1e18, alice);
  }

  function test_repay_gateCheck() public {
    _expectGateCheck(alice, abi.encodeCall(ISpoke.repay, (daiReserveId, 1e18, alice)));
    vm.prank(alice);
    spoke1.repay(daiReserveId, 1e18, alice);
  }

  function test_repay_revertsWith_GateRejected() public {
    gate.setRejectAll(true);
    vm.expectRevert(MockGate.GateRejected.selector);
    vm.prank(alice);
    spoke1.repay(daiReserveId, 1e18, alice);
  }

  function test_liquidationCall_gateCheck() public {
    _mockReservePrice({spoke: spoke1, reserveId: usdxReserveId, price: 0.1e8});
    assertLt(_getUserHealthFactor(spoke1, alice), HEALTH_FACTOR_LIQUIDATION_THRESHOLD);

    _expectGateCheck(
      bob,
      abi.encodeCall(ISpoke.liquidationCall, (usdxReserveId, daiReserveId, alice, 1_000e18, false))
    );
    vm.prank(bob);
    spoke1.liquidationCall(usdxReserveId, daiReserveId, alice, 1_000e18, false);
  }

  function test_liquidationCall_revertsWith_GateRejected() public {
    _mockReservePrice({spoke: spoke1, reserveId: usdxReserveId, price: 0.1e8});
    gate.setRejectAll(true);
    vm.expectRevert(MockGate.GateRejected.selector);
    vm.prank(bob);
    spoke1.liquidationCall(usdxReserveId, daiReserveId, alice, 1_000e18, false);
  }

  function test_setUsingAsCollateral_gateCheck() public {
    _expectGateCheck(
      alice,
      abi.encodeCall(ISpoke.setUsingAsCollateral, (daiReserveId, true, alice))
    );
    vm.prank(alice);
    spoke1.setUsingAsCollateral(daiReserveId, true, alice);
  }

  function test_setUsingAsCollateral_revertsWith_GateRejected() public {
    gate.setRejectAll(true);
    vm.expectRevert(MockGate.GateRejected.selector);
    vm.prank(alice);
    spoke1.setUsingAsCollateral(daiReserveId, true, alice);
  }

  function test_updateUserRiskPremium_gateCheck() public {
    _expectGateCheck(alice, abi.encodeCall(ISpoke.updateUserRiskPremium, (alice)));
    vm.prank(alice);
    spoke1.updateUserRiskPremium(alice);
  }

  function test_updateUserRiskPremium_revertsWith_GateRejected() public {
    gate.setRejectAll(true);
    vm.expectRevert(MockGate.GateRejected.selector);
    vm.prank(alice);
    spoke1.updateUserRiskPremium(alice);
  }

  function test_updateUserRiskPremium_restrictedCaller_gateCheck() public {
    assertFalse(spoke1.isPositionManager(alice, SPOKE_ADMIN));
    _expectGateCheck(SPOKE_ADMIN, abi.encodeCall(ISpoke.updateUserRiskPremium, (alice)));
    vm.prank(SPOKE_ADMIN);
    spoke1.updateUserRiskPremium(alice);
  }

  function test_updateUserRiskPremium_restrictedCaller_revertsWith_GateRejected() public {
    gate.setRejectAll(true);
    vm.expectRevert(MockGate.GateRejected.selector);
    vm.prank(SPOKE_ADMIN);
    spoke1.updateUserRiskPremium(alice);
  }

  function test_updateUserDynamicConfig_gateCheck() public {
    _expectGateCheck(alice, abi.encodeCall(ISpoke.updateUserDynamicConfig, (alice)));
    vm.prank(alice);
    spoke1.updateUserDynamicConfig(alice);
  }

  function test_updateUserDynamicConfig_revertsWith_GateRejected() public {
    gate.setRejectAll(true);
    vm.expectRevert(MockGate.GateRejected.selector);
    vm.prank(alice);
    spoke1.updateUserDynamicConfig(alice);
  }

  function test_updateUserDynamicConfig_restrictedCaller_gateCheck() public {
    assertFalse(spoke1.isPositionManager(alice, SPOKE_ADMIN));
    _expectGateCheck(SPOKE_ADMIN, abi.encodeCall(ISpoke.updateUserDynamicConfig, (alice)));
    vm.prank(SPOKE_ADMIN);
    spoke1.updateUserDynamicConfig(alice);
  }

  function test_updateUserDynamicConfig_restrictedCaller_revertsWith_GateRejected() public {
    gate.setRejectAll(true);
    vm.expectRevert(MockGate.GateRejected.selector);
    vm.prank(SPOKE_ADMIN);
    spoke1.updateUserDynamicConfig(alice);
  }

  function test_setUserPositionManager_gateCheck() public {
    _expectGateCheck(
      alice,
      abi.encodeCall(ISpoke.setUserPositionManager, (POSITION_MANAGER, true))
    );
    vm.prank(alice);
    spoke1.setUserPositionManager(POSITION_MANAGER, true);
  }

  function test_setUserPositionManager_revertsWith_GateRejected() public {
    gate.setRejectAll(true);
    vm.expectRevert(MockGate.GateRejected.selector);
    vm.prank(alice);
    spoke1.setUserPositionManager(POSITION_MANAGER, true);
  }

  function test_setUserPositionManagersWithSig_gateCheck() public {
    (
      ISpoke.SetUserPositionManagers memory params,
      bytes memory signature
    ) = _signedSetUserPositionManagers();

    _expectGateCheck(
      bob,
      abi.encodeCall(ISpoke.setUserPositionManagersWithSig, (params, signature))
    );
    vm.prank(bob);
    spoke1.setUserPositionManagersWithSig(params, signature);

    assertTrue(spoke1.isPositionManager(alice, POSITION_MANAGER));
  }

  function test_setUserPositionManagersWithSig_revertsWith_GateRejected() public {
    (
      ISpoke.SetUserPositionManagers memory params,
      bytes memory signature
    ) = _signedSetUserPositionManagers();

    gate.setRejectAll(true);
    vm.expectRevert(MockGate.GateRejected.selector);
    vm.prank(bob);
    spoke1.setUserPositionManagersWithSig(params, signature);
  }

  function test_renouncePositionManagerRole_gateCheck() public {
    vm.prank(alice);
    spoke1.setUserPositionManager(POSITION_MANAGER, true);

    _expectGateCheck(POSITION_MANAGER, abi.encodeCall(ISpoke.renouncePositionManagerRole, (alice)));
    vm.prank(POSITION_MANAGER);
    spoke1.renouncePositionManagerRole(alice);

    assertFalse(spoke1.isPositionManager(alice, POSITION_MANAGER));
  }

  function test_renouncePositionManagerRole_revertsWith_GateRejected() public {
    gate.setRejectAll(true);
    vm.expectRevert(MockGate.GateRejected.selector);
    vm.prank(POSITION_MANAGER);
    spoke1.renouncePositionManagerRole(alice);
  }

  function test_permitReserve_gateCheck() public {
    uint256 deadline = vm.getBlockTimestamp();
    _expectGateCheck(
      alice,
      abi.encodeCall(
        ISpoke.permitReserve,
        (usdxReserveId, alice, 1e6, deadline, 0, bytes32(0), bytes32(0))
      )
    );
    vm.prank(alice);
    spoke1.permitReserve(usdxReserveId, alice, 1e6, deadline, 0, bytes32(0), bytes32(0));
  }

  function test_permitReserve_revertsWith_GateRejected() public {
    uint256 deadline = vm.getBlockTimestamp();
    gate.setRejectAll(true);
    vm.expectRevert(MockGate.GateRejected.selector);
    vm.prank(alice);
    spoke1.permitReserve(usdxReserveId, alice, 1e6, deadline, 0, bytes32(0), bytes32(0));
  }

  function test_gateCheck_positionManagerIsCaller() public {
    vm.prank(alice);
    spoke1.setUserPositionManager(POSITION_MANAGER, true);

    bytes memory data = abi.encodeCall(ISpoke.borrow, (daiReserveId, 1e18, alice));
    _expectGateCheck(POSITION_MANAGER, data);
    vm.expectCall(
      address(gate),
      abi.encodeCall(IGate.gateCheck, (address(spoke1), alice, data)),
      0
    );
    vm.prank(POSITION_MANAGER);
    spoke1.borrow(daiReserveId, 1e18, alice);
  }

  function test_gateCheck_gateWithoutCode_reverts() public {
    vm.prank(SPOKE_ADMIN);
    spoke1.updateGate(makeAddr('gateWithoutCode'));

    vm.expectRevert(bytes(''));
    vm.prank(alice);
    spoke1.supply(usdxReserveId, 1e6, alice);

    vm.expectRevert(bytes(''));
    vm.prank(alice);
    spoke1.setUserPositionManager(POSITION_MANAGER, true);

    vm.expectRevert(bytes(''));
    vm.prank(POSITION_MANAGER);
    spoke1.renouncePositionManagerRole(alice);
  }

  function test_gateCheck_nonGatedFunctions() public {
    vm.expectCall(address(gate), abi.encodeWithSelector(IGate.gateCheck.selector), 0);

    vm.startPrank(SPOKE_ADMIN);
    spoke1.updatePositionManager(POSITION_MANAGER, true, true);
    spoke1.updateLiquidationConfig(spoke1.getLiquidationConfig());
    spoke1.updateReserveConfig(usdxReserveId, spoke1.getReserveConfig(usdxReserveId));
    vm.stopPrank();

    vm.prank(SPOKE_ADMIN);
    spoke1.updateGate(address(gate));

    vm.startPrank(alice);
    spoke1.useNonce(0);
    spoke1.multicall(new bytes[](0));
    vm.stopPrank();

    spoke1.getGate();
    spoke1.getReserve(usdxReserveId);
    spoke1.getUserAccountData(alice);
    spoke1.isPositionManager(alice, POSITION_MANAGER);
  }

  function test_multicall_gateCheck_originalCallerAndInnerCalldata() public {
    bytes[] memory calls = new bytes[](3);
    calls[0] = abi.encodeCall(ISpoke.supply, (usdxReserveId, 1e6, alice));
    calls[1] = abi.encodeCall(ISpoke.setUsingAsCollateral, (daiReserveId, true, alice));
    calls[2] = abi.encodeCall(ISpoke.borrow, (daiReserveId, 1e18, alice));

    vm.expectCall(
      address(gate),
      abi.encodeWithSelector(IGate.gateCheck.selector),
      uint64(calls.length)
    );
    vm.expectCall(
      address(gate),
      abi.encodeWithSelector(IGate.gateCheck.selector, address(spoke1), address(spoke1)),
      0
    );
    for (uint256 i; i < calls.length; ++i) {
      vm.expectCall(
        address(gate),
        abi.encodeCall(IGate.gateCheck, (address(spoke1), alice, calls[i])),
        1
      );
    }

    vm.prank(alice);
    spoke1.multicall(calls);
  }

  function test_multicall_gateCheck_notCalledWithMulticallCalldata() public {
    bytes[] memory calls = new bytes[](2);
    calls[0] = abi.encodeCall(ISpoke.supply, (usdxReserveId, 1e6, alice));
    calls[1] = abi.encodeCall(ISpoke.updateUserRiskPremium, (alice));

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
      abi.encodeWithSelector(IGate.gateCheck.selector),
      uint64(calls.length)
    );

    vm.prank(alice);
    spoke1.multicall(calls);
  }

  function test_multicall_revertsWith_GateRejected_fuzz(uint256 rejectedIndex) public {
    bytes[] memory calls = new bytes[](3);
    calls[0] = abi.encodeCall(ISpoke.supply, (usdxReserveId, 1e6, alice));
    calls[1] = abi.encodeCall(ISpoke.setUsingAsCollateral, (daiReserveId, true, alice));
    calls[2] = abi.encodeCall(ISpoke.borrow, (daiReserveId, 1e18, alice));
    bytes4[3] memory selectors = [
      ISpoke.supply.selector,
      ISpoke.setUsingAsCollateral.selector,
      ISpoke.borrow.selector
    ];
    gate.setRejectedSelector(selectors[bound(rejectedIndex, 0, calls.length - 1)]);

    uint256 suppliedShares = spoke1.getUserSuppliedShares(usdxReserveId, alice);
    uint256 totalDebt = spoke1.getUserTotalDebt(daiReserveId, alice);
    uint256 usdxBalance = tokenList.usdx.balanceOf(alice);
    uint256 daiBalance = tokenList.dai.balanceOf(alice);

    vm.expectRevert(MockGate.GateRejected.selector);
    vm.prank(alice);
    spoke1.multicall(calls);

    assertEq(spoke1.getUserSuppliedShares(usdxReserveId, alice), suppliedShares);
    assertEq(spoke1.getUserTotalDebt(daiReserveId, alice), totalDebt);
    assertEq(tokenList.usdx.balanceOf(alice), usdxBalance);
    assertEq(tokenList.dai.balanceOf(alice), daiBalance);
    assertFalse(_isUsingAsCollateral(spoke1, daiReserveId, alice));
  }

  function test_multicall_gateCheck_mixedGatedAndNonGated() public {
    address newPositionManager = makeAddr('newPositionManager');
    bytes[] memory calls = new bytes[](4);
    calls[0] = abi.encodeCall(ISpoke.updatePositionManager, (newPositionManager, true, true));
    calls[1] = abi.encodeCall(ISpoke.setUserPositionManager, (POSITION_MANAGER, true));
    calls[2] = abi.encodeCall(ISpoke.updateLiquidationConfig, (spoke1.getLiquidationConfig()));
    calls[3] = abi.encodeCall(ISpoke.updateUserRiskPremium, (alice));

    vm.expectCall(address(gate), abi.encodeWithSelector(IGate.gateCheck.selector), 2);
    vm.expectCall(
      address(gate),
      abi.encodeCall(IGate.gateCheck, (address(spoke1), SPOKE_ADMIN, calls[0])),
      0
    );
    vm.expectCall(
      address(gate),
      abi.encodeCall(IGate.gateCheck, (address(spoke1), SPOKE_ADMIN, calls[1])),
      1
    );
    vm.expectCall(
      address(gate),
      abi.encodeCall(IGate.gateCheck, (address(spoke1), SPOKE_ADMIN, calls[2])),
      0
    );
    vm.expectCall(
      address(gate),
      abi.encodeCall(IGate.gateCheck, (address(spoke1), SPOKE_ADMIN, calls[3])),
      1
    );

    vm.prank(SPOKE_ADMIN);
    spoke1.multicall(calls);

    assertTrue(spoke1.isPositionManagerMandatory(newPositionManager));
    assertTrue(spoke1.isPositionManager(SPOKE_ADMIN, POSITION_MANAGER));
  }

  function test_multicall_gateCheck_nestedMulticall() public {
    bytes[] memory innerCalls = new bytes[](2);
    innerCalls[0] = abi.encodeCall(ISpoke.supply, (usdxReserveId, 1e6, alice));
    innerCalls[1] = abi.encodeCall(ISpoke.setUsingAsCollateral, (daiReserveId, true, alice));
    bytes[] memory calls = new bytes[](2);
    calls[0] = abi.encodeCall(IMulticall.multicall, (innerCalls));
    calls[1] = abi.encodeCall(ISpoke.updateUserRiskPremium, (alice));

    vm.expectCall(address(gate), abi.encodeWithSelector(IGate.gateCheck.selector), 3);
    vm.expectCall(
      address(gate),
      abi.encodeCall(IGate.gateCheck, (address(spoke1), alice, innerCalls[0])),
      1
    );
    vm.expectCall(
      address(gate),
      abi.encodeCall(IGate.gateCheck, (address(spoke1), alice, innerCalls[1])),
      1
    );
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

    vm.prank(alice);
    spoke1.multicall(calls);
  }

  function test_multicall_gateCheck_positionManagerIsCaller() public {
    vm.prank(alice);
    spoke1.setUserPositionManager(POSITION_MANAGER, true);

    bytes[] memory calls = new bytes[](3);
    calls[0] = abi.encodeCall(ISpoke.setUsingAsCollateral, (daiReserveId, true, alice));
    calls[1] = abi.encodeCall(ISpoke.borrow, (daiReserveId, 1e18, alice));
    calls[2] = abi.encodeCall(ISpoke.updateUserRiskPremium, (alice));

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
  }

  /// @dev Expects exactly one gate check, made with `caller` and `data`.
  function _expectGateCheck(address caller, bytes memory data) internal {
    vm.expectCall(address(gate), abi.encodeWithSelector(IGate.gateCheck.selector), 1);
    vm.expectCall(
      address(gate),
      abi.encodeCall(IGate.gateCheck, (address(spoke1), caller, data)),
      1
    );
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
}
