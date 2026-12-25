# Infrastructure Build Plan

Authority: [nuxt-layers/architecture](https://github.com/nuxt-layers/architecture), master reviewed `e9dac240c16891fcbed9669228dac6cd5cde9c3c`; governing PR #6 merged. Infrastructure is not a software artefact or Nuxt Layer. Zero additional local spend; no production provider account or paid activation before explicit owner-approved local MVP acceptance.

## Phase 1 — Requirements and reconciliation
- [x] Establish [requirements](docs/REQUIREMENTS.md), [93-artefact traceability](docs/ARTEFACT-TRACEABILITY.md), [technology and environment inventory](docs/TECHNOLOGY.md), [acceptance specification](docs/ACCEPTANCE.md).
- [x] Record approved SeaweedFS, Apache Jena, restic, pgBackRest and Stripe Sandbox choices.
- [x] Phase 1 PRs #6 (architecture) and #7 (infrastructure) merged; no operational acceptance claimed.

## Phase 2 — PostgreSQL
- [x] Capture complete builder and runtime dpkg package inventories in newly built extended image; rebuild and provenance review pending.
- [x] Existing PostgreSQL 18 application image, AGE/pg_textsearch/PGMQ/pg_cron build/enable definitions, PowerShell start/stop/verify/reset, functional smoke fixtures (PR #3).
- [x] Author pg_trgm enablement, optional pgvector image support and immutable checks for AGE/pg_textsearch/PGMQ/pgvector.
- [x] Author configurable digest-qualified base/exact cron package inputs, runtime build evidence and controlled upgrade procedure.
- [x] Record tested base digest, direct source commits and observed PostgreSQL/pg_cron package versions; pin cron package.
- [x] Rebuild with exact cron pin and verify runtime package versions.
- [ ] Verify complete apt/build provenance and execute approved upgrade path when selected; no release upgrade assumed. Retain tested local baseline; production activation remains blocked.
- [x] Author per-owner provisioning template and isolated negative RLS/schema/role, search and outbox fixtures; no global app cache schema.
- [x] Author real TCP login, denied unscoped extension access, committed outbox retry/deduplication, cross-session LISTEN/NOTIFY and isolated abrupt crash fixtures.
- [x] Author scoped extension candidate fixtures and role connection-limit refusal/recovery.
- [x] Author consuming host restricted diagnostics/client pool in infrastructure-test PR #2.
- [x] Owner executed all seven Phase 2 harness stages across local runs; restricted graph, notification, role pressure, committed outbox and abrupt crash passed. See docs/POSTGRES-PHASE-2.md.
- [x] Owner ran all eight stages together on exact cron-pinned build (1396af5), including functional cron and clean restart; all passed.
- [x] Consuming Nuxt host acceptance passed on 27 November 2026: restricted login, private data denial and bounded client-pool recovery; automated launcher b5269ea.
- [ ] Search inference resistance and controlled upgrade remain separate gates.

## Phase 3 — Temporal
- [x] Owner full Phase 3 SDK regression (`-Stage All`) passed 28 November 2026 at 2ece4a9, including both restart paths, separate workflow IDs, persisted results and cleanup. H1/H2 independently passed in the preceding combined run at 77f4262.
- [x] Owner H2 passed 28 November 2026 at 1acdc14: trusted mTLS, plaintext and invalid certificate rejection, missing/invalid/expired JWT denial, scoped read/write denial, authenticated worker execution, historical retrieval and cleanup.
- [x] Owner H3 WorkerCrash passed 28 November 2026 at 67e005a: durable attempt-one checkpoint, forced active worker termination, replacement attempt-two recovery, exactly one completed activity, graceful drain and cleanup.
- [x] Owner H1 persistence hardening passed 28 November 2026 at 62fb18f: explicit fresh schema migrations, independent runtime TCP logins, denied DDL/metadata writes/SET ROLE/cross-database connections, disabled migration login, explicit namespace bootstrap, real workflow/visibility and cleanup (docs/TEMPORAL-HARDENING.md).
- [x] Owner Functional package passed 28 November 2026 at 0cadd87: automatic single scheduled dispatch, heartbeat checkpoint recovery, SQL visibility, namespace/queue routing, abrupt server and database termination, replay and cleanup.
- [x] Author standalone disposable acceptance stack and selectable startup/execution/recovery harness; see docs/TEMPORAL-PHASE-3.md. Owner Startup passed 27 November 2026; execution and visibility schema versions recorded.
- [x] Pin verified disposable Temporal image digest; owner Recovery passed on 28 November 2026 at 504fe23: bounded retry, graceful worker drain, ordered restart, changed loopback port rediscovery, history retrieval and suspended workflow resumption without repeat activity.
- [x] Existing optional auto-setup development server/UI, separate PG18 volumes and SDK acceptance harness/lockfile (PR #5), connection contract (PR #6).
- [ ] Confirm current supported server/PG18 compatibility, pin immutable images; controlled server/schema migration jobs, advanced visibility, private network, TLS, scoped namespaces/queues, graceful worker lifecycle.
- [ ] Verify controlled upgrade and published temporal-gateway contract; active worker-process crash, clean restart, abrupt server/database crash, heartbeat and worker/history acceptance passed. Never reuse PG16 volume unmodified.

## Phase 4 — Hosting environment
- [x] Author read-only dedicated Linux VM operational evidence collector, SSH default policy, UTC/chrony NTS indicators, Coolify runtime and synthetic manifest negative checks; Owner synthetic manifest policy acceptance passed at 9d960d5 on 28 November 2026: valid private digest-qualified bounded manifest accepted; mutable image, published database port, public network, inline credential, privileged container, host socket mount, missing memory budget and unbounded logging rejected. Actual Linux VM collector and external probes pending.
- [x] Author fail-closed rendered production manifest policy checker and local VM/operator runbook; execution and actual provider controls pending.
- [x] Author Linux host prerequisite/resource inspection and inactive private application database production candidate. No provisioning or operational acceptance claimed.
- [ ] Provision production-representative local Linux VM using existing equipment, Coolify/Traefik, private networking, host security, resource budgets, secrets, UTC/NTP/NTS and qualified status.
- [ ] Prepare supplier-neutral production VPS installation/production manifests without activating paid services; separate profiles, no dev credentials/override, exact provider assurance and region evidence.
- [ ] Crypto inventory, approved profiles and negative isolation parity; capacity and no-cost verification.

## Phase 5 — Recovery
- [x] Author dedicated Temporal hardened cluster backup/PITR and real suspended-workflow restore acceptance; owner passed at 27f03bf on 28 November 2026, including explicit schema migrations, encrypted backup and named WAL restore, frontend restart, resumed suspended workflow without repeated completed activity, historical result and cleanup. Non-fatal root group mapping warning remains. Independent disposable repository and restore volume; no production backup custody claim.
- [x] Author separate extended application image PITR overlay, extension catalogue and trigram restore query. Owner attempt at 27f03bf failed before execution with PowerShell parser error; corrected malformed validation and duplicated script content. Owner rerun passed at d4990b6 on 28 November 2026: extended image sha256:13df4cc27febe0c06d4b61bc5aa8e57025db7e176cd87a19aa9204321a415ac8, pgBackRest 2.60.1-1.pgdg12+1, encrypted full backup, WAL PITR, independent volume, restored five-extension catalogue and trigram query, 9.671001s observed recovery and cleanup. Non-fatal Docker ARG default and root group mapping warnings remain.
- [x] Author bounded generic PITR fixture, observed restore duration and encrypted restic wrong-password refusal. Owner restic acceptance passed at 872968d (image sha256:c907f4b76cf63e41517573a37b0319ff78b83db524aac3401a1cf54521d8f2a4, integrity, incorrect password refusal, exact restored hash, 1.2492453s observed restore); generic PITR owner acceptance passed at eb52007 with pgBackRest 2.60.1-1.pgdg12+1, encrypted full backup, named WAL recovery point preceding destructive transaction, independent restore volume, 8.7645416s observed recovery and cleanup. Non-fatal root group mapping warning requires production ownership review. Application and Temporal recovery fixtures passed as recorded above; production backup custody, source-owner consistency and recovery policy remain outstanding.
- [ ] pgBackRest separate app/Temporal DB backup/PITR; restic file/config/eligible volumes, separate protected target, no live DB directory copying or application S3 backup target.
- [ ] Independent recovery scripts, RPO/RTO, restore tests, crash recovery, cache rebuild, erasure replay, key recovery; evidence and runbooks.

## Phase 6 — Supporting infrastructure
- [x] Author isolated Pebble/Traefik ACME HTTP-01 issuance and certificate persistence fixture plus alias-header negative probe. Owner proxy acceptance passed at 3745bbd on 28 November 2026, including alias-header denial during apply/withdraw/reapply and cleanup. ACME failed before issuance because Docker internal network suppressed loopback management publication; separate bridge for loopback probes added while retaining internal challenge network. Owner rerun at 6223821 proved both HTTP-01 challenges, certificate issuance and trusted HTTPS; post-restart probe failed with no successful response. Added durable state checkpoint, proxy recreation and fresh loopback endpoint discovery; Owner rerun passed at 8023a9e on 28 November 2026: HTTP-01 issuance for both sites, trusted HTTPS, unknown SNI denial, persisted certificates with unchanged serials after proxy recreation and fresh loopback endpoint discovery, complete cleanup. Pebble image sha256:0c81f05db371f436c97fb894bd6d2ab8fc9c8e2ce40f8bef8a8e15941bcd75ef. Author opt-in short-validity ACME renewal fixture using Pebble 900-second certificates and Traefik v3.8.0 one-minute renewal checks (20-minute renewal window); verifies new serial, extended expiry, sampled trusted HTTPS and unchanged proxy start identity. Owner acceptance passed at 8463b9b on 28 November 2026: both short-validity certificates renewed before expiry with changed serials and extended expiry, continuous sampled trusted HTTPS, unchanged proxy identity and start time, and complete cleanup. Initial strict SNI rejection before issuance was expected. Accelerated fixture does not prove production renewal timing.
- [x] Author opt-in advanced S3 presigned method/expiry, metadata and multipart completion/abort fixture; owner passed at 27f03bf on 28 November 2026, including presigned method/expiry denial, metadata roundtrip, multipart completion/abort and cleanup, baseline scope denial, SMTP and restart persistence. Existing baseline remains default.
- [x] Author network-disabled Apache Jena OWL Micro/SHACL acceptance with checksum-verified distribution and bounded JDK container; owner acceptance passed at fc03485 using Apache Jena 6.3.0 with published SHA-512 verified and Java 21 image sha256:8ad118b146aa92da815b576441acd6b42b38236797ad0b6edc8c200b85bb0734. OWL Micro inference and positive/negative SHACL passed under network isolation; non-fatal Log4j hostname lookup error observed. Distribution signature, licence and production security review remain pending.
- [x] Author actual Traefik file-provider multi-site TLS, forwarded-header and route withdrawal/reapplication acceptance; no Docker socket or ACME connection. Owner at 872968d passed initial TLS routes and forwarded-header protection on Traefik 3.8.0 (sha256:00c9734983e74ae35a1fc18eaee9e9da13f3dde95c4e45b3b8c3b60e0dbd2d17); withdrawal failed (stale route returned 200). Native Linux tmpfs route publication and corrected HTTP alias-header configuration: owner acceptance passed at 93fd39e for apply, withdraw, reapply, trusted TLS, forwarded-header boundary and cleanup. Alias-header-specific and local ACME fixtures subsequently passed above; Coolify operational acceptance remains outstanding.
- [x] Author offline payment lifecycle, merchant isolation, idempotency and signed callback model fixture. Owner acceptance passed at bbc161a: offline transitions, merchant scope, idempotency and callback replay/tamper/expiry. Not Stripe interoperability or connector acceptance.
- [x] Owner acceptance passed at 9f422b7: signed S3 CRUD, invalid/anonymous rejection, authorised bucket read/write, explicit cross-bucket read/list/write/delete denial, unchanged protected object and absent denied write, SMTP capture, restart persistence and cleanup. SeaweedFS digest 7ca46aeae2f223b37e5d91593c17ab37738eec6df6ab69b48a0487f7643342b9; Mailpit digest 23a2ef85bc50853ab3093645d1d64679afd8887e89da5e48a88940c172591a4e. Exact release/security review, adapter parity and remaining S3 gates pending.
- [ ] SeaweedFS single-node local S3, repeatable buckets/credentials and same Storage adapter tests; production S3 configuration only.
- [x] Owner reported OIDC, HTTP fault simulation, DNS and local TLS acceptance passed at baseline 9e8be93; exact commands/evidence remain in the fixture references. No Coolify or ACME acceptance implied.
- [ ] Local DNS/CA/ACME and Site Hosting multi-site route/TLS reconciliation.
- [ ] SMTP/OIDC/API/fault fixtures, Stripe sandbox and offline simulator; connector implementation coordinated with artefact owners.
- [ ] Isolated Apache Jena bounded ontology/SHACL, selected processing/conditional collaboration and solver facilities; verify exact builds and licences.

## Phase 7 — Observability
- [x] Author local resource pressure observation and optional bounded systemd polling unit. Correct shell threshold default expansion; owner execution, host IAM and actual alert delivery pending.
- [x] Author root-only local resource/time observation CLI; unknown statuses retained for unverified authentication, backups and application readiness. Host IAM integration and alerts remain outstanding.
- [ ] Bounded logs, resource metrics, qualified readiness/time quality, alerts and optional collection/tracing profiles.
- [ ] Operator access exclusively explicitly authorised host super-admins; no tenant business browsing. Optional GUI never prerequisite for recovery.

## Phase 8 — Acceptance
- [ ] Execute A01–A12 locally; record unresolved/failed gates, production-specific differences, deployment/recovery instructions and resource budgets.
- [ ] Agree platform MVP separately; verify integrated user journeys and obtain explicit owner approval before production provider account/activation. Run production-specific acceptance afterwards.

Existing technical documents remain the current local command/fixture references; historical acceptance claims are not newly verified. No assistant test/build execution; CI or owner validates.

## Consolidated infrastructure reconciliation — email

Retain the existing synthetic Mailpit installation and include the approved Zoho CPaaS transactional reference route in shared environment definitions, guarded live acceptance and production activation. Complete account/region and provider assurance, sender DNS, independently scoped credentials, network policy and Mailer live-mode acceptance before enabling. See [email provider selection and activation](docs/EMAIL-PROVIDERS.md). No live provider change is required for the existing PostgreSQL search upgrade.

## Logistics contract faults and open reconciliation

Recorded 24 December 2026. Authority: the [Logistics public contract](https://github.com/nuxt-layers/logistics/blob/master/CONTRACT.md), whose *Outstanding reconciliation* table lists provider gaps. It is a target contract: nothing is implemented, tested or type-checked. An affected mode holds or refuses until its gap closes.

Faults found while preparing the contract and corrected before merge:

- [x] Setting keys and permission names in the conceptual design did not fit the platform patterns.
- [x] The conceptual design did not record Policy consumption, estimates over proposed legs or the consumer evidence projection.
- [x] Audit definition families and capture tiers were missing.
- [x] Checkout's published `FulfilmentPort` was missed; the contract now satisfies it.
- [x] Carrier callbacks were specified as raw provider requests instead of Integrations evidence delivery.

Found after merge and corrected:

- [x] `obligations.party` relied on Party's facet, which is published for Subscription only; it now answers `unknown` and Party is listed as outstanding.
- [x] An unset `default-origin` left Checkout delivery options undefined; they now report `unavailable`.

Open, needing change or agreement outside the contract:

- [ ] Order: unit codes on obligation lines and a read admitting Logistics.
- [ ] Party: a party fact read admitting Logistics.
- [ ] Warehouse: physical readiness and handover reads.
- [ ] Facility: passage eligibility.
- [ ] Employment, Workforce Scheduling and Verification: engagement, shift and qualified findings.
- [ ] Task: task assignment.
- [ ] IAM Integration: reconciled caller and decision ports; the host binds the member ports.
- [ ] Infrastructure: the catalogue has no key-custody resource, which Logistics declares.

## Existing installation upgrade and production equivalence

Use [the staged Desktop upgrade](docs/DESKTOP-UPGRADE.md) for the application PostgreSQL candidate. Inventory before changes; preserve project/volume/credential identities. Reconcile remaining production topology, provider releases, control-plane Redis/Valkey compatibility, controlled Temporal schema upgrades, proxy ownership, maintenance runtime and acceptance-only services using independently reviewed candidates. Do not infer production readiness from local provisioning.
See [installation baseline and reconciliation boundaries](docs/INFRASTRUCTURE-BASELINE.md) for the reviewed release candidates and ordered remaining provider transitions.

## Events contract faults and open reconciliation

Recorded 24 December 2026. Authority: the [Events public contract](https://github.com/nuxt-layers/events/blob/master/CONTRACT.md), whose *Not yet resolvable* table is the current list of open gaps. It is a target contract: nothing is implemented, tested or type-checked. An affected feature stays unavailable until its gap closes.

Faults found while preparing the contract and corrected before merge:

- [x] Error categories differed from the Error Normalisation vocabulary.
- [x] The restriction detail type conflicted with its input type, the permission type was undeclared and series preview could not preview cancellation.
- [x] Setting keys in the conceptual design did not fit Configuration's key pattern.
- [x] Asset was recorded as publishing no restriction read; its published `listRestrictions` is now mapped.
- [x] Content Security verdicts and Integrations inbound evidence had no mapping.

Open, needing change or agreement outside the contract:

- [ ] Facility: space qualification and restrictions are published only in the Booking-facing facet, which does not name Events as a caller.
- [ ] Integrations: outbound provider operations are published only in the Booking-facing facet.
- [ ] File Library and Content Security: no published operation resolves a file reference to a usability verdict.
- [ ] Attendance: the activity source port passes no tenant or caller.
- [ ] IAM Integration: combined caller and decision ports are not published for Events; the host binds the member ports.
- [ ] Booking: its contract still records the Events provider version as unpublished.
- [ ] Checkout: its reconciliation expects Events proposal and result mappings; Events owns no offer, price or commitment and provides neither.

## Payment Gateway contract faults and open reconciliation

Recorded 24 December 2026. Authority: the [Payment Gateway public contract](https://github.com/nuxt-layers/payment-gateway/blob/master/CONTRACT.md), whose §14 is the current list of open gaps. It is a target contract: nothing is implemented, tested or type-checked. An affected operation is refused until its gap closes.

Faults found in the first version of the contract and corrected before merge:

- [x] Four event names differed from the conceptual design.
- [x] The scheduled task shape differed from the platform `{ name, every, run }` shape.
- [x] No way to select a customer return target.
- [x] Operations subject to policy approval could not carry the approval evidence; void and cancel did not require a reason.
- [x] HTTP encoding, provider adapter inputs for methods, mandates and information hand-off, and embedded component properties were incomplete.

Open, needing change or agreement outside the contract:

- [ ] Party: representation check carries no money amount or qualification.
- [ ] Verification: no payment qualified-finding facet.
- [ ] Integrations: no adapter registration facet or payment observation schema.
- [ ] IAM Integration: mapping of step-up to `assurance_required` unconfirmed.
- [ ] Order and Checkout: partial contracts; Checkout does not declare payment options or information hand-off consumption.
- [ ] Billing: own intent and receipt shapes need a Billing-owned mapping.
- [ ] Accounting: its contract expects Gateway to call into it; Gateway instead expects Accounting to read its events and evidence.
- [ ] Subscription: facet refund has no procedure field; three scope kinds are refused.
- [ ] Scheduler: source-owned handler bindings are not declared.
- [ ] Booking: its payment verification port needs a Booking-owned mapping from the Booking facet.
- [ ] Infrastructure: catalogue secret custody, key custody and controlled provider egress for every target before live payment composition.

## Checkout contract faults and open reconciliation

Recorded 24 December 2026. Authority: the [Checkout public contract](https://github.com/nuxt-layers/checkout/blob/master/CONTRACT.md), whose §10 records provider reconciliation. It is a target contract: nothing is implemented, tested or type-checked.

Faults found in the first version of the contract and corrected before merge:

- [x] The background task schedule could not express sweep intervals under one minute.
- [x] The state table let an abandoned session reopen.
- [x] A zero-price proposal had no way to carry its quote, and digest calculation was undefined.
- [x] Export field names and layout, contact field names, the handling of provider and policy results and the English message catalogue were missing.
- [x] Guest retry permission and parts of the Subscription facet projection were unclear.

Reconciled with providers published after the first version ([Checkout #6](https://github.com/nuxt-layers/checkout/pull/6)):

- [x] Payment Gateway: payment options, payment operations and the information hand-off are mapped to a target adapter.
- [x] Logistics: delivery options use the adapter its contract offers; collection and appointment options come from the service owner.
- [x] Shopping Basket: the optional checkout lookup has a declared Checkout answer.

Open, needing change or agreement outside the contract:

- [ ] Order: submission of a confirmed purchase, read-back and cancellation request are unpublished.
- [ ] Order or Billing: no published grant of authority to collect payment, so paid routes stay unavailable.
- [x] Pricing: a target binding for quotes and promotion holds is published; an accepted implementation is still required.
- [ ] Product, Marketplace, Verification and Party: eligibility and representation interfaces are incomplete.
- [ ] Legal Compliance and Privacy: purchase disclosure and retention projections need confirmation.
- [ ] Enrolment, Membership and Course: proposal and result mappings are unpublished. Events is neither a proposal source nor a commitment owner.

## Export contract faults and open reconciliation

Recorded 24 December 2026. Authority: the [Export public contract](https://github.com/nuxt-layers/export/blob/master/CONTRACT.md). It is a target contract: nothing is implemented, tested or type-checked. Export needs no infrastructure.

Faults found in the earlier partial contract and the conceptual design, and corrected before merge:

- [x] The contract covered only document, workbook and visual generation through two operations.
- [x] The design's string limit also applied to text inside Rich Text trees, which follows Rich Text's limits.
- [x] The design did not say whether an empty infrastructure declaration could be published.
- [x] The decimal digit limit, row and column size unit, unsupported-style rule and performance image sizes were missing.
- [x] There was no mapping from the legacy rendering operations or guidance for the Publisher and Reporting adapters.

Open, needing change or agreement outside the contract:

- [ ] Publisher: its capability declaration still records Export as unpublished.
- [ ] Publisher: its file-generator port cannot pass locale, formula mode, date mode or raster settings, and its workbook and whiteboard need a Publisher-owned mapping.
- [ ] Reporting: its contract and capability declaration still record Export as unpublished.
- [ ] Reporting: its single representation-loss flag needs a Reporting-owned mapping to Export's named approvals.
- [ ] Rich Text: its contract still records Export's contract as not published.
- [ ] Rich Text: `validateRichTextTree`, which Export depends on, is not implemented.

## Federation contract faults and open reconciliation

Recorded 24 December 2026. Authority: the [Federation public contract](https://github.com/nuxt-layers/federation/blob/master/CONTRACT.md), whose §19 is the current list of open items. It is a target contract: nothing is implemented, tested or type-checked. An item blocks the named operation in production, not independent development.

Faults found while preparing the contract and corrected:

- [x] The design required Ed25519 transport signatures through Cryptographic, which published no such profile. The design and Cryptographic's contract now provide `ed25519-transport-v1`.
- [x] Accepted records did not identify their origin, so a consumer could not check eligibility.
- [x] The content screening port was a placeholder rather than Content Security's published interface.
- [x] First contact, sender identification, manifest signing, key rotation, collection destinations and the route for public replies were unstated.

Open, needing change or agreement outside the contract:

- [ ] Moderation: only a Comments Engine binding is published; no general referral and decision interface.
- [ ] Verification: only a Comments Engine binding is published; no general issuer finding interface.
- [ ] IAM Integration: scoped resolution is a target addition without a capability declaration; group scope unconfirmed.
- [ ] Audit, Privacy, Legal Compliance and Configuration: contracts are targets; binding adapters are unproved.
- [ ] Site Hosting and Integrations: no general interface; needed only where those options are selected.
- [ ] Policy authority: no accepted provider.
- [ ] Search: its contract still says Federation publishes none, and its declaration requires Federation as unpublished.
- [ ] Publishing domains: no projection schema is published by Assessment, Course, Events, Job, Marketplace, Product or others.
- [ ] Cryptographic: the acceptance test specification still names exactly seven profiles, and the security review does not cover the new one.

## Integrations contract faults and open reconciliation

Recorded 25 December 2026. Authority: the [Integrations public contract](https://github.com/nuxt-layers/integrations/blob/master/CONTRACT.md), with the list kept in its [plan](https://github.com/nuxt-layers/integrations/blob/master/PLAN.md). It is a target contract: nothing is implemented, tested or type-checked. An affected operation is refused until its item closes.

Faults found in the first version of the contract and corrected:

- [x] Time assurance was expected from Clock, which reports none; the host now supplies it.
- [x] Setting declaration was modelled as a run-time call, and setting keys did not meet Configuration's key format.
- [x] Permission names did not meet the `resource:action` form that Authorisation registers.
- [x] Search was modelled as accepting pushes; it pulls from a source.
- [x] Privacy, Policy and Workflow calls lacked identifiers those providers require.
- [x] Provider bindings did not say which published operation fills each host port.

Open, needing change or agreement outside the contract:

- [ ] IAM Integration: the shared resource shape requires a tenant and owning group, so installation-scoped actions are denied.
- [ ] IAM Integration: no capability declaration is published.
- [ ] Payment Gateway: its contract reports no adapter registration facet or payment observation schema; confirm that Integrations' `contributions` satisfies it.
- [ ] Asset: its port has an `authenticate` operation with no counterpart in Integrations.
- [ ] Accounting, Inventory, Reviews, Location, Workflow, Billing and other consumers: each binds its own port to Integrations in its own package.
- [ ] API Gateway: the callback ingress contract is outstanding.
- [ ] Audit and Configuration: they can optionally use Integrations, which requires them. The architecture rule on optional cycles is open.
- [ ] Infrastructure: catalogue secret custody and restricted provider egress for every target, with HTTPS callback ingress, an isolated adapter runtime and protected temporary staging where those options are selected.
