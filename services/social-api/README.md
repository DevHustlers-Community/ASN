# Social API

Elixir + Phoenix API-only + Ecto service that owns `social_db`.

**Status:** the first internal slice is implemented under
[ADR 0018](../../docs/decisions/0018-social-api-elixir-phoenix-ecto.md): users and
account status, the M2M-protected authorization endpoint required by Chat,
the idempotent M2M account-provisioning endpoint (keyed on `auth0_sub`),
transactional outbox storage, the `user.created` event, and the outbox
relay that publishes it to the broker. Public Social resource APIs and
remaining `user.*` events are follow-ups.

## Owns

- Accounts and Auth0 identity mapping.
- Profiles and privacy settings.
- Follows and platform-wide blocks.
- Posts, media metadata, comments, likes, reposts, and hashtags.
- Feed inputs, candidate selection, and ranking.
- Articles and revisions.
- Communities, roles, channels, invites, and community reports.
- Notifications, plans, subscriptions, feature flags, and account deletion.
- Activity calendar and login streaks.

## Does not own

- Friendships, conversations, messages, or chat devices.
- Moderation reports, cases, appeals, or staff audit logs.
- The event log or any other service's database.

## Runtime and layout

- Elixir 1.20.4 / OTP 29.1.2.
- Phoenix 1.8.19 in API-only mode: no HTML, LiveView, or asset pipeline.
- Ecto 3.15 / Postgrex 0.22.
- PostgreSQL 18.6 locally.
- Bandit 1.16.
- OTP application `:asn_social`; root module `AsnSocial`; web module
  `AsnSocialWeb`.

Layout:

```text
services/social-api/
├── config/
├── lib/
│   ├── asn_social/
│   │   ├── application.ex
│   │   ├── repo.ex
│   │   └── <context>/
│   └── asn_social_web/
├── priv/repo/migrations/
├── test/
└── mix.exs
```

Domain contexts own business rules, authorization, transactions, and queries.
Controllers map HTTP to context calls and remain thin.

## Boundaries

- REST only, documented in `contracts/openapi/social-api.yaml`.
- Emits `user.*`, `community.*`, `channel.*`, `member.*`, and
  `subscription.*` events; consumes `friendship.*` for `friend_edges`.
- Never reads or writes `chat_db`, `moderation_db`, or `broker_db`.
- Business changes and outbox events commit in the same `social_db` transaction.
- Private community content never reaches public feeds, search, trends,
  notifications, or global reposts; enforce one visibility policy at every read
  and materialization boundary.

## Performance and query rules

ADR 0018 makes query optimization a service contract:

- Keyset/cursor pagination with bounded page sizes for feeds, timelines, search,
  and other large or volatile collections.
- Select only required columns and return minimal DTOs; avoid loading large text,
  JSON, or binary fields for list endpoints.
- Add indexes with the migration that introduces each critical access path and
  verify them with query plans on representative data volumes.
- Prevent N+1 queries with explicit joins or batched preloads; measure row
  multiplication before choosing a strategy.
- Separate feed candidate selection from ranking; begin with bounded SQL
  candidate queries and benchmark before adding infrastructure.
- Keep counters asynchronously maintained and rebuildable.
- Configure bounded pools, query/request timeouts, and telemetry for query
  duration, pool queue time, errors, and endpoint latency.
- Record throughput, p95/p99 latency, CPU, memory, and query-plan evidence before
  changing partitioning or scaling strategy.

## Implemented internal slice

1. Phoenix API-only/Ecto application with CI.
2. `social_db` users/account-status migration, constraints, and indexes.
3. Social OpenAPI contract for health/readiness, M2M-protected authorization,
   and M2M account provisioning.
4. Auth0 JWT/M2M verification with JWKS rotation and scope enforcement.
5. Transactional outbox storage and the `user.created` payload contract.
6. Real-PostgreSQL tests for account creation, atomic outbox writes, API
   authorization, and the authorization primary-key query plan.
7. `POST /internal/v1/users` provisioning (M2M `social:users:write`),
   idempotent on `auth0_sub`: 201 on first creation, 200 on replay, 409 on
   username conflict, 422 on validation errors. Privileged account fields
   are rejected at the HTTP layer and stripped at the service layer, so
   provisioned accounts always start `active`.
8. Outbox relay (`AsnSocial.Events.Relay`, same producer contract as Chat)
   publishing committed rows to the broker in per-aggregate version order;
   disabled in tests, where it is exercised by direct invocation with an
   injected HTTP client.

## Local development

```bash
mix deps.get
mix ecto.setup
mix phx.server
```

The API listens on `http://localhost:4001`. Development uses a gitignored local
RSA key. Mint an M2M token for Chat with:

```bash
mix asn_social.dev_token --client-id chat-service
```

Production requires `SOCIAL_DATABASE_URL`, `SECRET_KEY_BASE`, and the
`ASN_SOCIAL_AUTH_*` issuer/audience/JWKS configuration. Missing JWKS fails closed.
The relay publishes to `BROKER_BASE_URL` with the `BROKER_SERVICE_TOKEN`
producer credential for this service (seeded in `broker_db` by operations,
same pattern as Chat); the relay tick/timeout are `:asn_social,
:events_relay` configuration.

## Follow-ups

- Remaining `user.*` lifecycle events (`user.updated`, `user.status_changed`,
  deletion lifecycle) and their contracts, added when those transitions are
  implemented.
- Seed the Social producer credential in `broker_db` and extend the e2e
  harness to prove a provisioned user is broker-accepted end to end.
- Social → broker → Chat projection E2E (next-steps plan Phase 3).

## Tests

Run from the service directory:

```bash
mix format --check-formatted
mix compile --warnings-as-errors
mix test
```

Database tests use a real PostgreSQL instance and Ecto Sandbox. Critical query
paths also require index/query-plan tests and feed/timeline load tests.
