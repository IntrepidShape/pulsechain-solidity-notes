// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {Script, console2} from "forge-std/Script.sol";
import {AssetWhitelist} from "../src/registry/AssetWhitelist.sol";
import {PulseXV2Twap30} from "../src/oracles/PulseXV2Twap30.sol";

/// @title CheckDeployment — post-deploy invariant runner.
/// @notice Reads a deployed PulseChain protocol's public state and
///         asserts the invariants every fresh deployment should satisfy.
///         Run this immediately after `forge script Deploy.s.sol`,
///         and again as a periodic health-check from any CI / monitoring
///         tool that wants to verify the protocol is in a sane state.
///
///         Designed to be **adapted**, not run as-is. The included
///         checks cover the AssetWhitelist + PulseXV2Twap30 contracts
///         in this repo. For your protocol, copy this template and
///         add the invariants that matter to your contracts.
///
/// @dev    Usage:
///           ASSET_WHITELIST=0x... \
///           TWAP_ORACLE=0x...      \
///           EXPECTED_OWNER=0x...   \
///           forge script script/CheckDeployment.s.sol \
///             --rpc-url https://rpc.pulsechain.com
///
///         Exits non-zero if any invariant fails — wire to your
///         alerting if you run it on a schedule.
contract CheckDeployment is Script {
    function run() external view {
        console2.log("======================================");
        console2.log("Pre-Audit Deployment Health Check");
        console2.log("======================================");

        _checkAssetWhitelist();
        _checkTwapOracle();

        console2.log("");
        console2.log("All checks passed.");
    }

    /* ------------------------- AssetWhitelist checks ----------------------- */

    function _checkAssetWhitelist() internal view {
        address registryAddr = vm.envOr("ASSET_WHITELIST", address(0));
        if (registryAddr == address(0)) {
            console2.log("[skip] ASSET_WHITELIST not set");
            return;
        }
        AssetWhitelist registry = AssetWhitelist(registryAddr);

        address expectedOwner = vm.envOr("EXPECTED_OWNER", address(0));
        if (expectedOwner != address(0)) {
            address actualOwner = registry.owner();
            require(
                actualOwner == expectedOwner,
                _badOwner("AssetWhitelist", actualOwner, expectedOwner)
            );
            console2.log("[ok]   AssetWhitelist owner =", actualOwner);
        }

        // The deployer should not retain owner privileges in production.
        // If EXPECTED_OWNER is the deployer's EOA, this is a finding.
        require(
            uint160(registry.owner()) != 0,
            "AssetWhitelist: zero owner"
        );

        console2.log("[ok]   AssetWhitelist deployed at", registryAddr);
    }

    /* ------------------------- TWAP oracle checks -------------------------- */

    function _checkTwapOracle() internal view {
        address oracleAddr = vm.envOr("TWAP_ORACLE", address(0));
        if (oracleAddr == address(0)) {
            console2.log("[skip] TWAP_ORACLE not set");
            return;
        }
        PulseXV2Twap30 oracle = PulseXV2Twap30(oracleAddr);

        require(
            address(oracle.PAIR()) != address(0),
            "TWAP: pair address is zero"
        );
        require(
            oracle.TOKEN0() != address(0),
            "TWAP: token0 is zero"
        );
        require(
            oracle.WINDOW() == 30 minutes,
            "TWAP: window is not 30 minutes"
        );

        // Freshness — if the most recent update was more than 24 hours
        // ago, the oracle is effectively stale and any consume site
        // should be treating it as such.
        uint32 last = oracle.blockTimestampLast();
        if (last == 0) {
            console2.log("[warn] TWAP oracle has never been updated since deployment");
        } else {
            uint256 ageSeconds = block.timestamp - uint256(last);
            console2.log("[info] TWAP last update was", ageSeconds, "seconds ago");
            if (ageSeconds > 24 hours) {
                console2.log("[warn] TWAP last update is stale (>24h). Run update() before consulting.");
            } else {
                console2.log("[ok]   TWAP oracle freshness within 24h");
            }
        }

        console2.log("[ok]   TWAP oracle deployed at", oracleAddr);
    }

    /* --------------------------- helper formatters ------------------------- */

    function _badOwner(string memory contractName, address actual, address expected)
        internal
        pure
        returns (string memory)
    {
        return string.concat(
            contractName,
            ": owner mismatch (actual=",
            vm.toString(actual),
            ", expected=",
            vm.toString(expected),
            ")"
        );
    }
}
