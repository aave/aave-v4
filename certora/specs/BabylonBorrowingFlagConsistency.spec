/*
 * Borrowing flag consistency (BabylonSpoke).
 * A user's borrowing bit for a reserve is set exactly when the user has drawn shares in that reserve.
 * It holds after the constructor and is preserved by every external function except multicall.
 */

// The Hub is the upstream symbolic Hub: its calls write only CVL ghosts, never the Spoke, and draw
// returns at least one share (the real Hub.draw reverts on a zero amount and rounds shares up).
import "./helpers/symbolicRepresentation/SymbolicHub.spec";

// PositionStatusMap is the upstream symbolic bitmap: the bits are the ghosts isBorrowing and
// isUsingAsCollateral, kept for one user per call (userGhost).
import "./helpers/symbolicRepresentation/SymbolicPositionStatus.spec";

// Used by SymbolicHub.spec (upstream defines it in common.spec).
persistent ghost uint256 RAY {
    axiom RAY == 10^27;
}

// One user per call: every drawnShares write is assumed to be for userGhost, the user whose bits the
// symbolic bitmap updates. Calls that write drawnShares of two users are not checked.
hook Sstore _userPositions[KEY address user][KEY uint256 reserveId].drawnShares uint120 newValue (uint120 oldValue) {
    require userGhost == user, "One user per call: drawnShares is written for the user tracked by the symbolic bitmap";
}

methods {
    // Remove the raw storage readers from the scene so the Prover can analyze the Spoke's storage.
    // Both are views that write nothing.
    function _.extSload(bytes32) external => NONDET DELETE;
    function _.extSloads(bytes32[]) external => NONDET DELETE;

    // Return arbitrary account data. The real function writes only dynamicConfigKey, which the
    // invariant does not read. Its result only feeds health-factor reverts and the risk premium.
    function Spoke._processUserAccountData(address user, bool refreshConfig) internal returns (ISpoke.UserAccountData memory)
        => arbitraryAccountData();

    // Omit the premium refresh: it writes riskPremium, premiumShares and premiumOffsetRay only.
    function Spoke._notifyRiskPremiumUpdate(address user, uint256 newRiskPremium) internal => NONDET;

    // Return arbitrary values without changing state. Left unresolved, these calls would havoc the
    // bitmap ghosts. Assumes neither contract calls back into the Spoke.
    function _.consumeScheduledOp(address caller, bytes data) external => NONDET ALL;
    function _.setReserveSource(uint256 reserveId, address source) external => NONDET ALL;
}

function arbitraryAccountData() returns ISpoke.UserAccountData {
    ISpoke.UserAccountData result;
    return result;
}

// A user's borrowing flag for a reserve is set if and only if they have drawn shares in it.
invariant borrowingFlagIffDrawnShares(address user, uint256 reserveId)
    isBorrowing[user][reserveId] <=> currentContract._userPositions[user][reserveId].drawnShares > 0
    // multicall is excluded. It delegatecalls into this same contract with calldata chosen by the
    // caller. Each inner call is one of this contract's own functions, run with the same msg.sender,
    //  and each of them is checked on its own by this invariant by induction.
    filtered { f -> f.selector != sig:multicall(bytes[]).selector }
