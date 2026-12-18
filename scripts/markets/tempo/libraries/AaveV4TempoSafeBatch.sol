// SPDX-License-Identifier: LicenseRef-BUSL
pragma solidity ^0.8.0;

import {Vm} from 'forge-std/Vm.sol';
import {AaveV4TempoConfigInputs} from 'scripts/markets/tempo/libraries/AaveV4TempoConfigInputs.sol';
import {Ownable2Step} from 'src/dependencies/openzeppelin/Ownable2Step.sol';

/// @dev The part of the Aave V3 `PoolAddressesProvider` the Tempo market touches.
interface IPoolAddressesProvider {
  function setACLManager(address newAclManager) external;

  function getACLManager() external view returns (address);
}

/// @dev The part of the Aave V3 `ACLManager` the Tempo market touches.
interface IACLManager {
  function addRiskAdmin(address admin) external;

  function grantRole(bytes32 role, address account) external;

  function hasRole(bytes32 role, address account) external view returns (bool);

  function isRiskAdmin(address admin) external view returns (bool);

  function DEFAULT_ADMIN_ROLE() external view returns (bytes32);
}

/// @title AaveV4TempoSafeBatch Library
/// @author Aave Labs
/// @notice Builds the Security Council's first transaction on Tempo, in the Safe Transaction Builder format.
///         scripts/markets/tempo/docs/safe-1-setup.json is its output.
library AaveV4TempoSafeBatch {
  Vm internal constant vm = Vm(address(uint160(uint256(keccak256('hevm cheat code')))));

  /// @dev 2026-12-17, the day the spec was confirmed. Fixed so that the file is reproducible.
  uint256 internal constant CREATED_AT = 1_797_465_600_000;

  struct Call {
    address to;
    bytes data;
  }

  /// @dev The ACL grants are the calls the Security Council made on Arc: `addRiskAdmin` for itself, `grantRole`
  ///      for its executor.
  function round1Calls(
    AaveV4TempoConfigInputs.Market memory m
  ) internal pure returns (Call[] memory calls) {
    calls = new Call[](8);
    calls[0] = Call({
      to: m.poolAddressesProvider,
      data: abi.encodeCall(IPoolAddressesProvider.setACLManager, (m.aclManager))
    });
    calls[1] = Call({
      to: m.aclManager,
      data: abi.encodeCall(IACLManager.addRiskAdmin, (m.securityCouncil))
    });
    calls[2] = Call({
      to: m.aclManager,
      data: abi.encodeCall(IACLManager.grantRole, (bytes32(0), m.securityCouncilExecutor))
    });
    bytes memory acceptOwnership = abi.encodeCall(Ownable2Step.acceptOwnership, ());
    calls[3] = Call({to: m.core.run1.treasurySpoke, data: acceptOwnership});
    calls[4] = Call({to: m.core.run1.signatureGateway, data: acceptOwnership});
    calls[5] = Call({to: m.core.run1.giverPositionManager, data: acceptOwnership});
    calls[6] = Call({to: m.core.run1.takerPositionManager, data: acceptOwnership});
    calls[7] = Call({to: m.core.run1.configPositionManager, data: acceptOwnership});
  }

  function round1Json(
    AaveV4TempoConfigInputs.Market memory m
  ) internal view returns (string memory json) {
    Call[] memory calls = round1Calls(m);
    json = string.concat(
      '{\n  "version": "1.0",\n  "chainId": "',
      vm.toString(block.chainid),
      '",\n  "createdAt": ',
      vm.toString(CREATED_AT),
      ',\n  "meta": {\n    "name": "Tempo: Aave V4 setup",\n',
      '    "description": "setACLManager on the PoolAddressesProvider, ACL RISK_ADMIN to the Security Council, ACL DEFAULT_ADMIN to its executor, and acceptOwnership() on the TreasurySpoke, the SignatureGateway and the three position managers. The market stays halted.",\n',
      '    "txBuilderVersion": "1.18.0",\n    "createdFromSafeAddress": "',
      vm.toString(m.securityCouncil),
      '",\n    "createdFromOwnerAddress": "",\n    "checksum": ""\n  },\n  "transactions": [\n'
    );
    for (uint256 i; i < calls.length; ++i) {
      json = string.concat(
        json,
        '    {\n      "to": "',
        vm.toString(calls[i].to),
        '",\n      "value": "0",\n      "data": "',
        vm.toString(calls[i].data),
        '",\n      "contractMethod": null,\n      "contractInputsValues": null\n    }',
        i + 1 == calls.length ? '\n' : ',\n'
      );
    }
    json = string.concat(json, '  ]\n}\n');
  }
}
