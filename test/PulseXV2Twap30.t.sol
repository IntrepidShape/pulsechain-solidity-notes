// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {Test} from "forge-std/Test.sol";
import {PulseXV2Twap30} from "../src/oracles/PulseXV2Twap30.sol";
import {MockPulseXPair} from "./mocks/MockPulseXPair.sol";

/// @title PulseXV2Twap30 unit + manipulation-resistance tests.
/// @notice Demonstrates the TWAP's defining property: a single-block
///         price spike does not move the 30-minute average by more
///         than the spike's duration / 30 minutes ratio. This is the
///         whole point of using a TWAP in the first place — without
///         the assertion below, the oracle could be a bare
///         `getReserves` reader and you'd never know.
contract PulseXV2Twap30Test is Test {
    MockPulseXPair internal pair;
    PulseXV2Twap30 internal oracle;

    address internal constant TOKEN0 = address(0xAAAA);
    address internal constant TOKEN1 = address(0xBBBB);

    /// @dev Initial pair state: 1 token0 = 2 token1 (e.g. WPLS at $0.000050,
    ///      USDC at $0.0000250 — illustrative only).
    uint112 internal constant R0_INIT = 1_000_000 ether;
    uint112 internal constant R1_INIT = 2_000_000 ether;
    uint32 internal constant T0 = 1_700_000_000;

    function setUp() public {
        pair = new MockPulseXPair(TOKEN0, TOKEN1);
        // Seed reserves at T0; cumulative accumulators start at zero.
        pair.update(R0_INIT, R1_INIT, T0);
        vm.warp(T0);
        oracle = new PulseXV2Twap30(address(pair));
    }

    /* ------------------------------- Update --------------------------------- */

    function test_update_revertsBeforeWindowElapsed() public {
        // Advance the pair (triggers cumulative-price accumulation) but
        // not far enough.
        vm.warp(T0 + 10 minutes);
        pair.update(R0_INIT, R1_INIT, T0 + 10 minutes);

        vm.expectRevert(abi.encodeWithSelector(PulseXV2Twap30.WindowNotElapsed.selector, 10 minutes, 30 minutes));
        oracle.update();
    }

    function test_update_succeedsAfterWindow() public {
        vm.warp(T0 + 31 minutes);
        pair.update(R0_INIT, R1_INIT, T0 + 31 minutes);
        oracle.update();
        // Stable reserves → average price equals spot price (1 token0 = 2 token1).
        uint256 quote = oracle.consult(1 ether);
        // Expect ~2 ether out, with single-wei tolerance for UQ112x112 truncation.
        assertApproxEqAbs(quote, 2 ether, 1, "TWAP under stable reserves should equal spot");
    }

    /* ------------------- Manipulation-resistance assertion ----------------- */

    /// @notice The defining property: a flash-loan-style spike that
    ///         lasts one block barely moves a 30-minute average. If
    ///         this assertion ever fails, the contract is broken.
    ///
    ///         Sequence modelled here:
    ///           Block N (T+30min):    attacker swaps in, reserves
    ///                                 spike from 1M/2M to 1M/20M.
    ///           Block N+1 (T+30min+12s): attacker swaps out, reserves
    ///                                     return to 1M/2M.
    ///           Stable for the rest of the 30-min window.
    ///         Result: 12 sec of 10x price embedded in a 30-min window.
    function test_singleBlockSpikeBarelyMovesTwap() public {
        // ─── Baseline snapshot at T+30min with stable reserves the whole way.
        vm.warp(T0 + 30 minutes);
        pair.update(R0_INIT, R1_INIT, T0 + 30 minutes);
        oracle.update();

        // ─── Same block: attacker swaps to 10x reserves. Pair's mock
        //     `update` integrates 0 seconds against the previous price
        //     (no time has elapsed) and stores the new spiked reserves.
        pair.update(R0_INIT, uint112(R1_INIT * 10), T0 + 30 minutes);

        // ─── 12 seconds later: attacker swaps back. Mock integrates
        //     12 seconds against the SPIKED reserves (current state
        //     before this update), then writes back stable reserves.
        vm.warp(T0 + 30 minutes + 12);
        pair.update(R0_INIT, R1_INIT, T0 + 30 minutes + 12);

        // ─── Stable for the rest of the window. Mock integrates
        //     (30 min - 12 sec) at stable price.
        vm.warp(T0 + 60 minutes);
        pair.update(R0_INIT, R1_INIT, T0 + 60 minutes);

        oracle.update();
        uint256 quote = oracle.consult(1 ether);

        // 12s at price 20 + 1788s at price 2 over a 1800-sec window:
        //   weight_spike  = 12 / 1800
        //   weight_normal = 1788 / 1800
        //   expected ≈ 20 * (12/1800) + 2 * (1788/1800)
        //            ≈ 0.1333 + 1.9866 ≈ 2.12 ether
        assertGt(quote, 2 ether, "TWAP should move some in spike direction");
        assertLt(quote, 2.25 ether, "TWAP should NOT track spot - 30-min smoothing must dominate");
    }

    function test_consult_revertsBeforeFirstUpdate() public {
        vm.expectRevert(PulseXV2Twap30.NotInitialised.selector);
        oracle.consult(1 ether);
    }

    /* ----------------------------- Sanity checks ---------------------------- */

    function test_immutables() public view {
        assertEq(address(oracle.PAIR()), address(pair));
        assertEq(oracle.TOKEN0(), TOKEN0);
        assertEq(oracle.WINDOW(), 30 minutes);
    }

    function test_constructorRevertsOnZeroPair() public {
        vm.expectRevert(PulseXV2Twap30.InvalidPair.selector);
        new PulseXV2Twap30(address(0));
    }
}
