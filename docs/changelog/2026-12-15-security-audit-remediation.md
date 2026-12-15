---
date: 2026-12-15
type: fix
scope: deps/security
summary: Remediate December 2026 dependency advisories in all services and close the social-api Dependabot/audit gaps
breaking: false
adr: -
contracts: -
---

# Remediate December 2026 dependency advisories across all services

## Change

- `services/event-broker/mix.lock`: plug 1.20.4 → 1.20.6, bandit 1.15.0 → 1.16.0,
  hpax 1.1.0 → 1.1.1, decimal 3.2.0 → 3.2.1, websock 0.5.3 → 0.5.4.
- `services/chat-service/mix.lock`: phoenix 1.8.17 → 1.8.19, phoenix_ecto → 4.7.1,
  plug → 1.20.6, bandit → 1.16.0, hpax → 1.1.1, decimal → 3.2.1, websock → 0.5.4.
- `services/social-api/mix.lock`: same upgrades as Chat, plus ecto/ecto_sql → 3.15.0
  (postgrex stays 0.22.4, pinned by the existing `~> 0.22.0` constraint; not advisory-affected).
- `bun.lock`: transitive `ws` 8.22.1 → 8.23.2 (via happy-dom; dev/test dependency only).
- `.github/dependabot.yml`: add the missing `mix` ecosystem entry for
  `/services/social-api` (group `social-mix-minor-patch`). Social had no Dependabot
  coverage, which is why its lockfile lagged the other services.
- `scripts/ci/check-audits.py`: add `services/social-api` to the default
  `HEX_SERVICES` list so `check-audits.py all` covers every Elixir service.

This supersedes the narrowly scoped Dependabot PRs #89 (broker plug only),
#90 (Chat phoenix only), and #91 (Bun group without the `ws` transitive fix):
all three services are now updated together, and the `ws` advisory is fixed
in `bun.lock` directly.

## Why

The Security workflow on `main` went red on 2026-12-09 from the `ws` advisory
GHSA-37g9-w4hg-h9qr (high; vulnerable `< 8.23.0`), and new Hex advisories
published afterwards (`decimal` EEF-CVE-2026-137152; `hpax`
EEF-CVE-2026-129527, EEF-CVE-2026-139970, EEF-CVE-2026-144493) made every
service's Hex audit fail. The same lockfile update also carries the
phoenix and plug security fixes (phoenix CVE-2026-121807, fixed in 1.8.18;
plug CVE-2026-130409 and CVE-2026-135639, fixed in 1.20.5 — this change
lands phoenix 1.8.19 and plug 1.20.6, which include both), with
bandit/websock bumped alongside hpax/plug within their existing
constraints. Dependabot's per-service PRs fixed one service at a
time and could not turn the Security workflow green on their own.

## Verification

- `python3 scripts/ci/check-audits.py all` — OK: `bun audit` clean,
  `mix hex.audit` clean for event-broker, chat-service, and social-api
  (social-api is now in the default service list).
- `services/event-broker`: `mix format --check-formatted`,
  `mix compile --warnings-as-errors`, `mix test` — 109 passed.
- `services/chat-service`: same commands — 151 passed.
- `services/social-api`: same commands — 20 passed.
- Web: `bun install --frozen-lockfile`, `bun run typecheck`, `bun run test`
  (10 passed), `bun run build:web` — all pass.

Tests ran against the local PostgreSQL 18.6 compose service. CI on the pull
request is the remaining gate.

## Follow-ups

- Close or let Dependabot rebase PRs #89–#91 once this change lands;
  their content is superseded here.
- Repository hygiene (branch cleanup, fork sync, auto-delete on merge) was
  performed outside this commit; see the next-steps plan.
