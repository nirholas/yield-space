// SPDX-License-Identifier: Apache-2.0
pragma solidity ^0.8.26;

import {Hooks} from "@uniswap/v4-core/src/libraries/Hooks.sol";

import {YieldSpaceHook} from "src/hooks/YieldSpaceHook.sol";
import {DeployYieldSpace} from "script/Deploy.s.sol";
import {ForgeTest} from "./utils/ForgeTest.sol";

/// @notice The deploy script must hand the hook constructor arguments it accepts. The maturity, swap fee and share
/// token name are constructor arguments that cannot change after deployment.
contract DeployScriptTest is ForgeTest {
    uint160 internal constant FLAGS = uint160(
        Hooks.BEFORE_INITIALIZE_FLAG | Hooks.BEFORE_ADD_LIQUIDITY_FLAG | Hooks.BEFORE_REMOVE_LIQUIDITY_FLAG
            | Hooks.BEFORE_SWAP_FLAG | Hooks.BEFORE_SWAP_RETURNS_DELTA_FLAG
    );

    DeployYieldSpace internal script;

    function setUp() public {
        setUpForge();
        vm.warp(1_800_000_000);
        script = new DeployYieldSpace();
    }

    /// @dev Process environment variables are shared by every test Foundry runs in parallel, so exactly one test
    /// touches the environment.
    function test_readsTheTermsFromTheEnvironmentAndTheHookAcceptsThem() public {
        vm.setEnv("MATURITY", vm.toString(block.timestamp + 180 days));
        vm.setEnv("SWAP_FEE_BPS", "10");
        vm.setEnv("SHARE_NAME", "YieldSpace LP");
        vm.setEnv("SHARE_SYMBOL", "YS-LP");

        (uint256 maturity, uint256 swapFeeBps, string memory shareName, string memory shareSymbol) =
            script.termsFromEnv();
        assertEq(maturity, block.timestamp + 180 days);
        assertEq(swapFeeBps, 10);
        assertEq(shareName, "YieldSpace LP");
        assertEq(shareSymbol, "YS-LP");

        YieldSpaceHook hook = YieldSpaceHook(
            deployHookTo(
                "src/hooks/YieldSpaceHook.sol:YieldSpaceHook",
                FLAGS,
                abi.encode(address(manager), maturity, swapFeeBps, shareName, shareSymbol)
            )
        );
        assertEq(hook.maturity(), maturity);
        assertEq(hook.swapFeeBps(), 10);
        assertEq(hook.name(), "YieldSpace LP");
        assertEq(hook.symbol(), "YS-LP");
    }
}
