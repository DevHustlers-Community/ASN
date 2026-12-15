# Next Steps Plan (2026-12-15)

Sequenced execution plan for the work after `upstream/main` at `2b755d8`
(merge of PR #88, 2026-12-09). This plan orders the items already tracked in
[`ROADMAP.md`](../../ROADMAP.md) and architecture §9
([`architecture-and-schema.md`](../architecture/architecture-and-schema.md))
into executable phases with entry gates, concrete first actions, and exit
criteria. It does not change any boundary, contract, or decision by itself:
phases that depend on an open decision stop at that decision's ADR.

## Snapshot when this plan was written

| Area | State |
|---|---|
| Event broker | v1 complete (publish/fan-out, claim/lease, ack/nack/extend, dead-letter, retention, HTTP edge, metrics). |
| Chat service | Scaffold, contract slice 1, transactional outbox + relay, devices context, REST auth (ADR 0016), KeyPackage **upload only** (ADR 0017; claim deferred). No conversations/messages runtime, no blocks context, no rate limiting (only the 429 error-code mapping exists). |
| Social API | Internal slice only: `create_user` writes a `user.created` outbox event; M2M-protected `GET /internal/v1/users/:user_id/authorization`. No provisioning endpoint, no other `user.*` events, no outbox relay. |
| Web | Scaffolding + design system. No API integration (no generated client). |
| Moderation / mobile / admin | Not scaffolded. |
| Open PRs at snapshot | #89 (broker plug), #90 (Chat phoenix), #91 (Bun group) — all Dependabot, all `UNSTABLE` on Security. Superseded by Phase 0 below. |
| Open issues | None on upstream; issues are disabled on the HMH-3080 fork. `ROADMAP.md` is the de facto backlog. |

## Phase 0 — Security remediation (done in the accompanying PR)

**Problem.** Security workflow red: `ws` GHSA-37g9-w4hg-h9qr (high) on
`main` since 2026-12-09; new Hex advisories (`decimal` EEF-CVE-2026-137152,
`hpax` EEF-CVE-2026-129527 / 139970 / 144493) then failed every service's
Hex audit. The phoenix/plug bumps in the same update also carry their own
security fixes (phoenix CVE-2026-121807; plug CVE-2026-130409 and
CVE-2026-135639). Root causes beyond the advisories: `.github/dependabot.yml` had
**no entry for `/services/social-api`** (its lockfile lagged: postgrex 0.22.4
vs 0.23.0, ecto_sql 3.14.0 vs 3.15.0), and `scripts/ci/check-audits.py`'s
default `HEX_SERVICES` omitted social-api.

**Done.**

- All three `mix.lock` files updated together: phoenix 1.8.19, plug 1.20.6,
  bandit 1.16.0, hpax 1.1.1, decimal 3.2.1 (see the 2026-12-15 changelog).
- `bun.lock`: transitive `ws` 8.22.1 → 8.23.2 (fixed in `>= 8.23.0`).
- `dependabot.yml`: added the missing social-api `mix` entry
  (`social-mix-minor-patch`, weekly Monday 04:00 Africa/Cairo, same shape
  as the other services).
- `check-audits.py`: social-api added to the default `HEX_SERVICES`.

**Exit criteria (verified locally).** `check-audits.py all` clean;
broker 109, Chat 151, Social 20 tests pass; web typecheck/test/build pass.
Remaining gate: green CI on the PR, then close/rebase #89–#91 as superseded.

## Phase 1 — Repository hygiene (done alongside Phase 0)

**Problem.** 37 local branches, 34 fork branches, 12 upstream branches;
almost all merged and undeleted because `delete_branch_on_merge` was off,
plus six prunable stale worktrees and a fork `main` 31 commits behind.

**Done.**

- Fork `main` synced to upstream (`2b755d8`); local `main` fast-forwarded.
- `delete_branch_on_merge=true` set on both `HMH-3080/ASN` and
  `DevHustlers-Community/ASN`.
- Deleted 33 fork branches, 33 local branches, and 8 upstream branches
  (merged Dependabot heads + orphan `fix/broker-warning-as-errors`), each
  verified as an ancestor of `upstream/main` (`git merge-base
  --is-ancestor`) before deletion. The one non-ancestor fork branch,
  `fix/auth-keypackage-remediation` (closed PR #80, superseded by merged
  PR #81), was verified with `git cherry` (8 of 9 patches already upstream;
  the 9th was a Bun deps reapply since overtaken by Dependabot).
- `git worktree prune` removed six stale `/tmp/opencode/*` worktrees.
- Kept intentionally: local `feat/social-api-elixir-adr` is checked out in
  the primary `~/IdeaProjects/ASN` worktree; delete it there when that
  worktree is retired (its remote ref is already deleted).

**Exit criteria.** `git branch -a` shows only `main`, the Phase 0 branch,
the three Dependabot PR branches (#89–#91, until they close), and the kept
checked-out branch above.

## Phase 2 — Social account provisioning and outbox relay

Depends on: Phase 0. Contract-first (AGENTS.md §6.4); no ADR needed —
ADR 0016 already specifies the Auth0 Action that injects the namespaced
`user_id` claim, and ADR 0018 settles the Social runtime.

**Status (2026-12-15):** first slice landed — provisioning contract
(`POST /internal/v1/users`, M2M `social:users:write`, idempotent on
`auth0_sub`), endpoint implementation, and `AsnSocial.Events.Relay`
publishing `user.created`. Remaining in this phase: the other `user.*`
lifecycle events and contracts when their transitions are implemented
(no payloads invented ahead of them), seeding the Social producer
credential in `broker_db`, and the broker-acceptance e2e (Phase 3).

1. **Contract.** Extend `contracts/openapi/social-api.yaml` with the
   provisioning endpoint(s) and keep the Swagger viewer in sync; add
   `contracts/events/social/` schemas for the remaining `user.*` events
   (today only `user.created.v1` exists) in `contracts/VERSIONING.md` order.
2. **Provisioning.** Service-layer account creation driven by the Auth0
   Action contract: idempotent on the provider subject, writes the user row
   and its outbox event in one transaction (extend `AsnSocial.Accounts` /
   `AsnSocial.Events.UserEvents`, which today only build `user.created`).
3. **Relay.** Add `AsnSocial.Events.Relay` mirroring Chat's
   `services/chat-service/lib/asn_chat/events/relay.ex` (poll outbox →
   publish to broker → mark published) and wire it into the application
   supervision tree only after its tests pass.
4. **Tests.** Unit tests in social-api; integration against real PostgreSQL;
   contract tests for the new endpoint/events; relay test that a created
   user appears as a broker delivery (extend `tests/e2e/broker-relay.sh`
   pattern rather than inventing a new harness).

**Exit criteria.** A provisioned user produces a consumable `user.created`
delivery end-to-end (Social outbox → broker → claim), with the OpenAPI and
event contracts merged first.

## Phase 3 — Chat production authorization and projection consumer

Depends on: Phase 2 (needs real `user.*` deliveries to consume).

1. **M2M token provider.** Adapter selection is already settled by the
   ADR 0016 implementation: production defaults to
   `AsnChat.Authorization.SocialClient` (`config/runtime.exs` selects it in
   `:prod`, the config fallback is also `SocialClient`, and selecting
   `DevAdapter` outside dev/test raises at boot; `DevAdapter` is wired only
   in dev/test config). What remains is the token source:
   `SocialClient` today reads a static `m2m_token` (`ASN_M2M_TOKEN`), though
   it already accepts a `fun/0` token source. Add a short-lived
   client-credentials token provider behind that seam (cache until shortly
   before expiry, fail closed), and update the stale `SocialClient`
   moduledoc, which still calls the Social endpoint a follow-up although
   the route now exists.
2. **Projection consumer.** `AsnChat.Accounts` exposes only `lock_user/2`;
   nothing populates `chat_users`. Add a broker consumer that applies
   `user.*` events idempotently: deduplicate on `event_id`, reject stale
   `aggregate_version`, ack only after the projection write commits
   (at-least-once semantics; never exactly-once).
3. **Tests.** Consumer unit tests (duplicate and out-of-order events),
   Social → broker → Chat integration test against real PostgreSQL,
   failure path: broker restart / consumer lag must not weaken the
   per-request authoritative authorization check.

**Exit criteria.** In production config, an authenticated Chat request is
authorized against Social with a real M2M token, and a newly provisioned
user is projected into `chat_users` without manual seeding.

## Phase 4 — Chat abuse controls and block propagation

Depends on: Phase 3. **Gate: ADR required** for block/ban propagation
semantics (architecture §9 item 5: freshness vs enforcement for blocks and
community removals is still open; account status/session revocation is
already settled by ADR 0016's per-request check).

1. ADR first: propagation model, freshness bound, and fail-closed/open
   behavior per action (block, suspension, ban), following ADR 0016's
   "authoritative check is the floor" principle.
2. Service-level rate limits (ADR 0016 two-layer policy) as actual plugs /
   service enforcement — today only `429`/`rate_limited` exists in
   `error_json.ex`. (The per-device KeyPackage *upload* quota already
   exists: at most 100 unconsumed, unexpired packages per device by
   default; claim-side quotas are Phase 5 work, not upload caps.)
3. Social block events (contract first) and the Chat `blocks/` projection
   context, with tests for membership-removal and revocation races.

**Exit criteria.** Limits enforced server-side under load tests; blocks
propagate within the ADR's freshness bound and are covered by tests.

## Phase 5 — Chat KeyPackage claim

Depends on: Phase 4 (per ADR 0017 / ROADMAP: claim lands after blocks and
rate limiting). The `device_key_packages` unique index on
`(device_id, key_package_sha256)` is the foundation the future claim
depends on — no handover exists yet (`consumed_at` is never set);
implement the atomic
one-time claim (single transaction: select oldest eligible package,
mark claimed, return once) in `AsnChat.Devices` with concurrency tests
(parallel claims never receive the same package; revoked devices' packages
are never handed out). Endpoint contract first in `chat-api.yaml`.

## Phase 6 — Friendships, privacy, conversations, messages

Depends on: Phases 3–5; real MLS interop additionally gated by the E2EE
client library decision (§9 item 6, ADR 0007 selects MLS, library gate
open — `dev-opaque-v1` envelopes remain the development shape until then).

1. Friendships/privacy contexts with server-side authorization (client is
   never the authority).
2. Deterministic direct conversations; per-conversation sequence issuance
   via the documented `UPDATE conversations ... last_seq` serialization.
3. Opaque envelope send/history via REST with stable cursors (WebSockets
   later, live delivery only); read cursors/receipts.
4. Failure tests: revoked device mid-conversation, offline recipient,
   duplicate send_id retries.

## Phase 7 — Moderation TypeScript stack ADR and scaffold

**Gate: ADR required** (architecture §9 item 2). Decide HTTP framework
(Elysia/Hono), query layer (Drizzle/Kysely), migration tool, validation
strategy, and Bun→Node fallback criteria; then scaffold
`services/moderation-api` in the module shape from AGENTS.md §6 with its
own `moderation_db`. No product behavior beyond the ADR.

## Phase 8 — API client generation

**Gate: generator ADR.** Choose the OpenAPI generator, generate
`packages/api-client` (never hand-edit generated code), add a CI drift
check, then wire the web app to the generated client/types.

## Phase 9 — E2E harness hardening (can run alongside Phases 2–6)

Extend `tests/e2e/broker-relay.sh` (dedicated test databases, destructive-op
guards already in place) with: duplicate delivery, out-of-order
`aggregate_version`, broker restart during in-flight leases, and consumer
lag — the failure paths AGENTS.md §7 requires for new behavior.

## Parallel ADR track (start early; these gate later phases)

| Decision (architecture §9) | Blocks | Notes |
|---|---|---|
| 5. Block/ban/removal propagation | Phase 4 | ADR 0016 settles account status only. |
| 6. E2EE client library gate | Real MLS in Phase 6 | MLS selected (ADR 0007); no library chosen yet. |
| 7. Web E2EE parity timing | Web Phase 6 scope | Must never silently fall back to plaintext. |
| 2. Moderation TS stack | Phase 7 | Phase 0 branch does not affect it. |
| 9. Group key rotation / pre-join history | Group conversations | ADR 0014 is still **proposed**. |
| 16. UUIDv7 library per runtime | Cleanup only | All services carry placeholder `uuid_v7.ex` modules marked pending this decision. |
| 4, 8, 10, 11, 13, 15 | Broker scaling, device verification, backup, mobile SQLite, metadata visibility, report-evidence retention | No phase above may silently assume these. |

## Rules that apply to every phase

- Contract first, then code, then docs + changelog in the same change;
  every content commit carries a `docs/changelog/` record and trailer.
- One service, one database; cross-service effects only via REST or
  broker events. No plaintext chat content anywhere server-side.
- Verification per AGENTS.md §7 (format, compile `--warnings-as-errors`,
  `mix test` / Bun gates, contracts validation, changelog trailer check);
  never claim a test passed unless it ran.
