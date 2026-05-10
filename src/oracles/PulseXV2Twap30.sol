// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {IUniswapV2Pair} from "../interfaces/IUniswapV2Pair.sol";

/// @title PulseXV2Twap30 — 30-minute TWAP over a PulseX V2 pair.
/// @author Intrepid Development
/// @notice Single-sided minimum-viable oracle replacement for Chainlink
///         on PulseChain. Reads the cumulative-price accumulators on a
///         UniswapV2-style pair, snapshots them at most every 30
///         minutes, and returns the average price across that window.
///
///         Manipulation cost ≈ liquidity-depth × window. A 30-min
///         window over a deep pair (e.g. WPLS/USDC on PulseX) is
///         expensive to manipulate; a shorter window or a shallow pair
///         is not. Tune to the depth of YOUR target pair.
///
/// @dev    Caller is responsible for sanity-checking the result. This
///         contract gives you a number; it does not tell you whether to
///         trust it. Never use the spot price from `getReserves` for a
///         financial decision — use this `consult` value, post-update.
///
///         To use:
///           1. Deploy with the PulseX V2 pair address you want to read.
///           2. Call `update()` regularly (every 30 min minimum) — any
///              caller can do this; consider an off-chain keeper or
///              wiring it into your protocol's other state-changing
///              functions.
///           3. Call `consult(amountIn)` to get the time-averaged
///              quote of token0 → token1 (single-sided).
///
///         For two-sided quotes, deploy two instances or extend with
///         `consult1` reading `price1CumulativeLast`.
contract PulseXV2Twap30 {
    /* ------------------------------- Errors -------------------------------- */

    error InvalidPair();
    error WindowNotElapsed(uint32 elapsed, uint32 required);
    error NotInitialised();

    /* ------------------------------- Events -------------------------------- */

    event Updated(uint256 priceCumulative, uint32 blockTimestamp, uint224 priceAverage);

    /* ------------------------------ Storage -------------------------------- */

    /// @notice The PulseX V2 pair this oracle reads.
    IUniswapV2Pair public immutable PAIR;

    /// @notice Token0 of the pair (the input token for `consult`).
    address public immutable TOKEN0;

    /// @notice Minimum window between accumulator snapshots, in seconds.
    uint32 public constant WINDOW = 30 minutes;

    /// @notice The last cumulative-price snapshot. Wraps modulo 2^256.
    uint256 public price0CumulativeLast;

    /// @notice The block timestamp at the last snapshot. Wraps mod 2^32.
    uint32 public blockTimestampLast;

    /// @notice The fixed-point average price across the last window.
    /// @dev    Encoded as UQ112x112 — divide by 2^112 to get a regular
    ///         ratio, or use `consult` to apply it to an input amount.
    uint224 public price0Average;

    /* ----------------------------- Constructor ----------------------------- */

    constructor(address _pair) {
        if (_pair == address(0)) revert InvalidPair();
        PAIR = IUniswapV2Pair(_pair);
        TOKEN0 = IUniswapV2Pair(_pair).token0();

        // Seed the snapshot from the pair's current state. The first
        // `update()` call after this needs a full WINDOW to elapse; any
        // call before that reverts with WindowNotElapsed.
        (,, uint32 ts) = IUniswapV2Pair(_pair).getReserves();
        if (ts == 0) revert InvalidPair();
        blockTimestampLast = ts;
        price0CumulativeLast = IUniswapV2Pair(_pair).price0CumulativeLast();
    }

    /* ------------------------------- Update -------------------------------- */

    /// @notice Snapshot the pair's cumulative-price accumulator and
    ///         compute the average across the elapsed window. Reverts
    ///         if less than `WINDOW` seconds have passed since the
    ///         previous snapshot.
    /// @dev    Permissionless — any caller can keep the oracle current.
    ///         Cumulative-price arithmetic is intentionally unchecked
    ///         to mirror UniswapV2's own wrap-around semantics; the
    ///         differentiation is correct so long as both values come
    ///         from the same accumulator.
    function update() external {
        (uint256 price0Cumulative,, uint32 blockTimestamp) = currentCumulativePrice();
        unchecked {
            uint32 elapsed = blockTimestamp - blockTimestampLast;
            if (elapsed < WINDOW) revert WindowNotElapsed(elapsed, WINDOW);

            // (price0Cumulative - price0CumulativeLast) is the integral
            // of the price across the window. Dividing by elapsed gives
            // the time-average. Truncation to uint224 is safe because
            // pair reserves cap at uint112.
            price0Average = uint224((price0Cumulative - price0CumulativeLast) / elapsed);
        }
        price0CumulativeLast = price0Cumulative;
        blockTimestampLast = blockTimestamp;
        emit Updated(price0Cumulative, blockTimestamp, price0Average);
    }

    /* ------------------------------- Consult ------------------------------- */

    /// @notice Apply the last computed average to an input amount of token0.
    /// @param  amountIn The amount of TOKEN0 to quote.
    /// @return amountOut The equivalent amount of token1 across the
    ///                   most recent 30-minute window.
    function consult(uint256 amountIn) external view returns (uint256 amountOut) {
        // price0Average is zero until the first update() — the
        // constructor only seeds the timestamp, not the average.
        if (price0Average == 0) revert NotInitialised();
        // Multiply by the UQ112x112 average and right-shift by 112 to
        // collapse the fixed-point. Using mulmod-friendly shape so we
        // don't overflow on realistic amounts.
        amountOut = (uint256(price0Average) * amountIn) >> 112;
    }

    /* ------------------------------- View utils ---------------------------- */

    /// @notice Read the pair's cumulative-price accumulator at the
    ///         current block, including the in-block extrapolation
    ///         that V2 pairs do natively.
    /// @return price0Cumulative The cumulative price of token1 per token0.
    /// @return price1Cumulative The cumulative price of token0 per token1.
    /// @return blockTimestamp   The block timestamp (mod 2^32).
    function currentCumulativePrice()
        public
        view
        returns (uint256 price0Cumulative, uint256 price1Cumulative, uint32 blockTimestamp)
    {
        blockTimestamp = uint32(block.timestamp % 2 ** 32);
        price0Cumulative = PAIR.price0CumulativeLast();
        price1Cumulative = PAIR.price1CumulativeLast();
        (uint112 reserve0, uint112 reserve1, uint32 reservesTimestamp) = PAIR.getReserves();
        if (reservesTimestamp != blockTimestamp) {
            unchecked {
                uint32 timeElapsed = blockTimestamp - reservesTimestamp;
                // (reserve1 / reserve0) as UQ112x112 — same encoding
                // V2 pairs use internally.
                price0Cumulative += (uint256(_encode(reserve1)) / reserve0) * timeElapsed;
                price1Cumulative += (uint256(_encode(reserve0)) / reserve1) * timeElapsed;
            }
        }
    }

    /// @dev Encode a uint112 as UQ112x112.
    function _encode(uint112 x) private pure returns (uint224) {
        return uint224(x) * 2 ** 112;
    }
}
