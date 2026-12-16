# Olympix submission: Bona Fide contracts

## 1. Summary

- **Project:** Bona Fide (`contracts/`: `BonaFideEscrow`, `CharityRouter`, `BountyWallet`, `BountyWalletFactory`)
- **Date:** 2026-12-01
- **Commit reviewed:** `ad7928cf3b15f9f9758ecb71dae6c917a32d5bde`; the fix and the tests are in the commit that adds
  this file, on branch `fix/escrow-zero-share-forfeit`
- **Review level:** max (Critical, High, Medium, Low and Informational), by two independent manual reviews, Slither
  and Foundry tests
- **Solidity compiler:** solc 0.8.30, EVM version cancun, optimizer on with 10,000 runs (`contracts/foundry.toml`).
  OpenZeppelin Contracts 5.7.0.
- **Result:** no Critical, High or Medium finding. 5 Low and 10 Informational findings from the review, and 9
  Slither results (1 Medium, 7 Low, 1 Informational by Slither's own rating), none of which is exploitable. 1
  finding is fixed; the rest are open, accepted or false positives, each with its reason.

### Reviewed files

| Path | SHA-256 before the review | SHA-256 after the fixes |
|---|---|---|
| `contracts/src/BonaFideEscrow.sol` | `a8fba653f21d0e32f8248ec4d6527f70a227eef6340e372f3e0a756f800f3e78` | `08a180301d9bcfb676eea2ac13128ff208d06619900af93f192a3eaf0b29cedd` |
| `contracts/src/BountyWallet.sol` | `cbee613435fcaebb02951f89ec4dd6d1d9d0c13e5d4e9c6b708d4b7d95021084` | `cbee613435fcaebb02951f89ec4dd6d1d9d0c13e5d4e9c6b708d4b7d95021084` (unchanged) |
| `contracts/src/BountyWalletFactory.sol` | `d91c9c86c573465eb3561ab97f4bd7cc5deacda3cd883a64eef12db4f2e00d4d` | `d91c9c86c573465eb3561ab97f4bd7cc5deacda3cd883a64eef12db4f2e00d4d` (unchanged) |
| `contracts/src/CharityRouter.sol` | `2bf5c0407e9c05f9b41487978ddd7a916be4efb09e846494ac9e34e8ab34ef3d` | `2bf5c0407e9c05f9b41487978ddd7a916be4efb09e846494ac9e34e8ab34ef3d` (unchanged) |
| `contracts/src/interfaces/IBountyWalletDeployer.sol` | `f9840fab38297855cc98cfda8e7dac4669f58eccbe48814cf954db1f59ba97b5` | `f9840fab38297855cc98cfda8e7dac4669f58eccbe48814cf954db1f59ba97b5` (unchanged) |
| `contracts/src/interfaces/ITokenMessengerV2.sol` | `5a3230ae470217cf5c5c425940e70881a102023d1e51bc9d63a6c3336a77407e` | `5a3230ae470217cf5c5c425940e70881a102023d1e51bc9d63a6c3336a77407e` (unchanged) |

Hashes are from `sha256sum`, run in `contracts/` before the first change and again after the last.

### Behavior changes the fixes made

1. **`BonaFideEscrow.forfeit` no longer calls `usdc.transfer(forfeitSink, 0)` when the forfeited share is zero**
   (F-06). A Forfeit with a share of zero (`forfeitBps = 0`, or an amount so small the share rounds to zero) now
   emits no zero-value USDC `Transfer` to the Forfeit sink, and it resolves even if the sink can't receive USDC.
   Every Forfeit with a share above zero behaves as before. The ABI, events and errors are unchanged.

That is the only change to production code: one line, `contracts/src/BonaFideEscrow.sol:200`.

### What the fix does not change

- **The contracts deployed on Arc are immutable and still run the pre-review code.** The fix reaches only a future
  deployment. `contracts/foundry.toml` says `src/` is kept as the source verified on Arc, so after this change
  `BonaFideEscrow.sol` no longer matches the verified source of the deployed escrow. You decide whether to keep
  the fix in `src/` (see section 4, item 0).

## 2. Findings

| ID | Severity | Source | Title | File and line | Status | Fix, or why it is open |
|---|---|---|---|---|---|---|
| F-01 | Low | review | Anyone can take a PR's or issue's Deposit key before its Contributor | `contracts/src/BonaFideEscrow.sol:155-174`, `225-239` | Open | Binding the Depositor to the Contributor needs a new parameter or signature, which changes the ABI and the design. |
| F-02 | Low | review | `flush` offers a CCTP fee of zero, so a Circle fee stalls it | `contracts/src/CharityRouter.sol:12`, `37-45` | Accepted risk | Documented in `contracts/README.md:149-151`: the USDC waits in the router until the fee is zero again. |
| F-03 | Informational | review | `flush` burns the whole balance, so a balance above CCTP's 10,000,000 USDC per-message limit can't be flushed | `contracts/src/CharityRouter.sol:38-44` | Accepted risk | Documented in `contracts/README.md:152-154`; reaching it takes 10,000,000 USDC sent to the router. |
| F-04 | Low | review | Anyone can flush dust, each flush a CCTP message that needs its own mint and vesting stream | `contracts/src/CharityRouter.sol:37-45` | Open | A minimum flush amount is a new rule and a new constant or constructor argument. |
| F-05 | Low | review | A Depositor who can't receive USDC blocks the Forfeit, the Refund and the key | `contracts/src/BonaFideEscrow.sol:184`, `200-201` | Accepted risk | Documented in `contracts/README.md:73`; a pull-payment design would change the guarantees. |
| F-06 | Low | review | A Forfeit with a share of zero still transfers 0 USDC to the Forfeit sink, so it needlessly depends on the sink | `contracts/src/BonaFideEscrow.sol:200` | Fixed | The transfer to the sink is skipped when the forfeited share is zero. |
| F-07 | Informational | review | A pending Binding never expires and can't be withdrawn, only replaced | `contracts/src/BonaFideEscrow.sol:133-153` | Open | An expiry or a cancel function is a new feature. |
| F-08 | Informational | review | `BountyWalletFactory` leaves `create`'s arguments in transient storage for the rest of the transaction | `contracts/src/BountyWalletFactory.sol:42-47`, `52-58` | Open | No impact found. Clearing them was tried and reverted: Slither then reports 5 `write-after-write` false positives that need triage in `contracts/slither.db.json`, a file this review may not change. |
| F-09 | Informational | review | Floating pragmas (`^0.8.24`, and `^0.8.28` in the factory) | `contracts/src/*.sol:2`, `contracts/src/interfaces/*.sol:2` | Open | Builds are pinned to 0.8.30 in `foundry.toml`. Pinning the pragma would stop other projects importing the contracts with another compiler, which the README invites. |
| F-10 | Informational | review | The escrow's constructor sets no upper bound on `bindingDelay` or `maxAmount` | `contracts/src/BonaFideEscrow.sol:124-125` | Open | A bound needs a new error and constant, which changes the ABI. Only a mistaken deployment is affected. |
| F-11 | Informational | review | A Maintainer or owner that is an EIP-7702-delegated EOA is checked only through ERC-1271 | `contracts/src/BonaFideEscrow.sol:193`, `contracts/src/BountyWallet.sol:187` | Open | OpenZeppelin 5.7.0's `SignatureChecker` behaviour. The README says so for Deposit authorizations only; the fix is a README sentence, outside this review's files. |
| F-12 | Informational | review | README guarantees 1 and 3 are worded more strongly than the code | `contracts/README.md:35-40` | Open | A wording fix in the README, outside this review's files. |
| F-13 | Informational | review | `BonaFideEscrow` and `CharityRouter` have no NatSpec | `contracts/src/BonaFideEscrow.sol:23-240`, `contracts/src/CharityRouter.sol:8-46` | Open | Adding comments shifts line numbers, which changes the ids of the Slither results triaged in `contracts/slither.db.json` and turns the `security` check red. Tried on the escrow and reverted. |
| F-14 | Informational | review | The Keeper can pay up to 2 × `periodLimit` within one `periodLength` across a period boundary | `contracts/src/BountyWallet.sol:158-172` | Accepted risk | Documented in `contracts/README.md:207-211`; a rolling window is a redesign. |
| F-15 | Low | review | A Deposit authorization names the amount only, so it can be used under a Binding changed after it was signed | `contracts/src/BonaFideEscrow.sol:160-174` | Open | Binding the signature to the Maintainer, share and Timeout needs a new parameter, which changes the ABI. |
| F-16 | Medium | Slither | `incorrect-equality`: `amount == 0` in `flush` | `contracts/src/CharityRouter.sol:39` | False positive | It only rejects an empty flush; no balance value can block a later flush. Already triaged in `slither.db.json`. |
| F-17 | Low | Slither | `timestamp`: `activateRepo` compares `block.timestamp` | `contracts/src/BonaFideEscrow.sol:146-153` | Accepted risk | The delay is at least an hour; seconds of drift don't matter. Already triaged. |
| F-18 | Low | Slither | `timestamp`: `refund` compares `block.timestamp` | `contracts/src/BonaFideEscrow.sol:176-185` | Accepted risk | The Timeout is 1 to 60 days. Already triaged. |
| F-19 | Low | Slither | `timestamp`: `forfeit` compares `block.timestamp` | `contracts/src/BonaFideEscrow.sol:187-202` | Accepted risk | The Timeout and the signature deadline tolerate seconds of drift. Already triaged. |
| F-20 | Low | Slither | `timestamp`: `_record` | `contracts/src/BonaFideEscrow.sol:225-239` | False positive | The flagged comparison is `repo.maintainer == address(0)`, which is not about time. Already triaged. |
| F-21 | Low | Slither | `timestamp`: `keeperPay` compares `block.timestamp` | `contracts/src/BountyWallet.sol:158-172` | Accepted risk | A period is at least an hour. Already triaged. |
| F-22 | Low | Slither | `timestamp`: `payWithSignature` compares `block.timestamp` | `contracts/src/BountyWallet.sol:177-189` | Accepted risk | A signature deadline tolerates seconds of drift. Already triaged. |
| F-23 | Low | Slither | `timestamp`: `keeperAllowance` compares `block.timestamp` | `contracts/src/BountyWallet.sol:232-235` | Accepted risk | A view of the same period check as F-21. Already triaged. |
| F-24 | Informational | Slither | `too-many-digits`: `keccak256(type(BountyWallet).creationCode)` | `contracts/src/BountyWalletFactory.sol:33` | False positive | There is no numeric literal on the line. Already triaged. |

Slither returned the same 9 results (F-16 to F-24), with the same ids, before and after the fix. With the repo's own
configuration and triage database it reports 0 results after the fix.

## 3. Tests

**Command, run in `contracts/` after the fix:**

```shell
forge test
```

**Result:** 235 passed, 0 failed, 0 skipped, in 14 suites, with forge 1.2.3. Before the review the same command gave
224 passed, 0 failed: the review added 11 tests and changed none. forge 1.8.5, which CI pins, counts each of the
three invariant suites as one test, so there the same run reports 219 tests.

**Test files run:** `test/BonaFideEscrow.t.sol`, `test/BonaFideEscrow.fuzz.t.sol`, `test/BountyWallet.t.sol`,
`test/BountyWallet.fuzz.t.sol`, `test/BountyWalletFactory.t.sol`, `test/CharityRouter.t.sol`,
`test/CharityRouter.fuzz.t.sol`, `test/Deploy.t.sol`, `test/DeployBountyWalletFactory.t.sol`, `test/MockUSDC.t.sol`,
`test/invariant/BonaFideEscrow.invariant.t.sol`, `test/invariant/BountyWallet.invariant.t.sol` and
`test/invariant/CharityRouter.invariant.t.sol`. Fuzz tests ran 1,000 runs each and invariants 1,500 runs × 100
calls.

**Tests added by this review, and the findings they cover:**

| Finding | Test | File | What it shows |
|---|---|---|---|
| F-01 | `test_F01_anyoneCanTakeAKeyBeforeItsContributor` | `test/BonaFideEscrow.t.sol` | The open behaviour: a squatter's Deposit blocks the Contributor's, and the squatter retakes the key after a Keeper Refund. |
| F-02 | `test_F02_aFlushTheMessengerRefusesLeavesTheBalanceWaiting` | `test/CharityRouter.t.sol` | A refused flush leaves the balance and no allowance; a later flush works. |
| F-04 | `test_F04_anyoneCanFlushDustAsItsOwnMessage` | `test/CharityRouter.t.sol` | The open behaviour: three flushes of 1 base unit make three CCTP messages. |
| F-05 | `test_F05_aDepositorWhoCannotReceiveBlocksForfeitAndRefund` | `test/BonaFideEscrow.t.sol` | The accepted behaviour: both resolutions revert and the Deposit stays active. |
| F-06 | `test_F06_zeroShareForfeitDoesNotNeedTheSink` | `test/BonaFideEscrow.t.sol` | The fix. Fails on the original contract with `Blacklistable`, passes on the fixed one. |
| F-06 | `test_F06_nonZeroShareStillGoesToTheSink` | `test/BonaFideEscrow.t.sol` | A share above zero is still transferred to the sink, exactly once. |
| F-07 | `test_F07_aPendingBindingCanBeActivatedYearsLater` | `test/BonaFideEscrow.t.sol` | The open behaviour: a Binding proposed once is activated ten years later. |
| F-08 | `test_F08_parametersOutliveCreateWithinTheTransaction` | `test/BountyWalletFactory.t.sol` | The open behaviour: `parameters()` still returns `create`'s arguments later in the same transaction. A helper contract makes both calls, because forge 1.8.5 clears transient storage between a test's own calls. |
| F-08 | `test_F08_twoCreatesInOneTransactionEachGetTheirOwnParameters` | `test/BountyWalletFactory.t.sol` | Why it has no impact: the leftover values never reach another wallet. |
| F-10 | `test_F10_aHugeBindingDelayLeavesAnEscrowThatCannotBindARepo` | `test/BonaFideEscrow.t.sol` | The open behaviour: with `bindingDelay = type(uint64).max` every proposal overflows. |
| F-15 | `test_F15_anAuthorizationSignedUnderOneBindingDepositsUnderTheNext` | `test/BonaFideEscrow.t.sol` | The open behaviour: an authorization signed under a 0% share makes a Deposit under a 50% share. |

F-03, F-09, F-11, F-12, F-13 and F-14 have no new test: they are a 10,000,000 USDC limit in Circle's contract that
the mock doesn't model, compiler pragmas, documentation, and a limit the existing suite and README already describe.
F-16 to F-24 are static-analysis results with no test.

**Red and green for the fix (F-06),** from `forge test --match-test "test_F"`:

```text
original contracts:
[FAIL: Blacklistable] test_F06_zeroShareForfeitDoesNotNeedTheSink() (gas: 296710)
fixed contract:
[PASS] test_F06_zeroShareForfeitDoesNotNeedTheSink() (gas: 241510)
Ran 3 test suites in 309.31ms (38.61ms CPU time): 11 tests passed, 0 failed, 0 skipped (11 total tests)
```

**Not run:** `npm run check`, `forge fmt --check` and `forge lint` with the pinned Foundry v1.8.5 (this machine has
forge 1.2.3-stable), and the TypeScript suites (`vitest` isn't installed here; `npm ci` wasn't run). The fix changes
one function body, so the ABI in `sdk/src/abi.ts` should be unaffected, but `sdk/test/abi.test.ts` wasn't run to
confirm it.

## 4. Open items

0. **Whether the fix stays in `contracts/src`.** Not a finding, but the first decision. The deployed escrow can't
   change, and `foundry.toml` keeps `src/` as the source verified on Arc. Keeping F-06 means `src/` describes the
   next deployment and no longer matches the deployed escrow byte for byte; reverting it
   (`git checkout contracts/src/BonaFideEscrow.sol`) restores the match, and `test_F06_zeroShareForfeitDoesNotNeedTheSink`
   then fails. Decide which of the two Olympix should audit.

1. **F-01, Low, Open: taking a Deposit key first.** Anyone can make the Deposit for any PR or issue number of an
   active repo, including by front-running the Contributor's own transaction or before the PR exists. The
   Contributor's Deposit then reverts. The squatter loses nothing: they get their USDC back, and can take the key
   again right after a Keeper Refund, for gas. Money is never at risk; the risk is that a Contributor is kept from
   depositing, and the App counts a stranger's Deposit as theirs. The App does not compare the Depositor with the
   PR's author today. Decide: accept it (a stranger's Deposit also lets a sponsor pay for someone), handle it in the
   App, or bind the Depositor in the next deployment.

2. **F-02, Low, Accepted risk: a CCTP fee stalls the router.** If Circle sets a fee for Standard Transfers from Arc,
   every flush reverts and forfeited USDC waits in the router, which has no other way out. Nothing is lost while the
   fee can return to zero; if it never does, the balance is stuck for good. Decide whether "waits" is still
   acceptable, or the next router should take a bounded fee.

3. **F-03, Informational, Accepted risk: the 10,000,000 USDC per-message limit.** A balance above it can't be
   flushed, because `flush` always burns everything. Someone would have to send the router more than 10,000,000
   USDC to cause it. Nothing to decide unless the next router gets an amount argument.

4. **F-04, Low, Open: dust flushes.** Anyone can flush after every Forfeit, or after sending 1 base unit, for gas.
   Each flush needs its own mint on Base and its own 365-day stream on Protocol Guild's vest, so the cost falls on
   whoever relays the mints. No funds are lost. Decide whether the next router needs a minimum flush amount.

5. **F-05, Low, Accepted risk: a blocklisted Depositor.** If Circle blocklists a Depositor, neither a Forfeit nor a
   Refund can execute, the USDC stays in the escrow, and that PR or issue can take no new Deposit until Circle
   unblocks them. Nobody else's funds are affected. Nothing to decide unless you want pull payments in the next
   deployment.

6. **F-07, Informational, Open: pending Bindings don't expire.** A proposal the Keeper made by mistake, or one made
   with a stolen Keeper key, can be activated by anyone at any later time unless the Keeper replaces it with
   another valid proposal. Decide whether the next escrow needs an expiry or a cancel.

7. **F-08, Informational, Open: leftover transient parameters.** `parameters()` returns the last `create`'s
   arguments until the transaction ends. Nothing reads them but a wallet's constructor, and each `create`
   overwrites them first, so no wallet can get another's values. The fix is five lines that zero them. Decide
   whether to take it together with five new triage entries in `contracts/slither.db.json`.

8. **F-09, Informational, Open: floating pragmas.** Someone who builds the contracts with another 0.8.x compiler
   gets other bytecode, with whatever bugs that compiler has. Your own builds are pinned. Decide whether to pin
   `pragma solidity 0.8.30` and give up imports under other compilers.

9. **F-10, Informational, Open: no upper bounds in the constructor.** A deployment with a mistaken, very large
   `bindingDelay` yields an escrow that can never bind a repo, and the mistake can't be corrected. The deploy script
   defaults to one day. Decide whether the next escrow should reject a delay above some maximum.

10. **F-11, Informational, Open: EIP-7702 Maintainers and owners.** A Maintainer whose EOA delegates to code without
    ERC-1271 can't sign a Forfeit, and such an owner can't sign a Payout, though `ownerPay` and `withdraw` still
    work. Decide whether to add the sentence to the README's assumptions.

11. **F-12, Informational, Open: README wording.** Guarantee 1 says USDC never goes to the Keeper, but the Keeper
    can make a Deposit and be refunded its own USDC. Guarantee 3 says the balance equals the sum of active Deposits,
    but USDC sent directly makes it greater. After F-06, "if Circle blocklists the forfeit sink, forfeits revert"
    (`README.md:74`) also needs "with a share above zero". Decide whether I should edit the README.

12. **F-13, Informational, Open: no NatSpec on the escrow and the router.** Auditors and integrators read the
    README instead. Decide whether to add it together with re-triaging the Slither ids it shifts.

13. **F-14, Informational, Accepted risk: 2 × `periodLimit` at a period boundary.** A compromised Keeper could pay
    posted Bounties worth up to twice the period limit in a short time, to payees it chooses. Nothing to decide
    unless you want a rolling window.

14. **F-15, Low, Open: an authorization isn't tied to the Binding's terms.** A Contributor signs for an amount.
    If the repo's Binding changes before the signature is submitted and keeps the amount, the Deposit is made
    under the new Maintainer, forfeit share (up to 50%) and Timeout (up to 60 days). A change is public for
    `bindingDelay` first, and a short `validBefore` limits the window. Decide: accept it and tell signers to keep
    `validBefore` under the binding delay, or bind the terms in the next deployment.

15. **F-16 to F-24, Slither.** F-16, F-20 and F-24 are false positives and F-17, F-18, F-19, F-21, F-22 and F-23 are
    accepted: the contracts compare `block.timestamp` with delays of an hour or more by design. All nine already
    have a reason and a review date in `contracts/slither.db.json`. Nothing to decide.

## 5. Audit Provenance

| Pass | Reviewer | Scope and inputs | What was run | Result | Not verified |
|---|---|---|---|---|---|
| 1. Manual review | Claude Fable 5.2 (`claude-fable-5-2`) in Claude Code, the session's main agent | All six files under `contracts/src` at commit `ad7928c`, `contracts/README.md`, `CONTEXT.md`, `foundry.toml`, the test fixtures and mocks | Line-by-line read; `sha256sum` of the six files before any change | F-01 to F-15 together with pass 2 | Circle's USDC and CCTP sources and the bytecode deployed on Arc were not read. That `src/` at `ad7928c` equals the source verified on Sourcify was taken from `foundry.toml`, not checked. |
| 2. Independent manual review | A separate Claude Sonnet agent (general-purpose sub-agent, read-only), given the code and the README but none of pass 1's findings | The same six files, `contracts/README.md`, `foundry.toml`, OpenZeppelin 5.7.0's `SignatureChecker` | Its own statement: "I ran only read-only shell commands (`wc`, `cat`, `grep`, `sed`) and wrote no files. I did not run `forge test`, `forge build`, slither or any fuzzing." | No Critical or High. It reported F-01, F-04, F-05, F-07, F-08, F-09, F-11, F-12, and the submission-time effect in F-15's area; all were merged into the table above | Its own statement: "I did not read CONTEXT.md, the tests, the deployed bytecode on Arc, or Circle's USDC and CCTP sources. USDC and CCTP behaviour (zero-value transfers, `receiveWithAuthorization` caller restriction, `maxFee < amount`) comes from my knowledge of those contracts, not from reading them here. I did not verify that Arc supports cancun, though the factory is already deployed there. I did not check the App's off-chain treatment of squatted Deposits." |
| 3. Slither, before the fix | slither-analyzer 0.11.6, installed from `contracts/slither/requirements.txt` with `--require-hashes --no-deps --only-binary :all:`, Python 3.13.13 (arm64), solc 0.8.30 | `contracts/src`, with `--filter-paths "lib/\|test/\|script/"` and an empty triage database | `slither contracts --filter-paths "lib/\|test/\|script/" --triage-database <empty> --json <file>` | 9 results: F-16 to F-24 (31 contracts, 102 detectors) | — |
| 4. Fix and tests | Claude Fable 5.2, main agent | `contracts/src/BonaFideEscrow.sol:200`; 11 new tests in three existing test files | `forge test --match-test "test_F"` against the original and the fixed contracts; `forge test` | Original: 9 passed, 2 failed (F-06, and a test of the F-08 fix that was later reverted and replaced). Final state: 11 passed. Full suite: 235 passed, 0 failed (224 before the review) | Run with forge 1.2.3-stable, not the v1.8.5 CI pins. `npm run check`, `forge fmt --check`, `forge lint` and the TypeScript suites were not run. |
| 5. Slither, after the fix | As pass 3 | `contracts/src` after the fix | The pass 3 command, and `slither contracts --config-file contracts/slither.config.json` with the repo's triage database | The same 9 results with the same ids; 0 results with the repo's triage database | — |
| 6. Re-review of the fix | Claude Fable 5.2, main agent | The one-line diff of `BonaFideEscrow.sol` | Read of the diff and of `forfeit` end to end | No new finding: status is set and the event emitted before either transfer, the function is `nonReentrant`, and the Depositor's share is unchanged | The fix was not reviewed by a second, independent reviewer. |

Nothing was deployed or broadcast. No file outside `contracts/src`, `contracts/test` and this document was changed.
