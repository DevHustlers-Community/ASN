---
date: 2026-12-15
type: docs
scope: development
summary: Add the sequenced next-steps plan with phase gates and exit criteria
breaking: false
adr: -
contracts: -
---

# Add sequenced next-steps plan

## Change

- Add `docs/development/next-steps-plan.md`: a snapshot of the project at
  `upstream/main` `2b755d8`, followed by ordered phases — Phase 0 security
  remediation and Phase 1 repository hygiene (both completed alongside this
  change), Phase 2 Social provisioning + outbox relay, Phase 3 Chat
  production authorization + projection consumer, Phase 4 abuse controls
  and block propagation (ADR-gated), Phase 5 KeyPackage claim, Phase 6
  friendships/conversations/messages, Phase 7 Moderation stack ADR,
  Phase 8 API client generation, Phase 9 e2e hardening — each with entry
  dependencies, concrete first actions tied to existing files, and exit
  criteria. A parallel ADR track table maps the still-open architecture
  §9 decisions to the phases they block.
- Index the plan in `docs/development/README.md` and link it from the
  `ROADMAP.md` Next section. `ROADMAP.md` keeps the feature order; the
  plan adds sequencing, gates, and file-level starting points.

## Why

The backlog lived only as the ROADMAP checkbox list plus architecture §9.
Executing the next steps in order needed one document that states what is
already done (including the non-code hygiene work that no commit shows),
what blocks what, and what "done" means per phase, without inventing
decisions that still belong in ADRs.

## Verification

- `python3 scripts/ci/check-links.py` — run locally after adding the plan:
  relative documentation links OK.
- `python3 scripts/ci/check-changelog.py --all` — records valid.
- No code, contract, or configuration behavior changes in this commit.

## Follow-ups

- Execute Phase 2 (Social provisioning contract) as the next PR.
- ADR for block/ban propagation before any Phase 4 implementation.
