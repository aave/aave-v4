/*
 * Bit search equivalence.
 * LibBit.fls returns the same value as the CVL model exactFls for every 256-bit word: the index of the
 * highest set bit, or 256 for zero.
 */

import "./helpers/BitMath.spec";

// getFls calls the original LibBit.fls without a summary.
methods {
    function getFls(uint256) external returns (uint256) envfree;
}

// LibBit.fls returns the zero-based index of the highest set bit, or 256 for a zero word.
rule exactHighestBit(uint256 word) {
    // The Solidity bit search returns the same result as the CVL model.
    assert getFls(word) == exactFls(word);
}
