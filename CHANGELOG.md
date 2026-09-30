# Changelog

All notable changes to AfroJam Companion are documented here.
Releases follow Semantic Versioning (0.x = initial development).

History note: this project was assembled on this PC on 2026-09-30
without git. It was first tracked under git on 2026-12-06. Entries
below are reconstructed from preserved file timestamps and contents.
The service-worker cache had already reached `afrojam-v2` during the
initial assembly night, implying an earlier v1 iteration that was
not preserved.

## [Unreleased]

Nothing yet.

## [0.1.0] - 2026-09-30

First tracked release (assembled 2026-09-30; git-tagged 2026-12-06
as v0.1.0).

### Added

- Supabase schema (`afrojam_schema.sql`) — `videos`, `markers`, and
  `encode_jobs` tables with RLS + Realtime. Lifecycle:
  ingested → queued → encoding → ready → published → archived.
  Platform delivery links stored as JSONB on the video row.
- FFmpeg encode worker (`afrojam_worker.sh`) — polls Supabase
  `claim_next_encode_job` every 8s (designed for an OCI Always Free
  Linux host under systemd); per-platform renders (Instagram,
  YouTube, Facebook, Canva, WhatsApp) across quality tiers
  (low/standard/high CRF, bitrate, scale, aspect crop); uploads to
  Cloudflare R2 (`afrojam-media`) and writes delivery links back via
  `finish_encode_job`. Credentials come from
  `/etc/afrojam-worker.env` only — none in this repo.
- PWA shell (`manifest.json`, AFJ icons) — standalone display,
  theme `#c4934e`, photo/video/productivity categories.
- Service worker (`sw.js`, cache `afrojam-v2`) — network-first app
  shell, cache-first assets, old-cache purge on activate.
- Browser FFmpeg (`vendor/ffmpeg/`, FFmpeg.wasm core) for in-browser
  processing.
- Companion SPA (`index.html`) — single-file AFJ Cardiff media
  studio: ingest (Uppy), review/playback (Video.js), timecode
  markers, platform encode queue; AFJ design tokens inline
  (gold `#c4934e`, terracotta).
