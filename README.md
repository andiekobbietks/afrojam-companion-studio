# AfroJam Companion Studio

**AFJ Cardiff's media companion: ingest, review, mark, distribute.**

A camera card comes off a shoot carrying fifty gigabytes of ProRes.
The old way, that footage sits on a laptop until someone with fast
wifi and a free evening can upload it, download proxies, scrub a
timeline, and hand three differently-shaped exports to three
different tools. AfroJam Companion exists so that chain collapses
into one quiet workspace: drop the card, and the footage is already
in zero-egress cloud storage, already streamable for review, already
marked at the moments that matter — with platform-ready cuts queued
before the coach gets home.

## A day with AfroJam

**The cinematographer** docks two cards back at the venue. Instead of
copying files around, she drops the dumps straight into R2 from the
browser — browser-side SigV4, no intermediate transcode, no server
CPU burned on offload, no bandwidth bill at the end of the month.
CSV and EDL markers from the edit suite import before she has
touched an NLE, so the timeline she cuts later already knows where
the moments are.

**The artistic director**, still on the coach, replays the shoot as
streamed proxies — nothing downloads. He taps **[M]** on the three
sentences that carry the work's meaning, and dictates a voice memo
about why a movement matters. Ensemble pieces carry context: style
tags, card IDs, and his notes travel with the clip instead of living
in someone's memory.

**The social strategist** opens the same workspace that evening.
The marked quotes become a shot list; word-level editing lets her
strike the pauses out of a transcript (click a word to seek, click
again to cut it) and assemble a teaser without waiting for an editor
deliverable. Captions export as SRT for CapCut, markers as Premiere
CSV or a DaVinci EDL, and the WhatsApp handoff is one formatted
message, not three attachments.

**The archival partner**, months later, pulls last/vaulted workshop
recordings straight from remote storage — server-to-server from
Drive or Dropbox, streamed, never downloaded whole. Heritage
footage moves without burning anyone's mobile data or local disk,
and R2's zero-egress terms mean sharing it costs nothing per view.

One workspace, four jobs, no copies of copies.

## How a clip travels

1. **Ingest** — Uppy handles the drop: local files, camera capture,
   screen/audio capture, or cloud import (Drive, Dropbox,
   OneDrive, Box, link). The SPA records a `videos` row in
   Supabase pointing at the R2 object.
2. **Review** — Video.js streams proxies. Markers are timecode
   notes written against the clip (`markers` table); the review
   station never needs the master file locally.
3. **Cut** — Word-level editing turns a Whisper transcript into a
   cut-list the worker trims with FFmpeg; assembling a story queues
   a concat job (`ffmpeg -f concat -c copy` — no re-encode).
4. **Distribute** — one `encode_jobs` row per platform
   (Instagram, YouTube, Facebook, Canva, WhatsApp) and quality
   tier. The worker renders each variant — correct aspect crop,
   CRF/bitrate ladder, faststart — uploads to R2, and writes the
   delivery links back onto the video row, live over Realtime.
5. **Local option** — the same FFmpeg runs in-browser via WASM
   (vendored in `vendor/ffmpeg/`, ~31 MB, loaded only on demand)
   for a quick encode with no upload at all.

Lifecycle, end to end: `ingested → queued → encoding → ready →
published → archived`.

## Architecture

| Piece | Role |
|---|---|
| `index.html` | The companion studio (single-file SPA): ingest hub, Video.js review station, word-level editing, distribution grid, local encode engine |
| `afrojam_schema.sql` | Supabase schema: `videos`, `markers`, `encode_jobs` + RLS + Realtime |
| `afrojam_worker.sh` | Encode worker: polls `claim_next_encode_job`, renders with FFmpeg, uploads to R2, writes links back. Built for an OCI Always Free box under systemd |
| `vendor/ffmpeg/` | FFmpeg.wasm for in-browser encodes |
| `manifest.json`, `sw.js`, icons | PWA shell: standalone display, network-first app shell, cache-first assets |

Storage is Cloudflare R2 (`afrojam-media`) — chosen because egress
is free, which is the whole economic point: grassroots cultural
work should never pay a bandwidth tax for sharing its own footage.
Review metadata lives in Supabase; transfer orchestration is
Uppy v6 S3mini + Tus; playback is Video.js. No recurring software
tax anywhere in the stack.

## Principles

- **Zero-egress economics** — high-volume raw transfers never
  incur bandwidth penalty fees. Storage stays permanent and
  independent.
- **Field resilience** — connectivity drops on trains and mobile
  hotspots pause queues gracefully instead of failing whole card
  dumps.
- **1-click field studio** — pin AfroJam to the home screen:
  fullscreen, offline-cached shell, instant camera-card access.

## GitHub Codespaces (disposable cloud workspace)

This repo is Codespaces-ready (`.devcontainer/devcontainer.json`):
base Ubuntu image plus Node LTS, Python 3.12, and post-create
install of `ffmpeg`, `jq`, and `awscli`. Port 8000 is forwarded for
the local static server.

Open it from the repo page: **Code → Codespaces → Create codespace
on main**. The container is disposable — close it and the
environment is gone; nothing bulky persists on your machine.

**Secrets (the cloud equivalent of DPAPI):** on Windows this class
of credential is protected by DPAPI (encrypted at rest, bound to
user/machine). In a Codespace the equivalent is GitHub's encrypted
secrets store: Settings → Secrets and variables → Codespaces.
Secrets are stored encrypted by GitHub, scoped to this repo, and
injected as environment variables into codespace terminals at
runtime — never written into the repo or the container image, and
revocable per secret. Set the names listed in `.env.example`
(`SUPABASE_URL`, `SUPABASE_SERVICE`, `R2_ENDPOINT`,
`R2_ACCESS_KEY_ID`, `R2_SECRET_ACCESS_KEY`, `R2_PUBLIC_BASE`) there,
then run `./afrojam_worker.sh` — it reads the environment directly
and falls back to `/etc/afrojam-worker.env` only when present.
On a long-lived Linux host the equivalent remains that env file
with `chmod 600`.

Serve the app inside the Codespace:

```bash
python3 -m http.server 8000
# open the forwarded 8000 port URL from the Ports tab
```

## Run it

Static demo (sandbox mode, zero setup):

```bash
python3 -m http.server 8000
# open http://localhost:8000 — Launch Studio, Start Ingest
```

Cloud mode: apply `afrojam_schema.sql` in the Supabase SQL Editor,
configure the SPA's Supabase connection, and put worker credentials
in `/etc/afrojam-worker.env` on the encode host (chmod 600) —
`SUPABASE_URL`, `SUPABASE_SERVICE` (service-role key),
`R2_ENDPOINT`, `R2_BUCKET`, `R2_ACCESS_KEY_ID`,
`R2_SECRET_ACCESS_KEY`, `R2_PUBLIC_BASE`. Worker prerequisites:
`sudo apt install ffmpeg curl jq awscli`, then
`chmod +x afrojam_worker.sh && ./afrojam_worker.sh`.

Secrets never enter this repo: `.env` files are gitignored and the
worker reads its environment from the host only.

## Live on GitHub Pages

**Live:** https://andiekobbietks.github.io/afrojam-companion-studio/

The published site is this repo's `main` branch served as a static
site (legacy Pages build from `/`). Push to `main` → the live site
rebuilds. No build step: `index.html` at the root is the app.

What going live unlocks:

- Anyone can open the studio landing/demo from the URL — no install,
  no local server.
- Sandbox mode runs with zero setup (landing, guided tour, demo clip
  flows).
- The PWA is installable from the hosted origin (home-screen pin,
  offline shell via the service worker).
- A shareable link for crew and partners to reference the workspace.

What it does not unlock:

- Cloud features still need operator configuration: a Supabase
  project with `afrojam_schema.sql` applied (via Cloud Config), and
  the encode worker host with `/etc/afrojam-worker.env`. Pages hosts
  static files only — no backend, no secrets, no worker.
- First load needs internet (CDN libraries: Uppy, Video.js,
  Supabase JS, fonts).

## Key SOPs

### SOP-1 Ingest a camera card

1. Open the live URL → **Launch Studio** (or **Start Ingest**).
2. Drop card files onto the Footage Ingest Hub, browse My Device, or
   import from Drive / Dropbox / OneDrive / Box / Link; capture via
   Take Picture / Record Video / Screencast / Audio on device.
3. Wait for "Ingest Complete — Ready for WhatsApp Handoff"; use
   **Copy All URLs** to share delivery links.

### SOP-2 Review and mark moments

1. Review tab: stream the proxy (nothing downloads), or **Load Demo
   Clip** to explore with the sample.
2. Press **[M]** (Mark Moment) at each quote worth keeping; add
   timecode notes.
3. Push highlighted moments to the Shot List; export Premiere CSV,
   DaVinci EDL, or SRT captions.

### SOP-3 Word-level cut

1. Load Demo Transcript or import Whisper JSON
   (`whisper --output_format json`, or word-array JSON).
2. Click a word to seek; click again to strike it for removal.
3. **Apply Cuts** (Undo Cuts to revert); the cut-list goes to the
   Shot List so the worker trims it with FFmpeg.

### SOP-4 Queue platform encodes

1. Distribution tab: pick platforms (Instagram, YouTube, Facebook,
   Canva, WhatsApp) and a preset (e.g. Social Standard 1080p), or
   accept the device-recommended download quality.
2. **Queue Selected Encodes**; watch live status rows update via
   Supabase Realtime as the worker finishes each render.
3. Copy final delivery links per platform; WhatsApp handoff copies
   formatted text for team chat.

### SOP-5 Local browser encode (no upload)

1. Local Encode tab → **Load Engine** (31 MB FFmpeg.wasm, fetched
   once, only on demand — the landing page and review station never
   download it).
2. Pick or drag in a source clip; check each preset's size estimate
   before committing to a render.
3. Render entirely in-tab and download — no upload, no server, no
   egress.

### SOP-6 Update the live site

1. Every shell change: bump the cache name in `sw.js`
   (`afrojam-vN`) so installed PWAs refresh cleanly.
2. Add a CHANGELOG entry, commit to `main`, push — Pages rebuilds
   automatically.
3. Verify the live URL loads and Launch Studio opens before sharing.
4. Secrets never enter git: worker credentials live only in
   `/etc/afrojam-worker.env` on the host; `.env*` is gitignored.

## Versioning

Semantic Versioning; pre-production `0.x` until the pipeline is
proven on a real event cycle. See [CHANGELOG.md](CHANGELOG.md) for
releases and [ROADMAP.md](ROADMAP.md) for what's next and the exit
criteria per version. Current release: **v0.1.0** (assembled
2026-09-30, first tracked 2026-12-06).
