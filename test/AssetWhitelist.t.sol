// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {Test} from "forge-std/Test.sol";
import {AssetWhitelist} from "../src/registry/AssetWhitelist.sol";

contract AssetWhitelistTest is Test {
    AssetWhitelist internal registry;

    address internal owner = address(0xA110CA7E);
    address internal stranger = address(0xBADBEEF);

    address internal constant USDC = address(0xCC5C);
    address internal constant ORACLE = address(0x0FACE);

    function setUp() public {
        registry = new AssetWhitelist(owner);
    }

    /* ------------------------------- Configure ----------------------------- */

    function test_configure_byOwner_setsConfig() public {
        vm.prank(owner);
        registry.configure(USDC, ORACLE, 1_000_000e6, true, 2);

        (address oracle, uint256 cap, bool bridged, uint8 tier, bool configured) = registry.assetConfig(USDC);
        assertEq(oracle, ORACLE);
        assertEq(cap, 1_000_000e6);
        assertTrue(bridged);
        assertEq(tier, 2);
        assertTrue(configured);
    }

    function test_configure_byNonOwner_reverts() public {
        vm.prank(stranger);
        vm.expectRevert(abi.encodeWithSelector(AssetWhitelist.Unauthorised.selector, stranger));
        registry.configure(USDC, ORACLE, 1e18, true, 2);
    }

    function test_configure_zeroToken_reverts() public {
        vm.prank(owner);
        vm.expectRevert(AssetWhitelist.InvalidConfig.selector);
        registry.configure(address(0), ORACLE, 1e18, false, 0);
    }

    function test_configure_emitsEvent() public {
        vm.expectEmit(true, false, false, true);
        emit AssetWhitelist.AssetConfigured(USDC, ORACLE, 1e18, true, 2);
        vm.prank(owner);
        registry.configure(USDC, ORACLE, 1e18, true, 2);
    }

    /* -------------------------------- Remove ------------------------------- */

    function test_remove_byOwner_clearsEntry() public {
        vm.startPrank(owner);
        registry.configure(USDC, ORACLE, 1e18, false, 0);
        registry.remove(USDC);
        vm.stopPrank();
        assertFalse(registry.isConfigured(USDC));
    }

    function test_remove_unconfigured_reverts() public {
        vm.prank(owner);
        vm.expectRevert(abi.encodeWithSelector(AssetWhitelist.AssetNotConfigured.selector, USDC));
        registry.remove(USDC);
    }

    /* ----------------------- requireConfigured / cap ----------------------- */

    function test_requireConfigured_passesForConfigured() public {
        vm.prank(owner);
        registry.configure(USDC, ORACLE, 1e18, false, 0);
        registry.requireConfigured(USDC); // no revert.
    }

    function test_requireConfigured_revertsForUnconfigured() public {
        vm.expectRevert(abi.encodeWithSelector(AssetWhitelist.AssetNotConfigured.selector, USDC));
        registry.requireConfigured(USDC);
    }

    function test_enforceExposureCap_underCap_passes() public {
        vm.prank(owner);
        registry.configure(USDC, ORACLE, 1_000e18, false, 0);
        registry.enforceExposureCap(USDC, 999e18); // no revert.
    }

    function test_enforceExposureCap_overCap_reverts() public {
        vm.prank(owner);
        registry.configure(USDC, ORACLE, 1_000e18, false, 0);
        vm.expectRevert(abi.encodeWithSelector(AssetWhitelist.ExposureCapExceeded.selector, USDC, 1_001e18, 1_000e18));
        registry.enforceExposureCap(USDC, 1_001e18);
    }

    /* --------------------------- Ownership transfer ------------------------ */

    function test_transferOwnership_byOwner_works() public {
        vm.prank(owner);
        registry.transferOwnership(stranger);
        assertEq(registry.owner(), stranger);
    }

    function test_transferOwnership_byNonOwner_reverts() public {
        vm.prank(stranger);
        vm.expectRevert(abi.encodeWithSelector(AssetWhitelist.Unauthorised.selector, stranger));
        registry.transferOwnership(stranger);
    }

    function test_transferOwnership_toZero_reverts() public {
        vm.prank(owner);
        vm.expectRevert(AssetWhitelist.InvalidConfig.selector);
        registry.transferOwnership(address(0));
    }
}
