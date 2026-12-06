# Roadmap — AfroJam Companion

How versions map to what's built, what's next, and when the project
earns a 1.0. Releases follow Semantic Versioning. While the project
is pre-production it stays in `0.x`: minor bumps may break schema or
worker contracts, patch bumps are fixes only. The service-worker
cache name (`afrojam-vN`) bumps with every release.

## Where we are: 0.1.0 (assembled 2026-09-30, tracked 2026-12-06)

Built and present in the repo:

- Single-file PWA (`index.html`): AFJ Cardiff media studio —
  ingest (Uppy), review/playback (Video.js), timecode markers,
  distribution queue UI; AFJ design tokens inline.
- Supabase schema (`afrojam_schema.sql`): `videos`, `markers`,
  `encode_jobs` + RLS + Realtime; lifecycle
  ingested → queued → encoding → ready → published → archived;
  platform links as JSONB.
- Encode worker (`afrojam_worker.sh`): polls
  `claim_next_encode_job`, renders per-platform FFmpeg variants
  (Instagram, YouTube, Facebook, Canva, WhatsApp × low/standard/
  high tiers), uploads to R2 (`afrojam-media`), writes delivery
  links back. Credentials via `/etc/afrojam-worker.env` only.
- Browser FFmpeg.wasm (`vendor/ffmpeg/`) for in-browser processing.
- PWA shell: manifest (standalone, theme `#c4934e`) + service
  worker (cache `afrojam-v2`, network-first shell).

Not yet built (why this is 0.x, not 1.0):

- No tests, no CI, no lint gates.
- No deployment evidence in-repo: no Supabase migrations history,
  no systemd unit for the worker, no runbook.
- No version string in the app itself (only the SW cache name).

## Version plan

### 0.2.0 — Trackable & testable (next)

- `.env.example` for the SPA and worker; README with setup/runbook
  (schema apply order, worker install, OCI systemd unit).
- Smoke checks: SQL lint/apply against a throwaway Postgres,
  `shellcheck` on the worker, worker `--dry-run` mode with the demo
  clip fixture.
- App version string surfaced in UI + manifest; SW cache bump rule
  documented.

Exit criteria: a fresh clone can go from zero to a local demo job
rendered end-to-end by following the README alone.

### 0.3.0 — Operator workflow

- Distribution Grid polish: batch queue actions, retry-failed,
  `ffmpeg_log` visibility per job, marker categories in the SPA.
- Upload hardening: size/type limits, resumable uploads.

Exit criteria: an operator can run a full event-media day
(ingest → mark → queue → publish links) without touching SQL.

### 0.4.0 — Deployment proof

- Schema as ordered migrations (replace one-shot SQL file);
  worker deployed on host with the systemd unit from 0.2.0;
  R2 bucket lifecycle rules; one real end-to-end clip rendered
  and linked (recorded in CHANGELOG with date).

Exit criteria: production-shaped deployment exists and is
documented as-run, not just as-intended.

### 0.5.0 — Hardening

- RLS policy audit; service-role key handling review; upload
  abuse limits; backup/restore drill for Supabase + R2 metadata;
  error alerting on failed jobs.

Exit criteria: failure modes are visible and recoverable without
repo access heroics.

### 1.0.0 — Production

- Pipeline used for a real AFJ Cardiff event cycle
  (ingest → review → distribute) with the 0.4.0 deployment shape.
- Stable schema contract: migrations-only changes, upgrade notes
  per release.

Exit criteria: the version number is a claim about proven use,
not just shipped code.

## Rules

- Every release: bump SW cache (`afrojam-vN`), add CHANGELOG entry
  with date, tag `vX.Y.Z`.
- Schema changes in 0.x land as new migration files, never edits
  to already-applied ones (from 0.4.0 onward).
- Secrets never enter git: worker credentials live in
  `/etc/afrojam-worker.env` on the host; SPA uses publishable keys
  only, gated by RLS.
