// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {IUniswapV2Pair} from "../../src/interfaces/IUniswapV2Pair.sol";

/// @title MockPulseXPair — controllable PulseX V2 / UniswapV2 pair stub.
/// @notice Lets tests advance reserves and the cumulative-price
///         accumulators manually, mimicking how a real pair behaves
///         across multiple blocks. Has the same UQ112x112 + per-second
///         accumulation semantics as the real V2 pair contract.
contract MockPulseXPair is IUniswapV2Pair {
    address public immutable override token0;
    address public immutable override token1;

    uint112 internal _reserve0;
    uint112 internal _reserve1;
    uint32 internal _blockTimestampLast;

    uint256 public override price0CumulativeLast;
    uint256 public override price1CumulativeLast;

    constructor(address _token0, address _token1) {
        token0 = _token0;
        token1 = _token1;
    }

    function getReserves()
        external
        view
        override
        returns (uint112 reserve0, uint112 reserve1, uint32 blockTimestampLast)
    {
        return (_reserve0, _reserve1, _blockTimestampLast);
    }

    /// @notice Set reserves and advance time, accumulating UQ112x112
    ///         price deltas exactly the way the real pair does in `_update`.
    function update(uint112 newReserve0, uint112 newReserve1, uint32 newBlockTimestamp) external {
        if (_blockTimestampLast != 0 && newBlockTimestamp > _blockTimestampLast && _reserve0 != 0 && _reserve1 != 0) {
            uint32 elapsed;
            unchecked {
                elapsed = newBlockTimestamp - _blockTimestampLast;
                price0CumulativeLast += (uint256(_encode(_reserve1)) / _reserve0) * elapsed;
                price1CumulativeLast += (uint256(_encode(_reserve0)) / _reserve1) * elapsed;
            }
        }
        _reserve0 = newReserve0;
        _reserve1 = newReserve1;
        _blockTimestampLast = newBlockTimestamp;
    }

    function _encode(uint112 x) private pure returns (uint224) {
        return uint224(x) * 2 ** 112;
    }
}
