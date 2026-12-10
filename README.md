# YieldSpace

YieldSpace is a Uniswap v4 hook that replaces a pool's swap curve with the Yield protocol's `x^(1 - t) + y^(1 - t) = k`, where `t` is the time left to maturity as a fraction of a year, so a pool of a zero-coupon claim and its underlying quotes an interest rate and drifts to par on its own as maturity arrives. The maturity, swap fee and share token are fixed at deployment, one hook serves one pool, and it has no owner. Unaudited.

- **Site:** https://yield-space.pages.dev
- **Catalogue:** https://hookforge.pages.dev
- **Contract:** [`src/hooks/YieldSpaceHook.sol`](src/hooks/YieldSpaceHook.sol)
- **Licence:** Apache-2.0

## What it does

| | |
| --- | --- |
| Curve | `x^a + y^a = k` with `a = 1 - t`, `t = timeToMaturity / 365 days`. `t` is capped at 364 days, so `a` runs from about `0.003` far out up to `1` at maturity. |
| Callbacks | `beforeInitialize`, `beforeAddLiquidity`, `beforeRemoveLiquidity`, `beforeSwap`, `beforeSwapReturnsDelta` (5 of 14). Mask `0x2a88`. |
| Fee | One static fee, `swapFeeBps`, fixed at deployment. It stays in the reserves for providers; the hook keeps nothing for itself. |
| Where the funds sit | In the hook, as ERC-6909 claims on the `PoolManager`. Providers hold an ERC-20 share token and burn it to withdraw pro rata. |
| Pools served | Exactly one. The first pool that initializes with the hook binds it. |
| Rate | `impliedRate()` returns the annualised yield the pool is quoting, in 18 decimals (`0.05e18` is 5%). |
| Admin | None. No owner, pause, upgrade path or parameter setter in the contract. |

## How it works

A zero-coupon claim is worth less than the thing it pays out, by the interest between now and maturity, and that discount shrinks to nothing as maturity arrives. A constant-product curve does not know that. It prices the claim as a permanently distinct asset, so the pool's convergence to par is something arbitrageurs have to impose on it trade by trade, and the liquidity provider pays for each of those trades.

YieldSpace (the Yield protocol's 2019 curve) holds `x^(1 - t) + y^(1 - t) = k`, where `x` and `y` are the hook's reserves and `t` is the time to maturity as a fraction of a year. Far from maturity `t` is large, the exponent is small and the curve is steep: a big discount, and the pool quotes a rate. As maturity approaches `t` goes to zero, the exponent goes to one and the invariant becomes `x + y = k`, a pool that trades one for one. Holding the reserves still and letting time pass is enough to move the price towards par; a test pins that, and another pins that at maturity a 1 unit swap returns 1 unit before the fee.

The exponent is `exponent()` in 18 decimals. The time left is capped at `MAX_TIME`, 364 days, because at a full year the exponent would reach zero and `x^0 + y^0` is constant: the curve would stop being a market. A claim maturing later than 364 days out is therefore priced as if it matured in 364 days until it comes inside that window.

`impliedRate()` reads the marginal price of currency1 in currency0 on the curve, `(x / y)^t`, and annualises the discount simply: `(1 / price - 1) * (365 days / timeLeft)`. A claim at 0.95 with three months to run quotes about 21%. It returns zero at or after maturity, at or above par, and on an empty pool.

The fee is charged on the unspecified side of the swap: it trims what the trader receives on an exact-input swap and is added to what the trader pays on an exact-output swap (rounded up). It joins the reserves. `quote`, `quoteGross` and `quoteFee` return the numbers a swap will settle at, and a swap pays exactly the quote. Every power the curve takes is widened by `MAX_POW_RELATIVE_ERROR` (one part in 10^14) in the direction that favours the pool, because the power function is an approximation whose error at real reserves is thousands of wei: a trade too small to clear that margin pays out nothing, so a single wei cannot buy the approximation error and a same-block round trip never pays the trader.

The hook replaces the swap in `beforeSwap`: it takes the whole specified amount, settles the quoted amount and returns a delta, so v4's own swap step has nothing left to price and the pool key's `fee` field is never charged (a test uses a key that advertises 0.30% and still pays the hook's quote). Liquidity does not use ticks. Providers call `addLiquidity` and `removeLiquidity` on the hook itself (the `PoolManager` path reverts with `LiquidityOnlyViaHook`), the first deposit mints the geometric mean of what it supplied (1000 shares locked in the hook for good), and later deposits are trimmed to the reserve ratio, with the amounts taken rounded up so rounding never moves value from the providers already in to the one joining. Shares go to the account that called `addLiquidity`, so a router depositing for someone else receives them.

## Prior art

The curve is the Yield protocol's YieldSpace (Niemerg, Robinson, Livnev, 2019), and Notional and Pendle ship relatives of it. All of them are their own AMMs. Bringing it to v4 as a custom curve, so a fixed-rate market is an ordinary pool that every v4 router, indexer and position manager already understands, is the contribution here; the maths is deliberately theirs.

## Where it does not help

The pool has no idea whether the claim is honoured. It converges to par because the clock says so, and if the issuer defaults the curve keeps confidently quoting par on a worthless asset. That risk belongs to whoever chose the pair. A claim more than 364 days from maturity is priced as if it were 364 days out, so its rate is not meaningful until it comes inside that window.

## Using it

The maturity, fee and share token are constructor arguments, fixed for the life of the hook. Deploy one hook per pool, then initialize the pool with the hook's address in the key.

```solidity
// Matures in 180 days, 0.10% fee, ERC-20 share token "YieldSpace LP".
YieldSpaceHook hook = new YieldSpaceHook{salt: salt}(
    poolManager, block.timestamp + 180 days, 10, "YieldSpace LP", "YS-LP"
);

poolManager.initialize(key, startingSqrtPriceX96); // key.hooks = IHooks(address(hook))

// Liquidity goes through the hook, not the PoolManager.
hook.addLiquidity(
    BaseCustomAccounting.AddLiquidityParams({
        amount0Desired: 100e18,
        amount1Desired: 100e18,
        amount0Min: 0,
        amount1Min: 0,
        deadline: block.timestamp + 1,
        tickLower: 0,
        tickUpper: 0,
        userInputSalt: bytes32(0)
    })
);

uint256 rate = hook.impliedRate(); // 18 decimals, 0.05e18 is 5%
```

On a live chain the hook address must carry the flag bits, so `script/Deploy.s.sol` mines a CREATE2 salt and reads the constructor arguments from the environment (see Deploy below). Swaps then go through any v4 router; read `hook.quote(zeroForOne, exactInput, amount)` first.

### Parameters

| Parameter | Unit | Limits |
| --- | --- | --- |
| `maturity` | Unix timestamp in seconds when the claim matures. | Must be after the deploy block's timestamp, else `MaturityInThePast()`. Priced for up to 364 days of time left (see above). |
| `swapFeeBps` | Basis points of the curve's quoted amount. | Below 10000, else `InvalidFee()`. Nothing else bounds it, so a deployer can set a fee of 99.99%. |
| `shareName`, `shareSymbol` | Name and symbol of the ERC-20 liquidity share token. | Any strings. |

The `sqrtPriceX96` passed to `initialize` is not read by the curve. The hook's price is its reserve ratio, and a pool with no liquidity cannot be quoted (`NoLiquidity()`).

The curve is symmetric in `x` and `y`, so the hook cannot tell which token is the claim. `impliedRate()` assumes currency1 is the claim and currency0 the underlying; v4 sorts currencies by address, so pick a pair whose addresses sort that way or read the rate as inverted.

## What it does not do

- It does not issue, redeem or check the claim. Both sides are ordinary ERC-20 tokens, and at maturity the pool just trades one for one (less the fee); redeeming the claim is the claim issuer's business.
- It does not serve more than one pool. A second `initialize` with the same hook reverts (`AlreadyInitialized`), so deploy one hook per pool.
- It does not use ticks or ranges. There is no concentrated liquidity: the curve covers the whole price range.
- It does not close at maturity. The pool keeps trading as a constant-sum pool and providers can withdraw at any time.
- It does not let the maturity or fee change after deployment, and has no owner to change anything.
- It does not take a fee for itself. The only fee is `swapFeeBps`, and it stays in the reserves.
- It does not credit anyone but the caller of `addLiquidity`. Shares are minted to `msg.sender`.

## What it reverts with

| Error | Meaning |
| --- | --- |
| `AlreadyInitialized()` | Hook was already initialized. |
| `AmountTooSmall()` | A deposit was too small to mint any shares, or a withdrawal too small to return anything. |
| `ERC20InsufficientAllowance(address,uint256,uint256)` | Indicates a failure with the `spender`’s `allowance`. Used in transfers. |
| `ERC20InsufficientBalance(address,uint256,uint256)` | Indicates an error related to the current `balance` of a `sender`. Used in transfers. |
| `ERC20InvalidApprover(address)` | Indicates a failure with the `approver` of a token to be approved. Used in approvals. |
| `ERC20InvalidReceiver(address)` | Indicates a failure with the token `receiver`. Used in transfers. |
| `ERC20InvalidSender(address)` | Indicates a failure with the token `sender`. Used in transfers. |
| `ERC20InvalidSpender(address)` | Indicates a failure with the `spender` to be approved. Used in approvals. |
| `ExpiredPastDeadline()` | A liquidity modification order was attempted to be executed after the deadline. |
| `InsufficientInitialLiquidity()` | The first deposit must exceed the permanently locked minimum. |
| `InsufficientReserves()` | The curve cannot fill this swap without emptying the side being bought. |
| `InvalidFee()` | The fee must be below 100%. |
| `InvalidNativePayer(address)` | The native currency was settled on behalf of a `payer` other than the contract paying it. |
| `InvalidNativeValue()` | Native currency was not sent with the correct amount. |
| `LiquidityOnlyViaHook()` | Liquidity was attempted to be added or removed via the `PoolManager` instead of the hook. |
| `MaturityInThePast()` | The maturity must be in the future when the pool is created. |
| `NoLiquidity()` | A quote was requested against an empty pool. |
| `PoolNotInitialized()` | Pool was not initialized. |
| `SafeERC20FailedOperation(address)` | An operation with an ERC-20 token failed. |
| `TooMuchSlippage()` | Principal delta of liquidity modification resulted in too much slippage. |

## The callbacks it claims

Uniswap v4 reads a hook's permissions from the low fourteen bits of its own address, which is why deploying one means mining a CREATE2 salt. This hook claims 5 of the fourteen:

- `beforeInitialize`
- `beforeAddLiquidity`
- `beforeRemoveLiquidity`
- `beforeSwap`
- `beforeSwapReturnsDelta`

Mask: `0x2a88`, so every deployment of this hook has an address ending in those bits.

## It says what it is, on-chain

Every hook in this family implements `IHookMetadata`: four view functions that let an indexer, a wallet, a router or an agent identify a hook from its address alone, with no registry in the loop.

```bash
cast call $HOOK "hookName()(string)"    # YieldSpace
cast call $HOOK "hookVersion()(string)" # 1.0.0
cast call $HOOK "specURI()(string)"     # the machine-readable manifest
cast call $HOOK "hookTags()(string[])"  # curve, custom-curve, fixed-rate, maturity, rates
```

The manifest this repository ships as [`hook.json`](hook.json) is what `specURI()` points at.

## Build and test

```bash
git clone --recurse-submodules https://github.com/nirholas/yield-space
cd yield-space
forge build
forge test
```

Foundry (the tests here run on 1.10.1), Solidity 0.8.26, EVM version `cancun` (Uniswap v4 requires transient storage).

## Deploy

```bash
# Dry run: mines the salt and prints the address without sending anything.
forge script script/Deploy.s.sol --rpc-url $RPC_URL

# For real.
forge script script/Deploy.s.sol --rpc-url $RPC_URL --broadcast --verify
```

Needs `PRIVATE_KEY`, `MATURITY`, `SWAP_FEE_BPS`, `SHARE_NAME` and `SHARE_SYMBOL` in the environment (copy `.env.example`) and a funded deployer on the target chain. See [`docs/deploying.md`](docs/deploying.md).

## Status

**Unaudited.** It extends OpenZeppelin's `BaseCustomCurve` hook base and is tested against a real `PoolManager` (21 Foundry tests, two of them fuzzed). No third party has reviewed it. Read "where it does not help" above before putting money behind it. Not affiliated with Uniswap Labs.

## FAQ

### What is YieldSpace and how is it different from a normal Uniswap pool?

A normal pool is constant-product (`x * y = k`) inside ranges, which prices the two tokens as permanently distinct assets. YieldSpace holds `x^(1 - t) + y^(1 - t) = k`, where `t` is the time left to maturity as a fraction of a year, so the price of the claim in the underlying rises to par as the date nears without anyone arbitraging it there.

### What is the implied rate and how do I read it?

`impliedRate()` is the simple annualised yield the pool is quoting, in 18 decimals: `0.05e18` is 5%. It is `(1 / price - 1) * (365 days / timeLeft)` where `price` is the marginal price of currency1 in currency0. It is zero on a balanced pool (the claim is at par), at or above par, at or after maturity, and on an empty pool.

### What happens at maturity?

The exponent reaches 1, the invariant becomes `x + y = k`, and the pool trades one for one less the swap fee. It does not close: swaps and withdrawals keep working, and `impliedRate()` returns zero.

### What if my claim matures more than a year from now?

The time left is capped at 364 days (`MAX_TIME`), so the pool prices a longer-dated claim as if it matured in 364 days and its rate is not meaningful until it comes inside that window. An earlier version of this hook returned an exponent of 1 wei for anything a year or more out, which made a balanced 100/100 pool pay out about 84 units for 1 in. That is fixed and pinned by tests.

### Which token is the claim?

The hook cannot tell: the curve is symmetric in the two reserves. `impliedRate()` assumes currency1 (the higher address) is the claim and currency0 is the underlying.

### Can one deployment serve several pools?

No. The hook binds to the first pool that initializes with it and refuses a second one. Deploy one hook per pool, each with its own maturity, fee and share token.

### How do I add or remove liquidity?

Call `addLiquidity` and `removeLiquidity` on the hook, not on the `PoolManager` (that path reverts with `LiquidityOnlyViaHook`). You receive ERC-20 shares at `msg.sender`, burn them to withdraw both tokens pro rata, and the first deposit locks 1000 shares in the hook permanently. `tickLower` and `tickUpper` are ignored.

### Who gets the swap fee?

Liquidity providers. The fee stays in the hook's reserves, so each share is worth more after a swap. The hook has no fee recipient and no owner, and the fee field on the pool key is never charged.

### Is it audited or deployed, and how do I deploy it?

It is unaudited, and nothing in this repository is a deployment: `hook.json` lists no deployed addresses. Set `MATURITY` (a Unix timestamp in the future), `SWAP_FEE_BPS`, `SHARE_NAME` and `SHARE_SYMBOL` (see `.env.example`) plus `PRIVATE_KEY` and `RPC_URL`, then run `forge script script/Deploy.s.sol --rpc-url $RPC_URL` for a dry run and add `--broadcast --verify` to send it. `test/DeployScript.t.sol` proves the script's arguments are the ones the hook constructor accepts.

<!-- three.ws:growth -->
## More from the same author

- [All repositories by nirholas](https://github.com/nirholas/nirholas#readme): the full catalog, grouped by topic
- [three.ws](https://three.ws): the platform for 3D AI agents with Solana wallets, a skill marketplace and x402 payments
- Questions or ideas: [open an issue](https://github.com/nirholas/yield-space/issues) or [start a discussion](https://github.com/nirholas/yield-space/discussions)

<!-- /three.ws:growth -->

<!-- nirholas:watermark -->

---

<p align="center">
  Built by <a href="https://github.com/nirholas"><b>nirholas</b></a> · <a href="https://x.com/nichxbt">@nichxbt</a> · <a href="https://github.com/nirholas">github.com/nirholas</a>
</p>

<!-- /nirholas:watermark -->
