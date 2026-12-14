# Emergency Spells V2 Architecture Decision

## Status

This document is built to be the main source of truth for the DSS Emergency Spells V2 system architecture. Once all the aspects are agreed upon, it should be moved out of the `TODO/` directory.

The document is currently a **proposal for agreement**, not a finalized decision. The proposed direction and every alternative remain candidates until the relevant stakeholders agree on an architecture. This document does not by itself approve an implementation commitment.

The investigation is based on:

- [draft PR #33](https://github.com/sky-ecosystem/dss-emergency-spells/pull/33)
- the [pinned Emergency Spells V2 technical proposal](https://github.com/dewiz-xyz/team-notes/blob/7aaddd8b3cabd112c6baf14f6e975611786636a3/technical-proposals/2026/emergency-spells-v2.md)
- the signed V1 deployment snapshot and implementations retained in this repository
- the current Chief authorization model, in which one elected `hat` is the authorized downstream caller

## Decision Criteria

Emergency Spells V2 needs an architecture that can prepare narrow emergency actions before an incident, preserve Chief authorization when several actions must execute together, and make each production artifact reviewable and publishable. The decision must also define how new protocol modules obtain emergency coverage after V2 is adopted, since the work is not limited to migrating the current V1 catalog.

The architecture is evaluated against the following criteria:

| Criterion | Required property |
| --- | --- |
| Incident preparation | Action logic and deployable artifacts can be reviewed before an incident. Incident-time work remains explicit. |
| Subject clarity | Reviewers and operators can determine which subject and emergency end-state an artifact covers. |
| Target freshness | The model distinguishes intentionally pinned targets from targets that must follow an authoritative registry. |
| Chief authorization | The elected artifact remains the caller observed by downstream contracts protected by Chief authority. |
| Atomic composition | Several heterogeneous emergency actions can execute in one transaction and revert together when required. |
| Storage safety | Code executed through `delegatecall` does not read or write the batch contract's storage as if it were leaf storage. |
| Review boundary | Reusable action logic is separated from instance-specific target, authority, deployment, and configuration evidence. |
| Publication burden | Stable infrastructure, leaf instances, batches, revocations, and supersessions have explicit publication requirements and owners. |
| Extensibility | A new module can add emergency coverage without introducing an ad hoc architecture or silently bypassing the V2 review process. |

No single criterion is sufficient on its own. Deployment reproducibility does not establish operational approval, and a technically storage-free spell can still be operationally unsuitable for a batch.

## Proposed Direction

The proposed direction is a leaf-centric architecture with direct concrete-leaf deployments, separate registry-global spells, and atomic composition:

1. A **leaf implementation** defines one narrow emergency action and the configuration values that action supports.
2. A **leaf instance** is deployed directly from the reviewed implementation and binds one explicit subject through constants or immutables. Every leaf must support standalone execution as the elected Chief `hat`. Batch execution is optional and requires separate batch-use approval.
3. A **registry-global spell** acts on a changing set of subjects and retains direct-use recovery mechanisms such as range execution. Every registry-global spell supports standalone execution. A storage-free instance may receive separate batch-use approval when its delegated execution path and operational constraints have been reviewed.
4. A **batch** composes a unique ordered list of reviewed, batch-approved spell instances and executes them atomically through `delegatecall`. The batch is the single address elected as the Chief `hat`.
5. A single reusable **batch factory** deploys batches from the selected spell addresses and their order. It does not deploy leaf or registry-global instances or establish their review status.

This direction treats leaf implementation review, leaf-instance approval, registry-global implementation review, registry-global instance approval, batch-factory approval, and batch approval as separate review boundaries. Approval at one boundary does not carry over to the next.

The direction also distinguishes a new action family from a new instance of an existing action family. A new family requires implementation and review of the leaf and its deployment path. A new instance reuses that reviewed code and tooling but still requires target-specific verification, publication, and lifecycle approval.

Action-specific leaf factories and registry-keyed leaves are not part of the proposed direction. They remain alternatives to be evaluated against the same criteria.

## Leaf, Registry-Global, and Batch Model

### Leaf execution contexts

Every V2 leaf must support direct execution as the elected Chief `hat`. Batch execution is optional and is available only to leaves that satisfy the batch-use constraints and receive separate batch-use approval.

- **Direct execution:** Chief elects the leaf instance. The leaf calls the protected downstream contracts from its own address.
- **Batch execution:** Chief elects the batch. The batch executes an approved batch-eligible leaf through `delegatecall`, and protected downstream contracts observe the batch as the caller.

A single sufficient action uses the leaf directly. Several actions that must share one authorization boundary and revert together use a batch containing only reviewed batch-approved spells.

### Batch-use constraints

Any spell approved for batch use, whether an exact-target leaf or a registry-global spell, must keep its execution configuration in code-backed constants, immutables, or memory. It may still read the external protocol state required by its reviewed action. Constructor-set normal storage is not available as spell storage during `delegatecall`: storage reads and writes operate on the batch's storage instead.

Batch eligibility therefore requires evidence that the execution path:

- does not read or write normal contract storage
- does not rely on `address(this)` being the spell address
- uses only supported constants, immutables, and in-memory values for execution configuration
- preserves the intended downstream caller under direct and delegated execution
- has equivalent emergency effects in both execution contexts
- cannot corrupt batch state or reinterpret batch storage as spell configuration.

`done()` does not establish batch eligibility or execution correctness. The separate `done()` and keeper semantics proposal recommends defining it once in the base contract as an always-false compatibility value. Under that proposal, direct behavior and delegated behavior where supported must instead be established through code review, execution-context tests, transaction results, expected events, and direct post-state reads.

### Direct leaf deployments

A concrete leaf is deployed directly from the reviewed implementation. Its explicit target, controller, and supported action parameters are embedded as constants or immutables in its runtime bytecode.

The deployment path must support independent verification of:

- the source commit and compiled creation code
- the direct creation transaction and constructor arguments
- the deployed address and runtime code
- the subject, controller, parameters, and immutable readbacks
- the authority path, approved direct execution, and any approved delegated execution context

Reviewed deployment scripts standardize the direct deployment flow without introducing an on-chain factory for every action family. A Chainlog-backed entrypoint may be provided as a convenience, but the fully parameterized path remains available when a required address is not yet published in Chainlog.

### Registry-global spells

A registry-global spell resolves the complete current target set from explicitly identified authoritative live sources. It supports standalone execution and exposes bounded range execution so operators can isolate failing entries and manage gas usage.

A storage-free registry-global spell may also receive separate batch-use approval. In that context, the batch executes the global spell's complete live target set through `schedule()`. Bounded range execution remains available only when the registry-global spell is elected and executed directly.

### Batch factory

`EmergencySpellBatchFactoryV2` is the only reusable deployment factory in the proposed architecture. It accepts a unique ordered list of spell addresses and a label, then deploys the corresponding batch and publishes its configuration hash.

### Review and lifecycle boundaries

The architecture uses six related but independent approvals:

| Artifact | Reusable evidence | Instance-specific evidence |
| --- | --- | --- |
| Leaf implementation and deployment path | Supported action, parameter schema, creation code, and direct execution behavior. When batch eligibility is claimed, reusable evidence must also cover storage-free execution constraints and delegated behavior. | Not applicable until a concrete instance is deployed |
| Leaf instance | Provenance from the reviewed source and direct creation transaction | Subject, immutable values, live code, authority path, direct-use review, operational status, and batch-use review when batch eligibility is claimed |
| Registry-global implementation and deployment path | Authoritative-source model, live-set and range semantics, full-set failure behavior, and direct execution behavior. When batch eligibility is claimed, reusable evidence must also cover the batch-use constraints and delegated behavior. | Not applicable until a concrete instance is deployed |
| Registry-global instance | Provenance from the reviewed source and direct creation transaction | Registry, controller, dependencies, live code, authority path, direct-use review, operational status, and batch-use review when batch eligibility is claimed |
| Batch factory and implementation | Batch creation code, configuration binding, ordering, delegated execution, and rollback behavior | Not applicable until a concrete batch is deployed |
| Batch instance | Provenance from the reviewed batch factory and implementation | Exact component addresses and order, configuration, Chief caller behavior, atomic simulation, and operational status |

Deployment is not approval. Direct creation, permissionless factory acceptance, and publication of deployment evidence standardize provenance. None of them establishes target correctness, storage safety, authority, review status, or incident readiness.

## Adding New Emergency Coverage

Every new protocol module or materially new module instance must complete an Emergency Spells V2 coverage assessment before operational handoff. The assessment does not assume that every module needs a new leaf. It must record which of the following outcomes applies:

- deploy a new exact-target instance from an existing reviewed leaf implementation
- introduce a new leaf implementation and direct deployment path
- use a registry-global spell when the action must cover a changing target set
- reuse existing coverage without a new deployment
- record that Emergency Spell coverage is not applicable, together with the rationale and expected incident response path

The assessment is an architecture and readiness requirement. Applicable coverage is complete only when it is classified as `incident-ready`. A deployment without the required target, authority, review, publication, and live verification evidence remains an explicit readiness gap. Whether that gap blocks a module launch is a separate delivery or governance decision.

### Executive spell workflow gate

The canonical Mainnet spell-crafter and spell-reviewer checklists should require an Emergency Spells V2 applicability and readiness check when an executive spell introduces a new module or materially new module instance.

Where Emergency Spell coverage applies, the checklist records whether the applicable coverage is `incident-ready`. For incident-ready coverage, it links the current authoritative approval record. The crafter and executive-spell reviewer are not expected to repeat the independent Emergency Spells review.

If applicable coverage is not `incident-ready`, the checklist records the missing conditions, the responsible owner, and the agreed path to closure. The crafter must notify the responsible module team, Emergency Spells maintainers, spell reviewers, and Responsible Governance Facilitator before handoff. Whether the gap blocks launch remains an existing delivery or governance decision.

### New action family

A module introduces a new action family when no reviewed leaf implementation expresses its required emergency end-state. The module team and Emergency Spells maintainers must then:

1. Define the incident condition, the narrow emergency action, the expected end-state, and the action's repeatability behavior.
2. Identify the protected subject, controller, Chief authorization path, external dependencies, and whether the action covers one exact target or a complete registry-defined set.
3. Implement the leaf and its direct deployment script. If batch eligibility is required, ensure that the execution path satisfies the batch-use constraints. Alternatively, implement and justify a registry-global spell when the action covers a complete registry-defined set.
4. Test direct execution, delegated batch execution when supported, unauthorized execution, repeated execution, failure behavior, and direct post-state verification.
5. Complete the agreed review and audit coverage for the new implementation and deployment path before deploying a production instance.
6. Document the required deployment inputs, readbacks, authority assumptions, and publication evidence.

A reviewed implementation and deployment path make later instances reproducible. They do not make an instance incident-ready before its target-specific evidence is complete.

### New leaf instance

When a reviewed action family already exists, a new module instance uses the existing implementation and deployment path:

1. Confirm that the implementation's action and supported parameters match the required emergency end-state.
2. Validate the exact target, controller, authority path, and constructor inputs.
3. Deploy the leaf directly and verify the creation transaction, creation code, constructor arguments, runtime code, and immutable readbacks.
4. Test or simulate direct execution of the concrete instance. If batch eligibility is claimed, also test delegated execution and verify that the batch is the downstream caller and that a failure reverts the complete batch.
5. Verify the expected end-state through transaction results, expected events, and direct post-state reads rather than through `done()`.
6. Publish the instance record and its direct-use review evidence before the instance advances to `incident-ready`. If batch eligibility is claimed, also publish approved batch-use review evidence before the leaf is used in a batch.

If the target address is unavailable during module development, the action family, tests, deployment tooling, authority assumptions, and expected configuration can be prepared in advance. The concrete leaf cannot be deployed, verified, or classified as incident-ready until the target exists and its live authority path can be checked.

### Upkeep triggers

Incident readiness must be reassessed when an assumption bound to the instance changes. Relevant triggers include:

- replacement of the subject or controller
- a change to the Chief authority path or downstream permissions
- a registry membership or semantics change that affects a registry-global spell
- a source, audit, or review finding that affects the implementation or deployment path
- revocation or supersession of the leaf, registry-global spell, or batch infrastructure
- a protocol change that alters repeatability, the expected end-state, or direct post-state verification

#### Example: `LITE-PSM-USDC-A`

`LITE-PSM-USDC-A` provides an existing end-to-end shape for the proposed process. The signed V1 snapshot contains one `SingleLitePsmHaltFactory` and separate `SELL`, `BUY`, and `BOTH` leaf instances. Draft PR #33 replaces that deployment model with a V2 leaf and direct deployment entrypoints whose immutable configuration identifies `litePsmMom`, `psm`, `flow`, and the `ilk` read from the selected PSM.

Applied to the proposed architecture:

1. The action family is Lite PSM flow halting through `LitePsmMom.halt(psm, flow)`.
2. The explicit subject is the Lite PSM instance. `flow` selects the reviewed `SELL`, `BUY`, or `BOTH` action parameter.
3. The reviewed V2 deployment script creates each required `LitePsmHaltSpellV2` instance directly from its explicit controller, PSM, and flow inputs.
4. Each instance exposes immutable readbacks for the controller, PSM, flow, and derived ilk. Reviewers verify those values against the intended module and authority configuration.
5. A leaf can be elected directly when halting that flow is the complete mitigation. Once it satisfies the batch-use constraints and receives separate batch-use approval, it can join other reviewed actions in a batch under one elected Chief address.
6. Direct execution tests verify the expected halt effect. If batch-use approval is sought, delegated tests verify the same effect and confirm that `LitePsmMom` observes the batch as the caller.
7. The `SELL`, `BUY`, and `BOTH` instances receive separate deployment and lifecycle records because they bind different action parameters even when they share the same PSM.

This example also shows why the V1 action-specific factory is not required for V2 composition. The directly deployed `SELL`, `BUY`, and `BOTH` leaves remain independently reviewable. Instances that receive batch-use approval can be combined with approved leaves from other action families through the single generic batch factory.

## Exact-Target and Registry-Global Rules

The proposed architecture uses two explicit target-resolution models.

| Property | Exact-target leaf | Registry-global spell |
| --- | --- | --- |
| Subject | One explicitly selected protocol instance | The complete eligible set exposed by explicitly identified authoritative live sources |
| Target binding | Concrete target and controller are constants or immutables | Registry and controller are constants or immutables and entries are resolved during execution |
| Target freshness | A replacement requires a new reviewed leaf instance | New or replaced eligible entries are covered through the live source |
| Chief execution | Directly or through a reviewed batch | Directly, or through a reviewed batch after separate batch-use approval |
| Failure boundary | The selected action or the complete batch reverts | The full set reverts together, or an explicitly selected range reverts together |
| Recovery | Select another leaf or batch configuration | Probe candidate ranges and execute them after electing the registry-global spell directly |

### Exact-target leaves

An exact-target leaf binds the concrete subject, controller, and supported action parameters required by one emergency action. A semantic identifier such as an `ilk` can make that binding understandable and can support an action-specific consistency check, but it does not replace the concrete target as the reviewed subject.

An exact-target leaf:

- does not redirect its action to a replacement target during execution
- may revert when an authoritative mapping no longer points to its pinned target
- records constructor arguments, runtime code, target and controller readbacks, and authority evidence for the concrete instance
- requires approved direct use before it becomes incident-ready and may receive separate batch-use approval when its execution path satisfies the batch-use constraints

The deployed address is not an identity guarantee on its own. Deployment verification binds the instance to the reviewed source commit, compiled creation code, constructor arguments, creation transaction, runtime code, and immutable readbacks.

Replacing the subject, controller, or another execution dependency requires reassessment of every affected leaf. A stale leaf must be revoked or superseded when its recorded assumptions no longer support incident use. A replacement subject does not inherit coverage from an existing exact-target leaf, so a new concrete instance must be deployed, reviewed, and published.

Each exact-target leaf address in a batch commits that component to its concrete subject. That component does not acquire a new target when a registry mapping changes.

### Registry-global spells

A registry-global spell is appropriate only when explicitly identified authoritative live sources together define the complete set that the emergency action is intended to cover. The registry, controller mappings, or equivalent sources must have controlled update authority, reviewable membership semantics, and entries that support the same action and authority assumptions.

The spell binds its registry, controller, and other stable dependencies as constants or immutables. It resolves the current eligible entries during execution. Its publication evidence therefore records the authoritative sources and dependencies, not a permanently frozen list of target addresses.

Registry-global spells always support direct execution. A storage-free global may also receive batch-use approval when its delegated execution path and operational constraints have been reviewed. Batch use does not convert it into a fixed-target action. Its target set is resolved when the batch executes and may differ from the set reviewed during batch preparation.

A global action may overlap another batch component, exceed the available gas, or revert the complete batch because of one incompatible entry. Batch preflight must therefore review target overlap, simulate the complete batch against current state including gas usage, and record acceptance of the live-set semantics. When the response must remain within a fixed reviewed subset, operators must use exact-target leaves instead.

A batch invokes the global spell's full `schedule()` path and cannot invoke `scheduleRange()`. If the full global call fails or is too large, range recovery requires electing the registry-global spell itself as the Chief `hat`.

Full execution is atomic within one transaction. Every covered target must complete its action-specific postcondition before the transaction succeeds. One malformed, incompatible, or unauthorized entry can revert the complete call.

Range execution is the recovery path for a full-call failure or an impractical full-set gas cost. Each submitted range is atomic, but a mitigation split across several range transactions is not atomic as a whole. A range selects registry positions rather than permanently identified targets. Registry membership and target mappings can change after the probe or simulation and before transaction inclusion, including when only one range transaction is submitted. The spell therefore acts on the entries resolved at execution time.

`probe-registry` scans singleton ranges at one pinned block and reports failing entries and contiguous candidate ranges. Singleton success does not establish that the combined range fits within the available gas. Before submitting a range, operators must simulate the exact `scheduleRange(start, end)` call against current state and review its resolved targets, gas usage, and expected postconditions.

The probe and range simulation are snapshots rather than durable approval. Operators must review the reported failures, accept the live-set semantics of the registry-global spell, and verify the resulting state after every transaction. When execution is split across transactions, they must rerun the probe and simulate the exact next range before each submission. Even a fresh simulation does not eliminate changes between simulation and transaction inclusion.

### Selection and freshness rules

Use an exact-target leaf when the intended action concerns one known subject, when the response must remain within a fixed reviewed subset, or when review must remain bound to concrete target code and authority.

Use a registry-global spell when the emergency action intentionally applies to every eligible entry resolved at execution time, the authoritative live sources provide the intended coverage boundary, and inclusion-time registry drift is acceptable. A global spell must not be used merely to avoid deploying exact-target leaves or when the incident response requires a fixed reviewed subset. In that case, operators must use exact-target leaves directly or compose the required leaves in a batch.

Adding or replacing an exact target does not update existing leaf coverage. Adding or replacing an eligible registry entry intentionally updates global coverage. Changes to registry authority, membership semantics, entry compatibility, controller behavior, or failure characteristics require reassessment of the affected global spell and its operational status.

## Alternatives Considered

The alternatives below are compared as complete operating models where possible. Some mechanisms can be combined, but doing so creates a hybrid with its own review and operational consequences.

No alternative is adopted or rejected in this section. The final classification belongs in [Proposed Decision and Reconsideration Conditions](#proposed-decision-and-reconsideration-conditions) after agreement.

### Parallel comparison

| Model | Incident preparation and target freshness | Chief authorization and atomicity | Storage safety | Review and publication burden |
| --- | --- | --- | --- | --- |
| **Proposed leaf-centric model** | Exact-target leaves and registry-global spells can be reviewed and deployed before an incident. Exact leaves intentionally pin their subjects and globals follow explicitly identified authoritative live sources. A batch can be predeployed for an anticipated combination or created during an incident. | A direct leaf, a registry-global spell, or one batch is elected as the Chief `hat`. A batch executes its ordered approved components atomically and preserves the batch as the downstream caller. | A batch component's delegated execution path must not read or write normal storage and may use constants, immutables, memory, and external protocol state. Batches are direct-use only. A storage-free registry-global spell may receive separate batch-use approval. | Leaf implementations, concrete instances, globals, batch infrastructure, and batch configurations have separate review boundaries. Every production instance and batch still requires target, authority, provenance, configuration, and lifecycle publication. |
| **Predeployed fixed groups** | A reviewed catalog can make anticipated combinations available before an incident. Each group pins its supported actions and targets and must be replaced when those assumptions change. Unanticipated combinations remain unavailable unless another artifact is deployed. | Each group is one electable caller and can execute its actions atomically without delegating to independently deployed leaves. | A directly executed group may safely use its own storage. It cannot also serve as a batch component unless its delegated execution path independently satisfies the batch-use constraints. | Every supported combination expands the catalog that must be deployed, reviewed, published, monitored, and superseded. Similar action logic may appear in several group shapes. |
| **Incident-time grouped factory** | The factory and its supported action families can be reviewed in advance. The concrete group, selected actions, targets, parameters, and ordering are created and validated during the incident. Targets can be current when supplied, but freshness depends on the factory's resolution model and the submitted inputs. | The generated group is one electable caller and can execute the configured actions atomically through direct internal or external calls. | The generated group may use its own storage because it executes directly. Its generated instances are not batch-eligible unless they separately meet the delegated execution constraints. | The factory has a reusable review boundary, while every output still requires configuration, target, authority, code provenance, simulation, and publication evidence. Supporting a new action family requires extending or adding reviewed generator logic. |
| **Action-specific leaf factories** | A factory standardizes deployment of one reviewed leaf family. Concrete targets and parameters are still selected for each instance, so target-specific preparation remains necessary. | A generated leaf can be elected directly. Heterogeneous atomic composition still requires a batch, a grouped spell, or another common caller. | A factory can deploy storage-free batch-eligible leaves, but the factory does not prove that the generated execution path is safe under `delegatecall`. | The factory adds reusable on-chain provenance and deployment events, but also adds one infrastructure artifact per action family. Each leaf instance still needs the same target, authority, deployment, and lifecycle evidence as a directly deployed leaf. |
| **Hybrid leaf and grouped model** | Operators can select predeployed leaves, batches, fixed groups, or generated groups according to the incident. This maximizes available combinations but requires keeping the assumptions and readiness of several parallel paths current. | Both batches and groups can provide one electable atomic caller. Operators must determine which composition path and artifact is approved for the incident. | Both the leaf `delegatecall` constraints and the grouped-spell direct-execution constraints must be maintained and reviewed. | Review, tooling, publication, training, and runbooks must support overlapping ways to perform the same action. The additional choice is useful only if the grouped path provides a material capability unavailable through leaves and batches. |
| **Registry-keyed leaf variants** | A leaf binds a semantic key and resolves its concrete target from an authoritative mapping during execution. It can remain current across target replacements, but the concrete subject can change after the leaf or a containing batch was reviewed. | A storage-free variant can be elected directly or included in a batch while preserving one caller and atomic execution. The batch commits to the lookup rule rather than the target address ultimately affected. | Live resolution can be batch-safe when all stable dependencies are constants or immutables and the execution path uses no normal storage. It introduces external lookup and mapping-semantics dependencies at execution time. | Review and publication must establish the mapping's authority, key uniqueness, target compatibility, replacement semantics, and failure behavior. Every affected batch inherits those live dependencies and no longer represents a fixed concrete target set. |

## Implementation and Migration Implications

The implications below follow from adopting the proposed leaf-centric direction. They do not authorize production deployment before the architecture decision and the required review coverage are finalized.

### Contract implementation

PR #33 must align its active V2 surface with the [Leaf, Registry-Global, and Batch Model](#leaf-registry-global-and-batch-model). It retains directly deployed exact-target leaves, separate registry-global spells, `EmergencySpellBatchV2`, and `EmergencySpellBatchFactoryV2`. It does not add action-specific leaf factories, dedicated fixed-group contracts, or a general grouped-spell factory.

The separate `done()` and keeper semantics decision must be applied consistently to the base contract, leaf implementations, batch behavior, tests, and operational tooling. Architecture approval does not resolve that separate proposal by implication.

Adding a new action family requires a reviewed leaf implementation and direct deployment path. It does not require a change to the batch factory. A registry-global implementation is added only when an authoritative live source intentionally defines the complete action scope.

### Solidity and integration tests

Every leaf family must test direct execution with the expected emergency effect. A batch-eligible leaf family must also test delegated execution with the same effect. Delegated tests must verify the batch as the downstream caller and must cover failures that revert the complete batch. For batch-eligible leaves, tests must also demonstrate that the execution path does not depend on leaf-owned normal storage or on `address(this)` being the leaf address.

Batch tests must cover ordering, uniqueness, configuration hashing, caller identity, revert bubbling, complete rollback, and rejection of empty configurations. Factory tests establish deterministic configuration binding and deployment provenance.

Registry-global tests must cover full-set execution, bounded ranges, malformed or incompatible entries, per-target postconditions, range rollback, and changes to authoritative live sources. Operational probe tests must preserve the distinction between a pinned simulation snapshot and the state at execution time. A registry-global spell seeking batch-use approval must also test delegated full-set execution, the batch as downstream caller, complete batch rollback, and delegated full-call gas usage across representative registry sizes.

The repository's manifest validation and batch tooling must accept exact-target leaves and registry-global spells as batch components only after the required batch-use review.

Each production action family and deployment path must receive the agreed review and audit coverage before any instance is classified as incident-ready.

### Deployment and publication

Direct-deployment scripts remain the canonical deployment path for leaves and registry-global spells. They must expose the inputs and readbacks needed to reproduce and verify each deployment. A script may resolve standard dependencies from Chainlog, but a fully parameterized path remains necessary where a dependency is not yet published there.

Reproducible-build and source-tree verification belong to the deployment and publication process. Before an artifact becomes `incident-ready`, its publication evidence must bind the deployed creation and runtime code to the recorded source commit, build configuration, constructor inputs, and creation transaction. A later unrelated change to the repository must not invalidate that evidence.

The authoritative publication and revocation process, including whether the current approval record lives in this repository, the Sky Atlas, or another approved system, remains to be decided.

The relevant stakeholders must agree on the record location, publication and revocation authority, versioning and audit trail, and how operators and tooling establish that they are using the current approved version. Until that process is agreed, the requirements below define the evidence that must be available rather than its storage or publication mechanism.

The authoritative approval record must distinguish infrastructure, leaf instances, registry-global spells, and batch instances. It must provide at least:

- the source commit, creation transaction, deployed address, runtime code, and constructor inputs
- the exact subject, controller, parameters, and immutable readbacks for a leaf
- the authoritative live sources and range semantics for a registry-global spell
- the ordered component addresses, label, and configuration hash for a batch
- the approved direct-use context and any separately approved batch-use context
- the authority evidence, review state, incident-readiness state, and any revocation or supersession

Incident-time batch creation uses the previously published factory and implementation evidence. Preflight still verifies the new batch's deployment, selected component addresses, order, and resulting configuration hash. When a batch includes a registry-global spell, preflight must also apply the live-set, overlap, full-call simulation, and gas checks defined for global batch use. It does not repeat reproducible-build verification for the complete current repository.

### New-module workflow

The coverage assessment and executive-spell applicability gate defined in [Adding New Emergency Coverage](#adding-new-emergency-coverage) must be reflected in the canonical operational handoff and Mainnet spell-crafter and spell-reviewer checklists. They record whether applicable coverage is `incident-ready` and link its current authoritative approval record without repeating the independent Emergency Spells review.

### V1 migration

Migration is evaluated by emergency capability rather than by mechanically recreating every V1 artifact. Each V1 leaf, group, global, and factory record must use one of the canonical migration outcomes:

- `waiting-for-reviewed-v2-replacement` retains historically active V1 standby coverage while a reviewed V2 replacement is pending. This status does not establish current Chief authorization or incident readiness.
- `deprecated-v1` preserves the exclusion of an artifact already classified as deprecated in the signed V1 snapshot. It must not be used to deprecate a historically active record during migration.
- `revoked-v1` withdraws a historically active V1 artifact from incident use before a replacement exists and records the reason for revocation.
- `superseded-by-v2` references the address of a deployed `incident-ready` V2 replacement with an allowed replacement mapping and an approved coverage-equivalence review. The replacement may be an exact-target leaf, a registry-global spell, a batch, or `EmergencySpellBatchFactoryV2` when it provides the approved equivalent capability for the V1 artifact.
- `retained-v1-exception` intentionally retains V1 standby coverage with an explicit rationale.

V1 action-specific leaf factories are not migrated merely to preserve the old deployment shape. Their supported actions migrate to reviewed V2 leaf implementations and direct-deployment paths.

The V1 `GroupedClipBreakerFactory` and `GroupedLineWipeFactory` may be superseded by `EmergencySpellBatchFactoryV2` once the replacement is `incident-ready` and the factory-to-factory coverage-equivalence review is approved. This replaces the grouped-generation capability with generic batch composition rather than preserving the V1 grouped-factory architecture.

Existing grouped spell instances may map to predeployed V2 batches, but only when the concrete combination remains useful and every selected component has batch-use approval.

Only `superseded-by-v2` records are considered replaced. An active V1 record without an approved replacement remains `waiting-for-reviewed-v2-replacement`, becomes `revoked-v1`, or requires a documented `retained-v1-exception`. The migration record remains separate from the current incident-readiness record so that historical coverage is not mistaken for live approval.

### Operational handoff

The operational runbook must explain how to select between a direct leaf, a registry-global spell, and a batch. It must also define Chief election, simulation, publication, post-state verification, failure recovery, revocation, and supersession.

Incident preflight must use the current authoritative approval record. It verifies that the selected artifacts remain `incident-ready`, that their live code hashes on the recorded chain match the published evidence, that the required authority is current, and that no revocation or supersession applies. Missing or inconsistent evidence makes the affected artifact ineligible until it is reverified and republished through the agreed process.

The handoff must identify owners for implementation review, instance approval, registry-global upkeep, batch approval, and checklist maintenance. Ownership of approval-record publication and revocation remains part of the open process decision. Tooling may automate evidence collection and consistency checks.

## Proposed Decision and Reconsideration Conditions

The classifications in this section remain proposed until the document records stakeholder agreement. Finalization must replace the proposal language with an explicit decision record that identifies the agreement date and its supporting discussion.

### Proposed for adoption

Adopt the leaf-centric direction described in this document:

- directly deployed exact-target leaves that all support standalone execution as the elected Chief `hat` and may separately qualify for batch execution
- separate registry-global spells for actions whose complete scope is intentionally defined by authoritative live sources, with standalone execution required and batch use subject to the batch-use constraints and separate approval
- atomic batches that execute reviewed batch-approved spells through `delegatecall`
- one generic batch factory that combines selected spell addresses
- target-specific verification, publication, and lifecycle review for every production artifact
- an Emergency Spells V2 coverage assessment for new modules and materially new module instances

Predeploying an anticipated batch is supported within this direction. It is an operational choice rather than another contract category.

### Proposed for rejection

Do not adopt **dedicated predeployed fixed-group contracts** as a general V2 category. A predeployed batch already provides an incident-ready fixed combination while preserving the independently reviewed leaf boundary. Reconsider a dedicated group only if it provides a required execution property that a batch cannot provide.

Do not adopt **incident-time grouped factories** as the general composition mechanism. They can provide one atomic Chief-authorized caller without `delegatecall`, but they must encode or reference every supported action family and maintain a second reusable execution model. Reconsider this choice if the storage-free leaf constraint prevents required actions or if a grouped generator can enforce material safety properties that the generic batch model cannot.

Do not adopt **action-specific leaf factories** as the default deployment path. Reviewed direct-deployment scripts provide reproducibility without adding one on-chain infrastructure contract per action family. Reconsider them when enforceable on-chain input validation, deterministic addressing, or factory provenance becomes a concrete requirement that scripts and publication evidence cannot satisfy.

Do not adopt **an unrestricted hybrid leaf and grouped model**. Supporting overlapping paths increases review, publication, tooling, and operator burden without a current use case that requires both. A specialized grouped path may be proposed later for a defined action family that cannot safely use the adopted leaf model.

### Proposed for deferral

**Registry-keyed leaf variants** are deferred rather than rejected. They may be appropriate where a semantic key intentionally represents a durable subject and an authoritative mapping is allowed to replace the concrete target without invalidating prior approval.

Before adopting such a leaf, a separate proposal must define the mapping authority, key uniqueness, replacement semantics, compatible target requirements, authorization behavior, failure handling, and the effect on every batch that contains the leaf. Until then, exact-target batch components remain bound to concrete leaf addresses. Live target-resolution rules enter a batch only through a separately approved registry-global spell.

### Reconsideration conditions

The architecture decision must be revisited if:

- Chief authorization changes so that several independently calling addresses can share one emergency authorization boundary
- heterogeneous atomic composition is no longer required
- `delegatecall` is no longer accepted for reviewed leaf composition
- a required emergency action cannot be implemented safely under the batch-use constraints
- authoritative registries become suitable for target classes that currently require exact-target leaves
- operational evidence shows that the instance and batch publication burden is materially worse than maintaining grouped artifacts
- a new execution or governance model changes who selects, verifies, publishes, or elects emergency artifacts
