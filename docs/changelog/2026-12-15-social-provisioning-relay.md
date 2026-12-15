---
date: 2026-12-15
type: feat
scope: social
summary: Add idempotent Social provisioning endpoint and outbox relay publishing user.created
breaking: false
adr: -
contracts: contracts/openapi/social-api.yaml
---

# Add Social provisioning endpoint and outbox relay

## Change

- Contract first: `contracts/openapi/social-api.yaml` gains
  `POST /internal/v1/users` (M2M scope `social:users:write`) with
  `ProvisionUserRequest` / `ProvisionedUser` schemas and 400/409/422
  Problem responses beside the existing 401/403/503. The Swagger viewer
  loads this file dynamically, so the rendered documentation stays in
  sync with no viewer change.
- `AsnSocial.Accounts.provision_user/2`: idempotent on `auth0_sub` —
  first call creates the user and its `user.created` event in one
  transaction (`:created`), replays (including a concurrent caller losing
  the unique-index race) return the existing user (`:existing`) with no
  second event. Only identity/profile fields are accepted; status,
  session cutoffs, and deletion fields are stripped, so provisioned
  accounts always start `active`. `User.provisioning_view/1` is the
  response DTO.
- `AsnSocialWeb.Controllers.UsersController#create`: 201 on creation,
  200 on replay, 400 on unknown/privileged fields, 409 when the username
  belongs to a different subject, 422 with per-field errors. The M2M plug
  now takes a per-operation `scope:` (provisioning pipeline requires
  `social:users:write`; the authorization pipeline keeps the configured
  read scope).
- `AsnSocial.Events.Relay`: publishes committed outbox rows to the
  broker under the same producer contract as Chat (ADR 0008 §5) —
  per-aggregate version order, retryable vs rejected classification,
  identical-content retries. `Outbox.unpublished/1` added with the same
  ordering query as Chat. The relay is wired into supervision behind
  `:asn_social, :events_relay` config and disabled in the test sandbox,
  matching Chat.

## Why

Next-steps plan Phase 2: the Auth0 Action needs a Social endpoint to
provision accounts against (ADR 0016), and `user.created` events sitting
in the outbox are useless until the relay publishes them. The endpoint
is keyed on the existing unique `auth0_sub` column, so Auth0 retries are
safe by construction.

## Verification

- `contracts/openapi/social-api.yaml` passes
  `scripts/contracts/validate.py --base-ref upstream/main`.
- Social: `mix format --check-formatted`,
  `mix compile --warnings-as-errors`, `mix test` — 42 passed
  (20 pre-existing + 5 provisioning context + 8 provisioning API + 8 relay
  + 1 unboxed provisioning race test).
- `python3 scripts/ci/check-links.py` and
  `python3 scripts/ci/check-changelog.py --all` pass.

Not yet verified: broker acceptance of a Social-produced event with a
real producer credential. That needs the Social credential seeded in
`broker_db` (operations) and an e2e extension; tracked as follow-ups
below and in the plan (Phase 3).

## Follow-ups

- Seed the Social producer credential in `broker_db`; extend the e2e
  harness to prove broker acceptance of a provisioned user.
- Remaining `user.*` lifecycle events and contracts when their
  transitions are implemented.
