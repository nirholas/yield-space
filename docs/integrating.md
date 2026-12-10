# Integrating YieldSpace

## From Solidity

```solidity
import {YieldSpaceHook} from "yield-space/src/hooks/YieldSpaceHook.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";

// Constructor arguments are fixed for the life of the hook: the PoolManager, the maturity (a Unix timestamp in
// seconds, in the future), the swap fee in basis points (below 10000) and the ERC-20 share token's name and symbol.
// On a live chain deploy with a mined CREATE2 salt so the address carries the flag bits: script/Deploy.s.sol.
YieldSpaceHook hook = new YieldSpaceHook{salt: salt}(
    poolManager, block.timestamp + 180 days, 10, "YieldSpace LP", "YS-LP"
);

PoolKey memory key = PoolKey({
    currency0: currencyA,          // must sort below currency1; currency1 is taken to be the claim
    currency1: currencyB,
    fee: 0,                        // never charged: the hook's swapFeeBps is the only fee
    tickSpacing: 60,               // ignored by the curve
    hooks: IHooks(address(hook))
});

poolManager.initialize(key, startingSqrtPriceX96);   // one hook serves one pool
```

Liquidity goes through the hook (`hook.addLiquidity(...)`, `hook.removeLiquidity(...)`), not the `PoolManager`. Read `hook.quote(zeroForOne, exactInput, amount)` before a swap and `hook.impliedRate()` (18 decimals) for the rate.

## From TypeScript

`@hookforge/sdk` is not published to npm. Build it from a clone of [HookForge](https://github.com/nirholas/hookforge) (`npm run build -w @hookforge/registry -w @hookforge/sdk`).

```ts
import {getHook, hookAddress, poolKeyFor, poolId} from "@hookforge/sdk";

const hook = getHook("yield-space");
const address = hookAddress("yield-space", 8453);              // Base
const key = poolKeyFor({
  hook: address,
  currencyA: USDC,
  currencyB: WETH,
  tickSpacing: 60,
});
console.log(poolId(key));
```

## Identifying the hook from an address

Any caller holding only a hook address can find out what it is, without a registry:

```solidity
IHookMetadata(hookAddress).hookName();   // "YieldSpace"
IHookMetadata(hookAddress).specURI();    // points at hook.json
```

The permission bits are in the address itself, so a caller can also decode what the hook participates in with no call at all:

```ts
import {permissionsOf} from "@hookforge/sdk";
permissionsOf(address);
```

## Things that will bite you

- **Deterministic addresses are not deployments.** An address published before a deploy is where the hook *will* be. There is no code at it until the deploy runs.

More at https://yield-space.pages.dev.
