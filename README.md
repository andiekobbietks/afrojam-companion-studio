# AfroJam Companion Studio

AFJ Cardiff media companion: ingest, review, mark, distribute.
A single-file PWA (`index.html`) backed by Supabase, with an FFmpeg
encode worker that renders per-platform delivery cuts to Cloudflare R2.

## Components

- `index.html` — the companion SPA: clip ingest (Uppy), review and
  playback (Video.js), timecode markers, distribution queue.
  AFJ design tokens are inline (`--afj-gold`, `--afj-terracotta`, …).
- `afrojam_schema.sql` — Supabase schema: `videos`, `markers`,
  `encode_jobs` + RLS + Realtime. Apply once in the Supabase SQL
  Editor.
- `afrojam_worker.sh` — encode worker for a Linux host (designed for
  OCI Always Free under systemd). Polls `claim_next_encode_job`,
  renders per-platform FFmpeg variants (Instagram, YouTube,
  Facebook, Canva, WhatsApp × low/standard/high), uploads to R2
  (`afrojam-media`), writes delivery links back. Credentials come
  from `/etc/afrojam-worker.env` (chmod 600) — never commit secrets.
- `vendor/ffmpeg/` — FFmpeg.wasm build for in-browser processing.
- `manifest.json` + `sw.js` — PWA shell (standalone, theme
  `#c4934e`); service-worker cache `afrojam-v2`.

## Run locally

```bash
python3 -m http.server 8000
# open http://localhost:8000
```

The SPA loads Uppy, Video.js, Lucide, and Supabase JS from CDNs, so
first load needs internet. Live ingest/queue features also need a
configured Supabase project with `afrojam_schema.sql` applied;
without one the shell still renders as a static demo.

Worker prerequisites (from the script header):
`sudo apt install ffmpeg curl jq awscli`, then
`chmod +x afrojam_worker.sh && ./afrojam_worker.sh` with
`/etc/afrojam-worker.env` populated (`SUPABASE_URL`,
`SUPABASE_SERVICE`, `R2_ENDPOINT`, `R2_BUCKET`, `R2_ACCESS_KEY_ID`,
`R2_SECRET_ACCESS_KEY`, `R2_PUBLIC_BASE`).

## Versioning

Semantic Versioning (0.x = initial development). See
[CHANGELOG.md](CHANGELOG.md) for releases and
[ROADMAP.md](ROADMAP.md) for the plan and exit criteria per version.

Current release: **v0.1.0** (assembled 2026-09-30, first tracked
2026-12-06).
