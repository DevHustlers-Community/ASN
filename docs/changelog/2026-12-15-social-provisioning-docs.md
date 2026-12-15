---
date: 2026-12-15
type: docs
scope: social
summary: Document Social provisioning endpoint and relay status across READMEs, roadmap, and plan
breaking: false
adr: -
contracts: -
---

# Document Social provisioning and relay status

## Change

- `services/social-api/README.md`: status and implemented-slice list now
  include the provisioning endpoint and the outbox relay; follow-ups
  shrink to the remaining `user.*` events, broker credential seeding, and
  the Phase 3 e2e; runtime versions synced (Phoenix 1.8.19, Ecto 3.15,
  Bandit 1.16).
- Root `README.md`: Social status line mentions provisioning and relay.
- `ROADMAP.md`: provisioning + relay moved to Done (Phase 2 first slice);
  Next item 1 now covers only the remaining lifecycle events.
- `docs/development/next-steps-plan.md`: Phase 2 status note records what
  landed and what remains (lifecycle events, credential seeding, e2e).

## Why

The provisioning/relay change altered service behavior, contracts, and
commands; AGENTS.md §6.6 requires docs in the same change, and the
roadmap/plan must not keep claiming landed work as pending.

## Verification

- `python3 scripts/ci/check-links.py` — relative documentation links OK.
- `python3 scripts/ci/check-changelog.py --all` — change records OK.
- No code changes in this commit.

## Follow-ups

- Seed the Social producer credential in `broker_db` and extend the e2e
  harness with a Social-produced event (next-steps plan Phase 3).
