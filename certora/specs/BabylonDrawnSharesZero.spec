/*
 * No premium debt without drawn debt (BabylonSpoke).
 * A position with zero drawn shares has zero premium shares and zero premium offset.
 * It holds after the constructor and is preserved by every external function except multicall.
 */

// The Hub is the upstream symbolic Hub: its calls write only CVL ghosts, never the Spoke, and an
// asset has one drawn index within a call.
import "./helpers/symbolicRepresentation/SymbolicHub.spec";

// PositionStatusMap is the upstream symbolic bitmap, kept for one user per call (userGhost). The
// invariant does not read it: it only decides which reserves the premium refresh visits.
import "./helpers/symbolicRepresentation/SymbolicPositionStatus.spec";

// Used by SymbolicHub.spec (upstream defines it in common.spec).
persistent ghost uint256 RAY {
    axiom RAY == 10^27;
}

methods {
    // Remove the raw storage readers from the scene so the Prover can analyze the Spoke's storage.
    // Both are views that write nothing.
    function _.extSload(bytes32) external => NONDET DELETE;
    function _.extSloads(bytes32[]) external => NONDET DELETE;

    // Return arbitrary account data. The real function writes only dynamicConfigKey. The premium
    // refresh (_notifyRiskPremiumUpdate, not summarized) then runs with an arbitrary risk premium.
    function Spoke._processUserAccountData(address user, bool refreshConfig) internal returns (ISpoke.UserAccountData memory)
        => arbitraryAccountData();

    // Return arbitrary values without changing state. Left unresolved, these calls would havoc the
    // symbolic Hub's index ghosts. Assumes neither contract calls back into the Spoke.
    function _.consumeScheduledOp(address caller, bytes data) external => NONDET ALL;
    function _.setReserveSource(uint256 reserveId, address source) external => NONDET ALL;
}

function arbitraryAccountData() returns ISpoke.UserAccountData {
    ISpoke.UserAccountData result;
    return result;
}

// A position with zero drawn shares has zero premium shares and zero premium offset.
invariant drawnSharesZero(address user, uint256 reserveId)
    currentContract._userPositions[user][reserveId].drawnShares == 0 =>
        (currentContract._userPositions[user][reserveId].premiumShares == 0
            && currentContract._userPositions[user][reserveId].premiumOffsetRay == 0)
    // multicall is excluded: it delegatecalls into this contract with calldata chosen by the caller, which
    // the Prover havocs. Each inner call is one of the functions checked here.
    filtered { f -> f.selector != sig:multicall(bytes[]).selector }
