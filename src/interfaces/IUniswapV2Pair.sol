// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

/// @title Minimal Uniswap V2 / PulseX V2 pair interface used by the TWAP oracle.
/// @notice Pair contracts on PulseX V2 are bytecode-equivalent to
///         UniswapV2Pair on Ethereum. The cumulative-price fields are
///         what enable a manipulation-resistant TWAP: they are
///         block-scoped accumulators that any reader can snapshot and
///         differentiate over time.
interface IUniswapV2Pair {
    function token0() external view returns (address);
    function token1() external view returns (address);
    function getReserves()
        external
        view
        returns (uint112 reserve0, uint112 reserve1, uint32 blockTimestampLast);
    function price0CumulativeLast() external view returns (uint256);
    function price1CumulativeLast() external view returns (uint256);
}
