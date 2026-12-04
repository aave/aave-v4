// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

/// @notice One price per reserve, held in storage so the Prover picks any value.
/// @dev Like AaveOracle._getSourcePrice, a zero price reverts.
contract NoCollateralNoDebtOracle {
  mapping(uint256 reserveId => uint256) internal _prices;

  function getReservePrice(uint256 reserveId) external view returns (uint256) {
    uint256 price = _prices[reserveId];
    require(price > 0);
    return price;
  }
}
