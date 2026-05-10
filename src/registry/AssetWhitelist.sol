// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

/// @title AssetWhitelist — bridge-aware token registry.
/// @author Intrepid Development
/// @notice Caps a protocol's exposure to bridged assets and attaches a
///         configured oracle + risk classification per token. Designed
///         for protocols on PulseChain (or any chain where bridged
///         assets carry meaningfully different risk than native ones)
///         but works on Ethereum too — it's just a typed registry with
///         an exposure cap.
///
/// @dev    Two patterns this enables:
///
///         1. Use `requireConfigured(token)` as a modifier-equivalent
///            before any function that accepts an arbitrary ERC-20
///            address — guarantees the protocol is only ever holding
///            tokens whose configuration the operator has signed off
///            on. Halts cold the "anyone deposits anything" attack
///            surface.
///
///         2. Use `enforceExposureCap(token, contractBalance)` after
///            any operation that increases the protocol's holding —
///            reverts if the operator-set per-asset cap is exceeded.
///            Cap is denominated in the asset's own units (wei-scaled
///            for the asset's decimals), not USD.
///
///         The registry deliberately does NOT track the protocol's
///         live balance — that's the responsibility of the caller, who
///         knows the relevant accounting context. This keeps the
///         registry stateless re: balances and free of reentrancy
///         concerns when the underlying token has callbacks.
contract AssetWhitelist {
    /* ------------------------------- Errors -------------------------------- */

    error Unauthorised(address caller);
    error AssetNotConfigured(address token);
    error ExposureCapExceeded(address token, uint256 actual, uint256 cap);
    error InvalidConfig();

    /* ------------------------------- Events -------------------------------- */

    event AssetConfigured(
        address indexed token,
        address oracle,
        uint256 maxExposure,
        bool bridged,
        uint8 riskTier
    );
    event AssetRemoved(address indexed token);
    event OwnerTransferred(address indexed previousOwner, address indexed newOwner);

    /* ------------------------------ Storage -------------------------------- */

    struct AssetConfig {
        /// @notice The oracle to consult for this asset's price. Address(0) = no oracle bound.
        address oracle;
        /// @notice Cap on protocol holdings of this asset, in the asset's wei.
        uint256 maxExposure;
        /// @notice True if this is a bridged version of an L1 asset.
        bool bridged;
        /// @notice Risk tier — 0 native, 1 bridged-blue-chip, 2 bridged-other,
        ///         3 native-but-illiquid, 4+ exotic. Caller policy.
        uint8 riskTier;
        /// @notice True if the registry has an entry for this token. Distinguishes
        ///         "not configured" from "configured with default-zero values".
        bool configured;
    }

    /// @notice Per-token registry entry.
    mapping(address token => AssetConfig) public assetConfig;

    /// @notice Owner with privileges to configure assets. Should hold a
    ///         multisig / timelock in production.
    address public owner;

    /* ----------------------------- Constructor ----------------------------- */

    constructor(address _owner) {
        if (_owner == address(0)) revert Unauthorised(address(0));
        owner = _owner;
        emit OwnerTransferred(address(0), _owner);
    }

    /* -------------------------------- Modifiers ---------------------------- */

    modifier onlyOwner() {
        if (msg.sender != owner) revert Unauthorised(msg.sender);
        _;
    }

    /* ----------------------------- Owner actions --------------------------- */

    /// @notice Configure or update an asset's registry entry.
    /// @param token        The ERC-20 address.
    /// @param oracle       Oracle to consult; address(0) for no oracle.
    /// @param maxExposure  Cap on protocol holdings, in the asset's wei.
    /// @param bridged      True if bridged from another chain.
    /// @param riskTier     Operator-defined risk classification.
    function configure(
        address token,
        address oracle,
        uint256 maxExposure,
        bool bridged,
        uint8 riskTier
    )
        external
        onlyOwner
    {
        if (token == address(0)) revert InvalidConfig();
        assetConfig[token] = AssetConfig({
            oracle: oracle,
            maxExposure: maxExposure,
            bridged: bridged,
            riskTier: riskTier,
            configured: true
        });
        emit AssetConfigured(token, oracle, maxExposure, bridged, riskTier);
    }

    /// @notice Remove an asset from the registry. Existing protocol
    ///         holdings of the asset are not affected — call sites that
    ///         use `requireConfigured` will simply revert from then on.
    function remove(address token) external onlyOwner {
        if (!assetConfig[token].configured) revert AssetNotConfigured(token);
        delete assetConfig[token];
        emit AssetRemoved(token);
    }

    function transferOwnership(address newOwner) external onlyOwner {
        if (newOwner == address(0)) revert InvalidConfig();
        emit OwnerTransferred(owner, newOwner);
        owner = newOwner;
    }

    /* ------------------------- Caller-side helpers ------------------------- */

    /// @notice Reverts if `token` is not in the registry. Use as the
    ///         first line of any protocol function that accepts an
    ///         arbitrary ERC-20 address.
    function requireConfigured(address token) external view {
        if (!assetConfig[token].configured) revert AssetNotConfigured(token);
    }

    /// @notice Reverts if the current `actualBalance` exceeds the
    ///         configured cap for `token`. Caller supplies the balance
    ///         since they already have it in context — registry stays
    ///         stateless re: balances.
    function enforceExposureCap(address token, uint256 actualBalance) external view {
        AssetConfig memory c = assetConfig[token];
        if (!c.configured) revert AssetNotConfigured(token);
        if (actualBalance > c.maxExposure) {
            revert ExposureCapExceeded(token, actualBalance, c.maxExposure);
        }
    }

    /* ------------------------------- View utils ---------------------------- */

    function isConfigured(address token) external view returns (bool) {
        return assetConfig[token].configured;
    }

    function oracleOf(address token) external view returns (address) {
        return assetConfig[token].oracle;
    }
}
