// SPDX-License-Identifier: LicenseRef-BUSL
pragma solidity ^0.8.0;

/// @title AaveV4TempoLiquidationLogic Library
/// @author Aave Labs
/// @notice Checks that the LiquidationLogic library the Spoke is linked against is the one already on Tempo.
library AaveV4TempoLiquidationLogic {
  error LiquidationLogicNotDeployed(address liquidationLogic);
  error LiquidationLogicCodeMismatch(address liquidationLogic, bytes32 codeHash, bytes32 expected);
  error SpokeNotLinked(address liquidationLogic);

  bytes1 internal constant PUSH20 = 0x73;

  function requireDeployed(address liquidationLogic, bytes32 expectedCodeHash) internal view {
    bytes memory code = liquidationLogic.code;
    require(code.length > 0, LiquidationLogicNotDeployed(liquidationLogic));
    bytes32 codeHash = maskedCodeHash(code);
    require(
      codeHash == expectedCodeHash,
      LiquidationLogicCodeMismatch(liquidationLogic, codeHash, expectedCodeHash)
    );
  }

  /// @dev A deployed library starts with `PUSH20 <its own address>`, which is all that differs between two
  ///      deployments of the same code. Zeroes those 20 bytes in `runtimeCode` itself before hashing.
  function maskedCodeHash(bytes memory runtimeCode) internal pure returns (bytes32) {
    if (runtimeCode.length > 20 && runtimeCode[0] == PUSH20) {
      for (uint256 i = 1; i < 21; ++i) {
        runtimeCode[i] = 0;
      }
    }
    return keccak256(runtimeCode);
  }

  /// @dev Without `FOUNDRY_LIBRARIES`, forge links the Spoke to a library address of its own choosing.
  function requireLinked(bytes memory spokeBytecode, address liquidationLogic) internal pure {
    bytes21 linkedCall = bytes21(abi.encodePacked(PUSH20, liquidationLogic));
    for (uint256 i; i + 21 <= spokeBytecode.length; ++i) {
      bytes32 word;
      assembly ('memory-safe') {
        word := mload(add(add(spokeBytecode, 0x20), i))
      }
      if (bytes21(word) == linkedCall) {
        return;
      }
    }
    revert SpokeNotLinked(liquidationLogic);
  }
}
