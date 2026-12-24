# Emergency Spells v2: Contract, Keeper, and Integration Proposal

## Status

This document is an open proposal for discussion with TechOps and the wider Sky community. It does not record an approved design, an implementation commitment, or confirmation of current Chief Keeper behavior. The proposal may be adopted, rejected, or deferred.

This proposal accompanies the work in draft [Emergency Spells v2 pull request #33](https://github.com/sky-ecosystem/dss-emergency-spells/pull/33). Its purpose is to collect the feedback needed to finalize the contract behavior, integration-testing approach, and keeper semantics for DSS Emergency Spells v2.

Within this document, normative language describes constraints that would apply if the candidate approach were adopted. It does not require adoption.

## Proposed Contract and Keeper Semantics

We recommend preserving `done()` in the regular-spell compatibility ABI as a public constant that always returns `false`:

```solidity
bool public constant override done = false;
```

Solidity generates the compatible `done()` getter automatically. Under this proposal, `done()` would serve as a compatibility value rather than a completion predicate. Concrete leaves, registry-global spells, and batches would inherit the base constant instead of implementing their own completion logic.

V1 and draft V2 descriptions currently begin with the same `Emergency Spell |` prefix. A V2-specific prefix would allow the keeper to distinguish V2 Emergency Spells from existing V1 spells without changing the routing of V1 spells. The distinction would also make the version easier to recognize when elected addresses, logs, and deployment records are reviewed.

We recommend using the following exact, case-sensitive V2 prefix:

```text
Emergency Spell V2 |
```

Only the leading classifier would be changed. The action-specific remainder of each description would be preserved. For example:

```text
Current:  Emergency Spell | Line Wipe: ETH-A
Proposed: Emergency Spell V2 | Line Wipe: ETH-A
```

Adoption would depend on agreement about the contract semantics, confirmation of current keeper behavior, and a verified operational path for any required TechOps-owned changes.

## Rationale

For regular Sky spells, `done() == true` indicates that the spell is no longer executable. Emergency Spells follow a different lifecycle. The same reviewed spell may need to be executed again after an intervening Chief `hat` and later reelection. Returning `true` merely because the intended state currently holds would conflate current protocol state with availability for future emergency execution.

A state-derived `done()` result would also not provide durable operational evidence. It could not reliably summarize:

- a later state regression
- entries added to a live registry after an earlier execution
- partial execution through one or more registry ranges
- the state of a batch whose leaves protect different subjects
- whether the expected transaction, events, and post-state were observed during an incident

Operational verification would instead rely on transaction status, action-specific events, direct protocol-state reads, and action-specific checks. Registry-global execution-time postconditions would remain execution invariants. They would neither be replaced by nor serve as a replacement for a generic completion query.

The proposed design would also reduce contract complexity. A single inherited constant would remove action-specific completion logic, completion aggregation, and dependencies used only by those queries. This would reduce the number of assumptions that could become stale or be implemented incorrectly in an Emergency Spell. The simplification would remain dependent on action repeatability and direct verification of the expected end-state.

## Contract Compatibility and Inventory

### Base compatibility behavior

`EmergencySpellV2` would provide the only definition of `done`:

```solidity
bool public constant override done = false;
```

The compiler-generated getter would preserve the regular-spell interface, including the `done()` selector, zero-argument calldata shape, `bool` return type, and `view` mutability. Because the constant would be embedded in the bytecode, the getter would not read contract storage. The proposed change would therefore not introduce a `view`-to-`pure` ABI mutation.

Removing the concrete completion predicates would not weaken the existing execution-time invariants. Constructor validation, Chief and Mom authorization behavior, constrained action calls, range validation, atomic rollback within each transaction, batch leaf ordering, batch `delegatecall` identity, and registry-global postconditions would remain in place.

The agreed V2-specific description prefix would serve only as a routing discriminator for an already elected address. It would not establish that an address had been reviewed, approved, authorized, or prepared for incident use. Those properties would continue to depend on the applicable governance, manifest, deployment-verification, and Chief election controls.

### Remove `done()`-only dependencies

Each contract should remove interfaces, immutable values, constructor lookups, and test fixtures used exclusively by its current `done()` override. It should retain:

- inputs needed to execute the Mom call;
- subject metadata needed for execution, `description()`, or validation;
- constructor object-graph checks that bind the Mom, subject, and related contracts;
- metadata and getters still required by deployment records or operational verification.

The inventory must be confirmed contract by contract. Known removals include:

- `LineWipeSpellV2`: remove the single-target leaf's `autoLine` and `vat` immutables, the `LineMomLike.autoLine()` constructor lookup, the Chainlog `MCD_VAT` lookup, and the `AutoLineLike` and `VatLike` read interfaces used only by `done()`. Retain `lineMom` and `ilk`, which are execution inputs and description metadata.
- `StUsdsWipeParamSpellV2`: remove the `vat` and `ilk` immutables, the Chainlog `MCD_VAT` lookup, the `StUsdsLike.ilk()` lookup, and read methods or interfaces used only by `done()`. Retain `stUsdsMom`, `rateSetter`, `stUsds`, and `param`; retain the stUSDS subject validation and object-graph checks that confirm the Mom and rate setter refer to the selected stUSDS subject.

The future patch should explicitly review ABI, immutable readback, deployment verification, manifest fixtures, CLI fixtures, and constructor/object-graph test impact. Removing public immutable getters changes the ABI even though `done()` itself remains present.

### Global postconditions remain

Registry-global spells should retain their current per-entry execution-time postcondition checks. These checks detect a Mom call that returned without producing the required state for the entry being processed and make the transaction roll back. They are execution invariants, not replacements for a generic `done()` query.

This work should not add equivalent postcondition reads to single-target leaves. Leaf integration tests and operators should verify state directly after execution.

## Candidate Unit-Test Model

### Leaves and standalone spells

Each action-specific suite should prove:

- the exact Mom function selector;
- the exact subject and action arguments;
- the required authorization path and unauthorized revert;
- direct downstream state changes produced by the fake Mom;
- repeatability, including a second successful call where the production action is intended to be idempotent;
- retained constructor object-graph validation and malformed-subject checks;
- the exact `description()` value after replacing only the leading `Emergency Spell |` bytes with `Emergency Spell V2 |` and preserving the remainder byte-for-byte.

Tests should not contain `done()` truth tables or use `done()` as a postcondition. A small base compatibility test is sufficient to prove that the inherited ABI entry exists and always returns `false`.

Description coverage should enumerate every V2 description and prove the exact migrated bytes. Keeper classifier tests should accept the exact case-sensitive `Emergency Spell V2 |` prefix and reject close variants, including wrong case, the old `Emergency Spell |` prefix, a missing `V2`, an altered separator, leading whitespace, and strings that contain but do not begin with the prefix.

Repeatability is mandatory because the keeper cannot use `done()` to suppress execution. A spell whose underlying Mom action cannot safely tolerate the expected duplicate paths must not be treated as ready under this design.

### Batches

The batch suite should prove:

- atomic rollback if any delegated leaf fails;
- execution in the supplied leaf order;
- the batch address remains the caller identity observed by each Mom during `delegatecall`;
- one indexed `LeafExecuted(index, leaf)` event after each successful leaf;
- constructor validation, leaf uniqueness, and leaf eligibility constraints;
- repeatability of the complete batch where every included action is repeatable.

The suite should not test completion aggregation, leaf `done()` calls, or batch `done()` truth tables.

### Registry-global spells

Global suites should prove:

- inclusive and capped range behavior;
- full-call and range-call rollback;
- the current action-specific events;
- per-entry execution-time postcondition failure and rollback;
- entries added after deployment through the probe or authoritative registry;
- zero, unenrolled, or otherwise documented skipped entries;
- live target resolution from the relevant registry.

Global tests should not use a completion predicate for partial progress. Direct per-entry state and emitted events are the evidence for a selected execution range.

## Candidate RPC-Backed Integration Evidence

### Boundary and dependency discovery

The integration interface should accept only:

```text
--rpc-url <ethereum-compatible-rpc>
```

It should not require contributor-supplied Mom, subject, registry, or onboarding addresses as extra command arguments. Dependencies must be discoverable from chain state through established Chainlog entries or derived from a known subject using the production object graph.

Onboarding and Emergency Spell sources should continue compiling independently:

```text
Onboarding repository                    dss-emergency-spells
own compiler and dependencies            Solidity 0.8.16 and own dependencies
           │
           │ deploys and executes the onboarding action
           ▼
       Ethereum-compatible RPC state
           ▲
           │ discovers dependencies and reads initialized contracts
           │
    Emergency Spell integration tests
```

No Solidity import graph should cross the repository boundary.

### Direct before-and-after assertions

Every RPC-backed integration test should:

1. discover and validate the production Mom, subject, authority, and related object graph;
2. read and record every relevant initial state field directly;
3. authorize the Emergency Spell through the test Chief path;
4. execute `schedule()`;
5. read and assert every documented final state field directly;
6. assert canonical Mom, protocol, wrapper, global, or `LeafExecuted` events applicable to that path;
7. repeat the action and verify the documented repeatable behavior.

An already-complete state does not cause the integration test to skip execution. While the spell is the current Chief `hat`, the test should execute `schedule()` and verify the documented behavior when the intended end-state already holds. Tests should not perturb canonical state merely to manufacture a `done() == false` precondition.

Global integration tests should assert the state of every selected registry entry after execution. Batch integration tests should assert each leaf's state directly and should not infer batch success from an aggregate query.

### Evidence binding

Each pull request using Tenderly should commit one generic evidence descriptor at the path selected deterministically from the pull-request number:

```text
deployments/1/evidence/tenderly/pr-<number>.json
```

The descriptor schema should require:

- `schemaVersion`;
- `chainId`;
- onboarding repository identity and full commit hash;
- reviewed Emergency Spell, Mom, and related artifact hashes;
- onboarding transaction hash;
- pinned block number and block hash;
- a map of every relevant deployed address to its runtime code hash;
- the object-graph and Chainlog assertions required to discover and validate the Mom, subject, authority, and related dependencies.

The descriptor is a contributor claim plus values that the trusted workflow reads back from the supplied public RPC. Committing it does not make the claims verified and does not represent audit approval.

After mainnet deployment, perform final address-specific verification of:

- deployed addresses and runtime bytecode;
- constructor arguments and retained immutable readbacks;
- Mom and subject object-graph relationships;
- Chief and downstream authority;
- integration behavior against the final deployed instances.

Keep the following evidence classes distinct:

| Evidence | What it supports | What it does not prove |
| --- | --- | --- |
| Source review | Intended implementation and constrained call surface at a reviewed revision | Tenderly compatibility or deployed identity |
| Tenderly compatibility | Behavior against the pinned simulated onboarding state and tested code | Final mainnet address, bytecode, or current authority |
| Deployment verification | Final address, bytecode, constructor, immutable, authority, and integration readbacks | Future behavior after protocol or registry changes |

No successful test or verification stage should be described as audit approval by itself.

## Candidate Contributor-Provided Tenderly State

Before mainnet onboarding, a contributor should:

1. create a static Tenderly environment from a recorded mainnet block;
2. compile the onboarding action in its owning repository;
3. deploy the pending action when it is not already present;
4. execute it through the production-equivalent Pause Proxy path using the Tenderly Admin RPC;
5. verify expected Chainlog entries, authority, protected subjects, and object graph;
6. commit the complete descriptor at `deployments/1/evidence/tenderly/pr-<number>.json`;
7. retain the environment through the review interval;
8. share only the Tenderly Public RPC;
9. delete the environment after review or after it is superseded.

This repository should not receive the Admin RPC or Tenderly account credentials.

## Candidate `/test-on-tenderly` Workflow

### Command

A contributor should request verification by commenting:

```text
/test-on-tenderly --rpc-url https://virtual.mainnet.rpc.tenderly.co/...
```

No positional addresses, test selection, or additional options should be supported. The command should always run the complete integration suite.

### Trusted parsing and preflight

Trusted default-branch code should:

- accept the command only from the pull-request author, repository collaborators, organization members, or owners;
- reject additional arguments, malformed URLs, non-HTTPS URLs, and non-Tenderly RPC hosts;
- independently resolve and pin the pull request's actual current head commit;
- derive `deployments/1/evidence/tenderly/pr-<number>.json` from the pull-request number, load the descriptor from that pinned tree, and validate it against the trusted descriptor schema;
- apply per-pull-request concurrency so a newer request cancels an older run;
- require the descriptor and RPC to report the same Ethereum mainnet chain ID;
- fetch the onboarding transaction receipt and verify its transaction hash, success, block number, and block hash against the descriptor;
- verify that the descriptor's pinned block number resolves to its pinned block hash;
- require code at the canonical Chainlog address;
- verify every address-to-runtime-code-hash entry;
- discover the required production dependencies from Chainlog or a known subject and verify every declared object-graph and Chainlog assertion;
- compute a deterministic digest of the schema-validated descriptor;
- reject an endpoint that exposes Tenderly Admin capabilities;
- log the RPC host without unnecessarily reproducing the complete URL.

Structured parsing must prevent comment text from becoming a shell command.

### No-secret execution and reporting

The integration job should:

- use job-level read-only permissions;
- check out the pinned pull-request commit with `persist-credentials: false`;
- initialize public submodules recursively;
- install the pinned or documented Foundry toolchain;
- expose no GitHub, mainnet-provider, or Tenderly-account secret to pull-request-controlled code;
- set the validated public endpoint as `ETH_RPC_URL`;
- set `INTEGRATION_BLOCK_NUMBER` to the descriptor's exact pinned block number;
- run the complete `*IntegrationTest` suite;
- preserve full Forge output as an artifact.

Fork-neutral integration tests should consume `INTEGRATION_BLOCK_NUMBER` and create the fork at that block for Tenderly evidence. Mainnet integration behavior is separate: a trusted mainnet run may either set the variable to a deliberately pinned block or omit it to select the latest block, but it must report the resolved block number and hash and must not be presented as the pinned Tenderly check.

A separate trusted reporting job should create or update the check for the pinned head and record the independently pinned pull-request head SHA alongside the descriptor path and digest. The report should also include the pull-request number, onboarding repository and full commit, reviewed artifact hashes, onboarding transaction hash and receipt block, pinned block number and hash, verified address/code-hash entries, verified object-graph and Chainlog assertions, test count, result, and retained-log link.

The result is stale if the current live pull-request head differs from the head SHA recorded by the check, the descriptor digest computed from the current live head differs from the digest recorded by the check, the pinned block hash no longer matches, or any code-hash, object-graph, or Chainlog validation changes. A successful check is verified compatibility evidence for the descriptor claims, not deployment approval, incident readiness, or audit approval.

## Ordinary CI

Ordinary pull-request CI should continue running the complete non-integration suite without `ETH_RPC_URL` or provider secrets:

```sh
forge build --sizes
forge fmt --check
forge test --no-match-contract '.*IntegrationTest' -vvv
python3 -m compileall -q cli
python3 -m unittest discover -s cli/emergency_spells -t . -v
```

Trusted branch or internal CI may run the same complete integration suite against mainnet. External contributors should use `/test-on-tenderly --rpc-url` without receiving upstream secrets. Obsolete predicate matrices and `done()` truth-table jobs should be removed rather than carried into either CI path.

## Chief Keeper Compatibility

Chief Keeper source access and implementation ownership are not assumed. Current behavior and any required implementation changes need to be confirmed by TechOps before the contract and keeper semantics are finalized. The contract-side proposal can be developed separately, but agreement on the required keeper behavior gates final contract implementation.

Regular spell classification and execution logic would remain unchanged. A V2 Emergency Spell would be classified only when `description()` begins with the exact, case-sensitive `Emergency Spell V2 |` prefix. For that class, compatible keeper behavior would need to:

- bypass the regular `done()`, `eta()`, and `cast()` flow
- confirm that the elected address remains the current Chief `hat` and that the emergency action is executable before a transaction is submitted
- call `schedule()` directly
- verify the canonical transaction result and the action-specific expected end-state directly

### Required tenure behavior

An uninterrupted Chief `hat` tenure would begin when a canonical transition elects an address and would end when a later canonical transition replaces it. If the same spell address were elected again after an intervening `hat`, the later election would begin a new tenure. A reorganization that removed or replaced either transition would require the keeper's view of the tenure and its associated transaction state to be reconciled with the canonical chain.

Regardless of the storage or recovery design, compatible keeper behavior would need to ensure that:

- failed, dropped, replaced, or orphaned attempts could be retried only while the associated tenure remained active and no canonical success had been recorded
- every pending transaction remained associated with the tenure in which it was created
- a transaction created during an earlier tenure was not reassigned to a later tenure if the same spell address was reelected
- unresolved transaction lineage from an earlier tenure was reconciled before a new automatic transaction was submitted for a later tenure
- tenure and transaction state could be recovered after a restart or failover
- automatic transaction submission stopped when tenure identity, nonce ownership, transaction lineage, or receipt state could not be reconstructed conclusively
- a canonical successful transaction ended automatic submissions for that tenure
- a missing expected end-state or a later state regression was treated as an operational exception requiring explicit coordination rather than an automatic repeat

These requirements would define observable keeper behavior without prescribing a storage model, database schema, transaction ledger, or failover architecture.

### Illustrative Keeper Recovery Model

The tenure key and durable state machine below are preserved as one possible implementation. They have not been confirmed by TechOps and are not required by this proposal. A different implementation would remain compatible if it satisfied the required behavior above.

All broadcasts, rebroadcasts, and replacements in this model remain subject to the active-tenure and transaction-lineage requirements above. If the associated tenure is no longer active, its transaction lineage is reconciled without automatically broadcasting, rebroadcasting, or replacing the transaction.

#### Tenure identity and single writer

The durable tenure key should be the exact canonical Chief hat transition:

```text
(chainId, chief, transitionBlockNumber, transitionBlockHash, transitionTransactionHash, transitionLogIndex, spell)
```

Including `spell` makes the selected hat explicit. The same spell address after an intervening hat has a different transition identity and is therefore a new tenure.

Exactly one keeper instance may send transactions for a given Chief. Failover instances must remain observe-only until an explicit operator handoff, and the promoted instance must use the same durable execution ledger. This plan relies on that single-writer rule and does not add a distributed lock or consensus protocol.

#### Durable execution states

Each tenure has one of three durable states:

- `UNCLAIMED`: no schedule transaction has been constructed for the tenure;
- `SUBMITTED`: a signed schedule transaction and its recovery data have been persisted, whether or not broadcast is known to have succeeded;
- `CONFIRMED`: the transaction has a successful canonical receipt.

When claiming an `UNCLAIMED` tenure, the transaction-sending keeper should:

1. construct and sign the `schedule()` transaction;
2. atomically persist the tenure key, `SUBMITTED` state, raw signed transaction, transaction hash, sender nonce, and any fee/replacement metadata required by the keeper's nonce policy;
3. broadcast only after that durable write succeeds.

A crash before broadcast therefore leaves enough information to broadcast the saved raw transaction. A crash after broadcast leaves the same transaction hash for receipt recovery. On restart, the keeper must query the saved hash and either recover its receipt or rebroadcast the identical raw transaction; it must not issue a new nonce merely because the prior broadcast result is unknown.

The keeper may move a tenure to `CONFIRMED` only when the saved transaction or an explicitly recorded replacement has a successful receipt and the receipt's block hash equals the canonical block hash at that height. During the active tenure and on startup, it should recheck the canonicality of confirmed receipts. If a receipt is orphaned, the ledger returns to `SUBMITTED` and the keeper rebroadcasts the saved transaction or follows its existing nonce policy for a recorded replacement.

A failed receipt permits a replacement or retry under the same tenure according to the keeper's nonce policy. Before broadcasting a replacement, the keeper must atomically persist the replacement raw transaction, hash, nonce, and relationship to the superseded attempt while keeping the tenure in `SUBMITTED`.

If canonical transition identity, nonce ownership, transaction lineage, or receipt state cannot be reconstructed conclusively, the transaction-sending keeper must stop and require operator reconciliation. It must not guess that the tenure is unclaimed.

Under the single-writer and shared-ledger rule, the keeper permits at most one canonical successful automatic execution per tenure. Loss of the durable ledger or the single-writer rule invalidates that duplicate-suppression guarantee.

### Current behavior confirmation

The pinned public [Chief Keeper source revision](https://github.com/sky-ecosystem/chief-keeper/blob/6cbcf87a113ba56ab22575256aca099ae272f791/chief_keeper/chief_keeper.py#L387-L402) schedules a spell when `done()` is false and `eta()` is zero. This published revision does not confirm current production behavior. If the current behavior remains equivalent, it would not be sufficient for the tenure-based design because an always-false V2 spell would remain continuously eligible.

TechOps confirmation would need to describe how the current keeper classifies regular and Emergency Spells, how it uses `done()`, `eta()`, `schedule()`, and `cast()` after a new Chief `hat` is observed, and whether the exact prefix and V2 routing described above are supported.

The contract-side always-false V2 change may be developed before the keeper rollout, but affected V2 addresses must not be classified as incident-ready or elected until the compatible keeper behavior is deployed and operationally verified.

### Registry-range fallback

For a registry-global spell, a reverted full `schedule()` transaction would follow the failed or uncertain transaction rules above. If full-call retries were paused in favor of partial mitigation, the transition to `scheduleRange()` would require explicit coordination rather than automatic range selection by the keeper. The rollout plan would identify the incident-coordination role responsible for selecting and submitting ranges.

Each `scheduleRange()` call would be atomic only within its own transaction. An earlier successful range would remain executed if a later range reverted. The current Chief `hat` and spell executability would therefore be checked again before every range transaction. `probe-registry` would identify candidate ranges from singleton simulations, which would not establish that a combined range fits within the available gas. Before each submission, the exact `scheduleRange(start, end)` call would be simulated against current state and its resolved targets, gas usage, and expected postconditions would be reviewed. For a sequence of range transactions, the probe and exact-range simulation would be repeated before every later submission to account for registry changes between transactions.

After the range sequence, the complete live target set would be read again from the authoritative registry. The expected end-state would be verified directly for every current entry, including entries added or changed during the sequence. Unresolved, skipped, and newly discovered entries would be recorded for follow-up.

### Keeper tests

Keeper tests should cover:

- exact-prefix classification and close-but-invalid case or prefix strings;
- regular spell behavior remaining unchanged;
- verification of the current Chief `hat` and spell executability before transaction submission;
- direct `schedule()` execution followed by verification of the canonical result and expected end-state;
- retry of failed or uncertain transactions only while the associated tenure remains active and no canonical success has been recorded;
- suppression of additional automatic submissions after one canonical successful execution during the tenure;
- restart and transaction-sender failover without losing or duplicating pending transaction lineage;
- reorganization of a Chief transition;
- reorganization of a previously confirmed receipt and recovery from the orphaned receipt;
- reelection of the same spell after an intervening hat;
- reconciliation of unresolved transaction lineage before a new automatic submission following reelection;
- suspension of automatic full-call submission before explicitly coordinated range execution;
- transaction-sending shutdown when recovery is inconclusive.

If the illustrative shared-ledger model above were selected, additional tests should cover:

- crash before broadcast after the atomic `SUBMITTED` write;
- crash after broadcast before recording a receipt;
- receipt recovery and identical-raw-transaction rebroadcast on restart;
- failed-receipt replacement under the existing nonce policy;
- restart from each durable state;
- observe-only failover and explicit handoff using the shared ledger;
- rejection of a second concurrent transaction-sending writer.

## Implications of the Candidate Approach

The design intentionally provides no:

- generic current-state query;
- batch completion summary;
- automatic response to a state regression;
- automatic response to new entries appearing in a global registry after an earlier execution.

Consequently:

- repeatability is mandatory for every leaf, global operation, and batch;
- an already-complete target does not cause `schedule()` to be skipped, while automatic submissions remain subject to the tenure rules above;
- successful leaf and batch transactions require direct operational state verification;
- global operations require verification of each executed range and of the complete live target set after a range sequence, while later entries or regressions require deliberate follow-up;
- events support traceability but do not replace direct state reads.

### Repeatability inventory

Keeper duplicate suppression can reduce repeated automatic submissions, but it cannot be the only safety boundary for emergency actions. Restarts, reorganizations, uncertain transaction state, operator intervention, or multiple transaction senders may still produce duplicate execution attempts. Action and batch repeatability remain the safety boundary for those paths.

Before adoption, the behavior of a second call would be documented for every leaf, registry-global operation, and supported batch as one of the following:

- succeeds without an unintended additional effect
- reverts without changing state
- requires an explicit precondition or operational restriction
- is unsafe to repeat and remains incompatible with this design until addressed

A batch would be repeatable only if every included action and the complete ordered batch were repeatable under the documented conditions. A spell or batch whose action could not safely tolerate the expected duplicate paths would not be treated as incident-ready.

## Possible Implementation Sequence

### Phase 1: Inventory and baselines

- inventory every concrete `done()` override and every dependency used only by it;
- record current ABIs, constructor signatures, immutable getters, descriptions, deployment records, and relevant fixtures;
- identify every leaf, global, and batch repeatability assumption;
- confirm current execution-time invariants and global per-entry postcondition checks.

### Phase 2: Base and concrete contract simplification

- define `done` once in `EmergencySpellV2` as an always-false public constant;
- remove concrete leaf, global, and batch overrides, including batch aggregation;
- remove only interfaces, immutables, and lookups proved exclusive to the removed predicates;
- confirm that normalized ABI output, generated bindings, and fixtures preserve the `done()` selector, calldata shape, `bool` return type, and `view` mutability;
- retain execution inputs, required metadata, stUSDS subject validation, and constructor object-graph checks;
- do not add leaf postconditions, a marker function, or a uniform execution event.

### Phase 3: Description and fixture migration

- migrate every V2 description by replacing only the exact leading `Emergency Spell |` bytes with `Emergency Spell V2 |` and preserving the remainder byte-for-byte;
- update exact-string unit tests, ABI/readback expectations, manifests, deployment fixtures, CLI fixtures, and publication records;
- add keeper classifier tests for the exact prefix and close-but-invalid case and prefix strings;
- document the compatibility and redeployment implications for any address already deployed.

### Phase 4: Unit and integration tests

- replace predicate truth tables with exact Mom selector, argument, authorization, state, and repeatability tests;
- retain range, rollback, event, probe-registry, constructor, and object-graph coverage, and rename `probe-registry` output, internal terminology, tests, and documentation from safe ranges to candidate ranges;
- strengthen RPC tests with direct before-and-after state reads;
- retain batch atomicity, ordering, delegated caller identity, and `LeafExecuted` coverage without completion aggregation.

### Phase 5: Keeper rollout

- confirm current Chief Keeper behavior with TechOps and agree any required keeper changes;
- implement exact-prefix classification and the direct `schedule()` path;
- implement the agreed executability, direct end-state verification, tenure, retry, duplicate-suppression, restart, failover, reorg, reelection, and range-handoff behavior;
- if the illustrative shared-ledger model were selected, implement the exact transition tuple, single transaction-sending writer, observe-only failover, shared durable ledger, and `UNCLAIMED`/`SUBMITTED`/`CONFIRMED` state machine;
- under that model, persist the signed transaction recovery record before broadcast, recover or rebroadcast the same transaction after restart, verify receipt canonicality, and stop on inconclusive recovery;
- add the keeper compatibility tests described above;
- update the operational runbook so V2 execution and range recovery rely on canonical transaction receipts, action-specific events, and direct state checks rather than `done()`, including identification of unresolved registry targets;
- deploy and operationally verify the compatible keeper for every active transaction sender and every standby capable of promotion before electing or classifying affected V2 spells as incident-ready;
- verify that a software or configuration rollback cannot route V2 spells through the regular-spell path and disables automatic V2 submission whenever compatible behavior is unavailable.

### Phase 6: Tenderly and deployment evidence

- retain ordinary no-secret CI and the complete `/test-on-tenderly --rpc-url` suite;
- add and schema-validate the deterministic per-PR evidence descriptor;
- bind Tenderly evidence to the onboarding revision, artifacts, transaction, pinned block, code hashes, and object graph;
- independently pin the actual pull-request head, load the descriptor from that tree, and run fork-neutral integrations with `INTEGRATION_BLOCK_NUMBER` at the exact descriptor block;
- report the independently pinned head SHA alongside the descriptor digest and every evidence identifier;
- perform final mainnet address, bytecode, constructor, immutable, authority, and integration verification;
- publish source review, compatibility, and deployment verification as distinct evidence.

## Possible Acceptance Criteria

If this candidate approach is adopted, the resulting work could be considered complete when:

- `done()` preserves its selector, calldata shape, `bool` return type, and `view` mutability and has one always-false public constant definition in the base contract;
- normalized ABI output, bindings, and fixtures preserve the inherited `done()` getter's `view` mutability;
- no concrete leaf, global, or batch overrides `done()`;
- batch completion aggregation and predicate truth tables are removed;
- execution inputs, required metadata, constructor object-graph checks, and global per-entry postconditions remain intact;
- known LineWipe and StUsdsWipeParam `done()`-only interfaces, lookups, and immutables are removed with ABI and fixture changes accounted for;
- every V2 description replaces only the exact leading `Emergency Spell |` bytes with `Emergency Spell V2 |` and preserves its remaining bytes;
- keeper tests accept only the exact case-sensitive prefix and reject close-but-invalid strings;
- no marker function or uniform execution event is added;
- leaf tests assert exact Mom calls, authorization, state, and repeatability;
- batch tests cover atomicity, order, delegated caller identity, and `LeafExecuted`;
- global tests cover ranges, rollback, events, probe-registry behavior, and per-entry postconditions;
- `probe-registry` output, internal terminology, tests, and documentation describe singleton passing ranges as candidate ranges rather than safe ranges;
- every leaf, global operation, and batch has a documented repeatability classification, and no spell or batch with an unsafe repeat path is treated as incident-ready;
- a batch is classified as repeatable only when every included action and the complete ordered batch are repeatable under the documented conditions;
- RPC tests assert direct before-and-after production state;
- ordinary CI and `/test-on-tenderly --rpc-url` run their complete intended suites without exposing secrets;
- the deterministic per-PR descriptor is schema-validated and its receipt, pinned block, code hashes, Chainlog assertions, and object graph are read back from the public RPC;
- Tenderly integrations run at the exact `INTEGRATION_BLOCK_NUMBER`, reports contain the independently pinned pull-request head SHA, descriptor digest, and all evidence identifiers, and staleness compares the live head and current descriptor digest with the recorded values;
- Tenderly and deployment evidence is bound and classified separately;
- current Chief Keeper behavior is confirmed by TechOps and any required changes are documented;
- regular spell classification and execution behavior remain unchanged;
- the tenure-aware Chief Keeper provides the agreed executability, direct end-state verification, retry, duplicate-suppression, restart, failover, reorg, reelection, and inconclusive-recovery behavior;
- registry-range fallback pauses automatic full-call submission before range execution, requires the exact `scheduleRange(start, end)` call to be simulated against current state with its resolved targets, gas usage, and expected postconditions reviewed before each submission, and verifies the complete live target set after the range sequence;
- if the illustrative shared-ledger model is selected, the tenure-aware Chief Keeper uses the exact canonical transition key, one transaction-sending writer, shared ledger, and durable state machine;
- the operational runbook is updated before affected V2 spells are called incident-ready so execution and range recovery rely on canonical transaction receipts, action-specific events, and direct state checks rather than `done()`, including identification of unresolved registry targets;
- the compatible Chief Keeper behavior is deployed and verified for every active transaction sender and every standby capable of promotion before affected V2 spells are called incident-ready or elected;
- a software or configuration rollback cannot route V2 spells through the regular-spell path and disables automatic V2 submission whenever compatible behavior is unavailable;
- rollout evidence is recorded for Emergency Spell classification, unchanged regular-spell behavior, executability checks, canonical transaction results, expected events, direct end-state verification, failed or uncertain transaction retry, duplicate suppression, restart and failover recovery, reorg recovery, reelection of the same address after an intervening `hat`, registry-range fallback, and software or configuration rollback behavior;
- no test result or deployment readback is represented as audit approval.

## Suggested Verification Commands

After implementing this future work:

```sh
forge build --sizes
forge fmt --check
forge test --no-match-contract '.*IntegrationTest' -vvv
ETH_RPC_URL=<mainnet-rpc> forge test --match-contract '.*IntegrationTest' -vvv
python3 -m compileall -q cli
python3 -m unittest discover -s cli/emergency_spells -t . -v
prettier --check --prose-wrap never README.md docs TODO
git diff --check
```
