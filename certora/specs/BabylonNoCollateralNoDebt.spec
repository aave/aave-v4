/*
 * No debt without collateral (BabylonSpoke, 4-argument liquidationCall).
 * After a successful liquidation, a liquidated user left without collateral has no drawn debt and no
 * premium debt in any reserve, including after deficit reporting.
 */

// The Hub is the upstream symbolic Hub, with its ERC20 model: its calls and the token transfers write
// only CVL ghosts, never the Spoke.
import "./helpers/symbolicRepresentation/SymbolicHub.spec";

// PositionStatusMap is the upstream symbolic bitmap: the bits are the ghosts isBorrowing and
// isUsingAsCollateral of one user (userGhost), and reserveCountGhost is that user's collateral count.
import "./helpers/symbolicRepresentation/SymbolicPositionStatus.spec";

using BabylonSpokeHarness as spoke;
// One arbitrary non-zero price per reserve, constant during the call.
using NoCollateralNoDebtOracle as oracle;

// Used by SymbolicHub.spec (upstream defines it in common.spec).
persistent ghost uint256 RAY {
    axiom RAY == 10^27;
}

methods {
    function MANAGED_COLLATERAL_RESERVE_ID() external returns (uint256) envfree;
    function getReserveCount() external returns (uint256) envfree;

    // Remove the raw storage readers from the scene so the Prover can analyze the Spoke's storage.
    // Both are views that write nothing.
    function _.extSload(bytes32) external => NONDET DELETE;
    function _.extSloads(bytes32[]) external => NONDET DELETE;

    // Any external call the Prover cannot resolve fails the rule instead of being havoced.
    unresolved external in _._ => DISPATCH [] default ASSERT_FALSE;

    // Return arbitrary account data, except for the active collateral count (see countsOnlyAccountData).
    // The real function writes only dynamicConfigKey, which nothing here reads.
    function Spoke._processUserAccountData(address user, bool refreshConfig) internal returns (ISpoke.UserAccountData memory)
        => countsOnlyAccountData();
}

// Arbitrary account data, except that activeCollateralCount is at most the user's collateral-bit count.
// Read from _processUserAccountData, not machine-checked. The deficit decision reads only the two
// counts, and an arbitrary borrowCount can only add deficit reports, which zero debt.
function countsOnlyAccountData() returns ISpoke.UserAccountData {
    ISpoke.UserAccountData result;
    require result.activeCollateralCount <= reserveCountGhost, "Read from _processUserAccountData: only reserves with the collateral bit set are counted.";
    return result;
}

// Zero drawn debt and zero premium debt, whatever the Hub's drawn index is.
definition noDebt(address user, uint256 reserveId) returns bool =
    spoke._userPositions[user][reserveId].drawnShares == 0
        && spoke._userPositions[user][reserveId].premiumShares == 0
        && spoke._userPositions[user][reserveId].premiumOffsetRay == 0;

// Premium fields are zero when there are no drawn shares (invariant drawnSharesZero).
definition premiumBackedByDrawnShares(address user, uint256 reserveId) returns bool =
    spoke._userPositions[user][reserveId].drawnShares == 0 =>
        (spoke._userPositions[user][reserveId].premiumShares == 0
            && spoke._userPositions[user][reserveId].premiumOffsetRay == 0);

// The condition under which Spoke._processUserAccountData counts the managed reserve as collateral.
// Only the managed reserve is read: invariant onlyManagedCollateral (BabylonCollateralRestrictions.spec)
// proves no other listed reserve can be enabled as collateral.
function hasCollateral(address user) returns bool {
    uint256 managed = MANAGED_COLLATERAL_RESERVE_ID();
    uint32 configKey = spoke._userPositions[user][managed].dynamicConfigKey;
    return spoke._userPositions[user][managed].suppliedShares > 0
        && isUsingAsCollateral[user][managed]
        && spoke._dynamicConfig[managed][configKey].collateralFactor > 0;
}

// After a liquidation, a user with no collateral left has no debt in any reserve.
rule noCollateralNoDebtAfterLiquidation(env e, uint256 debtReserveId, uint256 debtToCover, address user, uint256 maxCollateralToRemove, uint256 reserveId) {
    
    // Proof scope for the liquidated user: at most 127 listed reserves, one user per call, and the
    // invariants of BabylonCollateralRestrictions.spec restated on the symbolic bitmap.
    require userGhost == user, "One user per call: the liquidation touches the bitmap of the liquidated user only.";
    require reserveCountGhost == (isUsingAsCollateral[user][MANAGED_COLLATERAL_RESERVE_ID()] ? 1 : 0),"Invariants collateralCountAtMostOne, onlyManagedCollateral and unlistedReserveIsEmpty (BabylonCollateralRestrictions.spec): the managed reserve is the only collateral.";
    require forall uint256 a. forall uint256 b. isBorrowing[user][a] && isBorrowing[user][b] => a == b,"Invariants borrowCountAtMostOne and unlistedReserveIsEmpty (BabylonCollateralRestrictions.spec): the user has at most one debt reserve.";
    
    // Invariants proved in other Babylon specs, restated for one position of the liquidated user.
        // debtReservedId
    require spoke._userPositions[user][debtReserveId].drawnShares > 0 => isBorrowing[user][debtReserveId],"Invariant borrowingFlagIffDrawnShares (BabylonBorrowingFlagConsistency.spec): the deficit loop only visits flagged reserves.";
    require premiumBackedByDrawnShares(user, debtReserveId),"Invariant drawnSharesZero (BabylonDrawnSharesZero.spec): unflagged premium is never cleared.";
        // reserveId
    require spoke._userPositions[user][reserveId].drawnShares > 0 => isBorrowing[user][reserveId],"Invariant borrowingFlagIffDrawnShares (BabylonBorrowingFlagConsistency.spec): the deficit loop only visits flagged reserves.";
    require isBorrowing[user][reserveId] => reserveId < getReserveCount(),"Invariant unlistedReserveIsEmpty (BabylonCollateralRestrictions.spec): unlisted reserves carry no flag; the loops start below the count.";
    require premiumBackedByDrawnShares(user, reserveId),"Invariant drawnSharesZero (BabylonDrawnSharesZero.spec): unflagged premium is never cleared.";

    // No "no collateral => no debt" assumption here: the call reverts if the user has no collateral.
    liquidationCall(e, debtReserveId, debtToCover, user, maxCollateralToRemove);

    assert !hasCollateral(user) => noDebt(user, reserveId);
}


