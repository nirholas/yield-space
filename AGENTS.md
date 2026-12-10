# AGENTS.md

Operating notes for AI coding agents (Claude Code, Codex, Cursor, Copilot and others) working in this repository. Everything here is derived from the files actually in the tree, so trust it over guesses, and update it when the facts change.

## What this repository is

YieldSpace is a Uniswap v4 hook that swaps a pool's curve for the Yield protocol's x^(1-t) + y^(1-t) = k, so a pool of a zero-coupon claim and its underlying quotes an interest rate and converges to par at maturity. Maturity, fee and share token fixed at deployment; one hook, one pool; no owner. Unaudited.

- Homepage: https://yield-space.pages.dev
- Source: https://github.com/nirholas/yield-space
- Primary language: Solidity
- License: Apache License 2.0 (see the LICENSE file)

## Repository layout

- `src/hooks/YieldSpaceHook.sol`: the hook. Extends `src/base/ForgeCurveHook.sol` (share token, reserves) which extends OpenZeppelin's `BaseCustomCurve`.
- `src/libraries/Chains.sol`: PoolManager addresses. `src/interfaces/IHookMetadata.sol`: the on-chain identity interface.
- `src/demo/`: a router and a token used only by the demo page and `script/DeployLocal.s.sol`.
- `test/YieldSpaceHook.t.sol`, `test/DeployScript.t.sol`: the Foundry suites (21 tests). `test/utils/ForgeTest.sol` is the shared harness.
- `script/Deploy.s.sol`: mines the CREATE2 salt and deploys; reads its constructor arguments from the environment (`.env.example`).
- `hook.json`: the manifest `specURI()` points at. `web/`: the static site (`web/src/`, `node web/build.mjs` writes the gitignored `web/dist/`). `docs/`: deploying and integrating notes.
- `lib/`: git submodules (`git clone --recurse-submodules`). Do not edit them.

## Setup

```bash
git clone --recurse-submodules https://github.com/nirholas/yield-space
cd yield-space
```

There is no npm install step. `package.json` only has script wrappers.

## Commands

| Task | Command |
|---|---|
| build contracts | `forge build` |
| test | `forge test` (tests here ran on Foundry 1.10.1, Solidity 0.8.26, EVM `cancun`) |
| build the site | `node web/build.mjs` |
| dry-run deploy | `forge script script/Deploy.s.sol --rpc-url $RPC_URL` (needs `MATURITY`, `SWAP_FEE_BPS`, `SHARE_NAME`, `SHARE_SYMBOL`) |

## Rules specific to this repo

- The maturity, fee and share token are constructor arguments: changing the constructor means changing `script/Deploy.s.sol`, `.env.example` and `test/DeployScript.t.sol` together.
- The hook's flags are `beforeInitialize | beforeAddLiquidity | beforeRemoveLiquidity | beforeSwap | beforeSwapReturnsDelta` (mask `0x2a88`). Tests, the deploy script and the README must agree.
- The time left is capped at `MAX_TIME` (364 days). Keep `hook.json`, the NatSpec and the README in step with it.
- Never write "deployed" or "production": `hook.json` lists no deployments and the hook is unaudited.

Run `forge test` before you consider a change finished. If a command fails on code you did not touch, say so in your report instead of silently skipping it.

## Conventions

- `.env` files are gitignored; never commit credentials, and read configuration from environment variables.
- Read the surrounding code before adding to it, and match its naming, file organisation and error-handling style.
- Keep `README.md` accurate: if a change alters behaviour, commands or configuration, update the docs in the same commit.
- Do not leave TODO comments, stub functions, placeholder data or commented-out code behind. Finish what you start or leave it out.
- Small, focused commits with a subject line that describes the change, not the act of committing.

## Where to raise things

- Bugs and feature requests: https://github.com/nirholas/yield-space/issues
- Questions and ideas: https://github.com/nirholas/yield-space/discussions
- Security issues: report privately at https://github.com/nirholas/yield-space/security/advisories/new, never in a public issue.
