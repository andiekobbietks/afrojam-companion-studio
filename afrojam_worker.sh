#!/usr/bin/env bash
# =============================================================================
# AFROJAM COMPANION — ENCODE WORKER
# Polls Supabase encode_jobs, renders per-platform FFmpeg outputs, uploads to
# Cloudflare R2, writes delivery links back. Designed for an OCI Always Free
# box (or any Linux host) running as a systemd service.
#
#   sudo apt install ffmpeg curl jq awscli
#   chmod +x afrojam_worker.sh
#   ./afrojam_worker.sh
#
# Required env vars (put them in /etc/afrojam-worker.env, chmod 600):
#   SUPABASE_URL        https://xyz.supabase.co
#   SUPABASE_SERVICE    service_role key  (NOT the anon key)
#   R2_ENDPOINT         https://<account-id>.r2.cloudflarestorage.com
#   R2_BUCKET           afrojam-media
#   R2_ACCESS_KEY_ID    ...
#   R2_SECRET_ACCESS_KEY ...
#   R2_PUBLIC_BASE      https://pub-xxxx.r2.dev
# =============================================================================
set -euo pipefail

ENV_FILE="${ENV_FILE:-/etc/afrojam-worker.env}"
[[ -f "$ENV_FILE" ]] && source "$ENV_FILE"

: "${SUPABASE_URL:?set SUPABASE_URL}"
: "${SUPABASE_SERVICE:?set SUPABASE_SERVICE}"
: "${R2_BUCKET:=afrojam-media}"
: "${POLL_SECONDS:=8}"
: "${WORK_DIR:=/var/tmp/afrojam-worker}"
: "${SOURCE_ROOT:=$WORK_DIR/sources}"

mkdir -p "$WORK_DIR" "$SOURCE_ROOT"
LOG="$WORK_DIR/worker.log"
log() { printf '%s %s\n' "$(date -Is)" "$*" | tee -a "$LOG"; }

# --- platform render matrix (keys must match encode_jobs.platform) -----------
# tier|crf|maxrate|scale|extra  -- quality tier comes from the job row
tier_args() {  # $1=tier  -> "crf maxrate scale"
  case "$1" in
    high)     echo "18 20M scale=-2:2160" ;;
    low)      echo "28 3M  scale=-2:720" ;;
    *)        echo "23 8M  scale=-2:1080" ;;
  esac
}

platform_args() { # $1=platform -> video filter + container flags (file suffix .mp4)
  case "$1" in
    instagram) echo "-r 30 -pix_fmt yuv420p -movflags +faststart" ;;
    youtube)   echo "-r 60 -pix_fmt yuv420p -movflags +faststart" ;;
    facebook)  echo "-r 30 -pix_fmt yuv420p -movflags +faststart" ;;
    canva)     echo "-r 30 -pix_fmt yuv420p -movflags +faststart" ;;
    whatsapp)  echo "-r 30 -pix_fmt yuv420p -movflags +faststart -t 30" ;;
    *)         echo "-pix_fmt yuv420p -movflags +faststart" ;;
  esac
}

aspect_filter() { # platform-appropriate crop/pad, prepended to the tier scale
  case "$1" in
    instagram|youtube) echo "crop=w='min(iw,ih*9/16)':h='min(ih,iw*16/9)'," ;;
    whatsapp)          echo "crop=w='min(iw,ih*9/16)':h='min(ih,iw*16/9)'," ;;
    facebook)          echo "crop=w='min(iw,ih*4/5)':h='min(ih,iw*5/4)'," ;;
    *)                 echo "" ;;
  esac
}

# --- supabase helpers --------------------------------------------------------
sb_get() { # $1=path
  curl -fsS -H "apikey: $SUPABASE_SERVICE" -H "Authorization: Bearer $SUPABASE_SERVICE" \
    "$SUPABASE_URL/rest/v1/$1"
}

sb_rpc() { # $1=fn  $2=json-body
  curl -fsS -X POST -H "apikey: $SUPABASE_SERVICE" \
    -H "Authorization: Bearer $SUPABASE_SERVICE" -H "Content-Type: application/json" \
    -d "$2" "$SUPABASE_URL/rest/v1/rpc/$1"
}

# --- source resolution: direct URL, or R2 object key in r2_url ---------------
fetch_source() { # $1=video_id -> echoes local path
  local vid="$1" row url out
  row=$(sb_get "videos?id=eq.$vid&select=r2_url,file_name&limit=1") || return 1
  url=$(echo "$row" | jq -r '.[0].r2_url // empty')
  out="$SOURCE_ROOT/$vid-src"
  if [[ -n "$url" ]]; then
    curl -fsS -o "$out" "$url" || return 1
    echo "$out"; return 0
  fi
  return 1
}

upload_to_r2() { # $1=local file  $2=object key -> echoes public url
  local file="$1" key="$2"
  if [[ -n "${R2_ENDPOINT:-}" && -n "${R2_ACCESS_KEY_ID:-}" ]]; then
    AWS_ACCESS_KEY_ID="$R2_ACCESS_KEY_ID" AWS_SECRET_ACCESS_KEY="$R2_SECRET_ACCESS_KEY" \
    aws s3 cp "$file" "s3://$R2_BUCKET/$key" \
      --endpoint-url "$R2_ENDPOINT" --only-show-errors >/dev/null
    echo "${R2_PUBLIC_BASE%/}/$key"
  else
    echo "$file"   # local-only mode: hand back the path
  fi
}

# --- one job -----------------------------------------------------------------
run_job() { # $1=job json
  local job id vid platform tier
  job="$1"
  id=$(echo "$job" | jq -r '.id')
  vid=$(echo "$job" | jq -r '.video_id // empty')
  platform=$(echo "$job" | jq -r '.platform')
  tier=$(echo "$job" | jq -r '.quality_tier // "standard"')

  log "job=$id platform=$platform tier=$tier video=${vid:-none}"

  local src=""
  [[ -n "$vid" ]] && src=$(fetch_source "$vid" || true)
  if [[ -z "$src" || ! -f "$src" ]]; then
    src="$SOURCE_ROOT/demo-clip.mp4"
    if [[ ! -f "$src" ]]; then
      curl -fsS -o "$src" "https://vjs.zencdn.net/v/oceans.mp4" || true
    fi
  fi
  [[ -s "$src" ]] || { log "ERROR no source for job=$id"; return 1; }

  read -r crf maxrate scale <<<"$(tier_args "$tier")"
  local pargs afilter out key
  pargs=$(platform_args "$platform")
  afilter=$(aspect_filter "$platform")
  out="$WORK_DIR/${id}-${platform}.mp4"
  key="encodes/${id}-${platform}-${tier}.mp4"

  # shellcheck disable=SC2086
  ffmpeg -y -hide_banner -loglevel error -i "$src" \
    -vf "${afilter}${scale}=force_original_aspect_ratio=decrease,pad=trunc(iw/2)*2:trunc(ih/2)*2" \
    -c:v libx264 -preset fast -crf "$crf" -maxrate "$maxrate" -bufsize "$(( ${maxrate%M} * 2 ))M" \
    -c:a aac -b:a 128k $pargs \
    "$out" 2>>"$LOG"

  local url
  url=$(upload_to_r2 "$out" "$key")

  sb_rpc finish_encode_job "$(jq -nc --arg j "$id" --arg u "$url" '{p_job_id:$j, p_output_url:$u}')" \
    >>"$LOG" 2>&1 || log "WARN finish_encode_job failed for $id"

  rm -f "$out" "$src"
  log "done job=$id -> $url"
}

# --- main loop ---------------------------------------------------------------
log "worker started (poll every ${POLL_SECONDS}s, work dir $WORK_DIR)"
while true; do
  if job=$(sb_rpc claim_next_encode_job '{}' | jq -c 'if type=="array" then .[0] else . end'); then
    if [[ -n "$job" && "$job" != "null" ]]; then
      run_job "$job" || log "ERROR job failed"
      continue   # drain the queue back-to-back
    fi
  else
    log "WARN claim_next_encode_job failed (schema applied? service key set?)"
  fi
  sleep "$POLL_SECONDS"
done
