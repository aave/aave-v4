/*
 * Collateral restrictions (BabylonSpoke), for spokes with at most 127 listed reserves.
 * Only the managed reserve can be enabled as collateral. Each user has at most one collateral reserve
 * and one debt reserve. The managed reserve is never borrowable and never borrowed. Unlisted reserves
 * have no hub and no position flags. Preserved by every external function except multicall.
 */

import "./helpers/BitMath.spec";

using BabylonSpokeHarness as spoke;

methods {
    function getReserveCount() external returns (uint256) envfree;
    function MAX_USER_RESERVES_LIMIT() external returns (uint16) envfree;
    function MANAGED_COLLATERAL_RESERVE_ID() external returns (uint256) envfree;
    function harnessIsCollateral(address,uint256) external returns (bool) envfree;
    function harnessIsBorrowing(address,uint256) external returns (bool) envfree;
    function harnessCollateralCount(address) external returns (uint256) envfree;
    function harnessBorrowCount(address) external returns (uint256) envfree;
    function harnessIsBorrowable(uint256) external returns (bool) envfree;

    // Omit premium refresh writes to riskPremium, premiumShares and premiumOffsetRay.
    // The helper does not directly change position bits, reserve flags, hubs or reserveCount.
    function Spoke._notifyRiskPremiumUpdate(address user, uint256 newRiskPremium) internal  => NONDET;
    function Premium.calculatePremiumRay(uint256,int256,uint256) internal returns (uint256)  => NONDET;
    // Omit premium field writes; keep the caller's drawnShares subtraction and borrowing-bit update.
    function UserPositionUtils.applyPremiumDelta(ISpoke.UserPosition storage position, IHubBase.PremiumDelta memory delta) internal
        => NONDET;
    // Return an arbitrary liquidation bonus.
    function LiquidationLogic.calculateLiquidationBonus(uint256,uint256,uint256,uint256)
        internal returns (uint256) => NONDET;
    // Return arbitrary results and omit external state changes and callbacks.
    function _.decimals() external => NONDET;
    function _.getAssetUnderlyingAndDecimals(uint256) external => NONDET;
    function _.getReservePrice(uint256) external => NONDET;
    function _.getAssetDrawnIndex(uint256) external => NONDET;
    function _.previewAddByAssets(uint256,uint256) external => NONDET;
    function _.previewRemoveByShares(uint256,uint256) external => NONDET;
    function _.add(uint256,uint256) external => NONDET;
    function _.draw(uint256,uint256,address) external => NONDET;
    function _.remove(uint256,uint256,address) external => NONDET;
    function _.restore(uint256,uint256,IHubBase.PremiumDelta) external => NONDET;
    function _.reportDeficit(uint256,uint256,IHubBase.PremiumDelta) external => NONDET;
    function _.setReserveSource(uint256,address) external => NONDET;
    function _.consumeScheduledOp(address,bytes) external => NONDET;
    function _.permit(address,address,uint256,uint256,uint8,bytes32,bytes32) external => NONDET;
    function _.safeTransferFrom(address,address,address,uint256) internal => NONDET;
    function AuthorityUtils.canCallWithDelay(address,address,address,bytes4) internal returns (bool,uint32)
        => NONDET;
    function SignatureChecker.isValidSignatureNowCalldata(address,bytes32,bytes calldata) internal returns (bool)
        => NONDET;
    // Return arbitrary asset units and rounded debt amounts.
    function MathUtils.uncheckedExp(uint256,uint256) internal returns (uint256) => NONDET;
    function WadRayMath.rayMulUp(uint256,uint256) internal returns (uint256) => NONDET;
    
    // Remove raw read-only storage accessors from the scene to allow storage splitting.
    function _.extSload(bytes32) external => NONDET DELETE;
    function _.extSloads(bytes32[]) external => NONDET DELETE;

    // Use the bit-search model checked by BabylonBitMathEquivalence.spec; keep other bitmap operations.
    function LibBit.fls(uint256 word) internal returns (uint256) => exactFls(word);

    // Leave restoredPremiumRay arbitrary and fix the unused signed delta fields to zero.
    function UserPositionUtils.calculatePremiumDelta(ISpoke.UserPosition storage position, uint256 sharesTaken, uint256 index,uint256 riskPremium, uint256 restoredPremiumRay) internal returns (IHubBase.PremiumDelta memory)
        => restrictionOnlyPremiumDelta();
    // Return arbitrary liquidation amounts; keep validation, share updates and deficit handling.
    function BabylonLiquidationLogic._calculateLiquidationAmounts(BabylonLiquidationLogic.CalculateLiquidationAmountsParams memory params) internal returns (BabylonLiquidationLogic.LiquidationAmounts memory)
        => arbitraryLiquidationAmounts();
    // Return arbitrary account data and omit dynamicConfigKey refreshes.
    // The caller's health-factor guard still runs on the returned value.
    function Spoke._processUserAccountData(address user, bool refreshConfig) internal returns (ISpoke.UserAccountData memory)
        => arbitraryAccountData();

    // Reject any unresolved external call without a summary.
    unresolved external in _._ => DISPATCH [] default ASSERT_FALSE;
}

// Assume at most 127 reserves, all in the first bitmap word, and Babylon's constructor-set user reserve limit.
definition MAX_RESERVES() returns uint256 = 127;

// Return arbitrary account data.
function arbitraryAccountData() returns ISpoke.UserAccountData {
    ISpoke.UserAccountData result;
    return result;
}

// Return arbitrary liquidation amounts.
function arbitraryLiquidationAmounts() returns BabylonLiquidationLogic.LiquidationAmounts {
    BabylonLiquidationLogic.LiquidationAmounts result;
    return result;
}

// Signed deltas are only passed to summarized calls or events in this model; fix them to zero.
// Leave restoredPremiumRay unconstrained.
function restrictionOnlyPremiumDelta() returns IHubBase.PremiumDelta {
    IHubBase.PremiumDelta result;
    require result.sharesDelta == 0, "Unobserved payload; its consumers are summarized.";
    require result.offsetRayDelta == 0, "Unobserved payload; its consumers are summarized.";
    return result;
}

// These invariants cover a fixed managed reserve ID. An upgrade that changes the ID
// requires a separate check of existing collateral positions and outstanding debt.
// Assume at most 127 reserves and Babylon's constructor-set user reserve limit.
function setup() {
    require spoke._reserveCount <= MAX_RESERVES(), "Proof scope: at most 127 reserves.";
    require MAX_USER_RESERVES_LIMIT() == 1, "Set by the BabylonSpoke constructor.";
}

// The invariants below exclude multicall.

// An unlisted reserve has no Hub, and no user has it as collateral or as debt.
invariant unlistedReserveIsEmpty(address user, uint256 reserveId)
    reserveId >= getReserveCount() =>
        spoke._reserves[reserveId].hub == 0 && !harnessIsCollateral(user, reserveId) && !harnessIsBorrowing(user, reserveId)
    filtered { f -> f.selector != sig:multicall(bytes[]).selector }
{
    preserved { setup(); }
}
        
// Only the managed reserve can be enabled as collateral among listed reserves.
invariant onlyManagedCollateral(address user, uint256 reserveId)
    reserveId < getReserveCount() => (harnessIsCollateral(user, reserveId) => reserveId == MANAGED_COLLATERAL_RESERVE_ID())
    filtered { f -> f.selector != sig:multicall(bytes[]).selector }
{
    preserved {
        require reserveId >= getReserveCount() => (!harnessIsCollateral(user, reserveId) && !harnessIsBorrowing(user, reserveId)), "Spoke validReserveId: unlisted reserves have no position flags.";
    }
    preserved liquidationCall(uint256 debtId, uint256 cover, address liquidatedUser, uint256 cap) with (env e) {
        setup();
    }
}

// With at most 127 listed reserves, each user has at most one enabled as collateral.
invariant collateralCountAtMostOne(address user)
    getReserveCount() <= MAX_RESERVES() => harnessCollateralCount(user) <= 1
    filtered { f -> f.selector != sig:multicall(bytes[]).selector }
{
    preserved {
        setup();
        // Assume the next reserve ID has no position flags before it can be listed.
        require (!harnessIsCollateral(user, spoke._reserveCount) && !harnessIsBorrowing(user, spoke._reserveCount)), "Spoke validReserveId: unlisted reserves have no position flags.";
    }
}

// With at most 127 listed reserves, each user borrows at most one reserve.
invariant borrowCountAtMostOne(address user)
    getReserveCount() <= MAX_RESERVES() => harnessBorrowCount(user) <= 1
    filtered { f -> f.selector != sig:multicall(bytes[]).selector }
{
    preserved {
        setup();
        // Assume the next reserve ID has no position flags before it can be listed.
        require (!harnessIsCollateral(user, spoke._reserveCount) && !harnessIsBorrowing(user, spoke._reserveCount)), "Spoke validReserveId: unlisted reserves have no position flags.";
    }
}

// The managed reserve is never borrowable.
invariant managedReserveNeverBorrowable()
    !harnessIsBorrowable(MANAGED_COLLATERAL_RESERVE_ID())
    filtered { f -> f.selector != sig:multicall(bytes[]).selector }

// Once listed, the managed reserve is never borrowed by any user.
invariant managedReserveNeverBorrowed(address user)
    MANAGED_COLLATERAL_RESERVE_ID() < getReserveCount() => !harnessIsBorrowing(user, MANAGED_COLLATERAL_RESERVE_ID())
    filtered { f -> f.selector != sig:multicall(bytes[]).selector }
{
    preserved {
        // If the managed reserve is unlisted, assume its position flags are clear.
        require MANAGED_COLLATERAL_RESERVE_ID() >= getReserveCount() => (!harnessIsCollateral(user, MANAGED_COLLATERAL_RESERVE_ID()) && !harnessIsBorrowing(user, MANAGED_COLLATERAL_RESERVE_ID())), "Spoke validReserveId: unlisted reserves have no position flags.";
        // Use the separate invariant that the managed reserve is not borrowable.
        requireInvariant managedReserveNeverBorrowable();
    }
    preserved liquidationCall(uint256 debtId, uint256 cover, address liquidatedUser, uint256 cap) with (env e) {
        setup();
    }
}
