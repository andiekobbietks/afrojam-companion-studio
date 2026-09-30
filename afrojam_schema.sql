-- =============================================================================
-- AFROJAM COMPANION — SUPABASE SCHEMA
-- Run this once in the Supabase SQL Editor (Dashboard > SQL Editor > New query).
-- Creates: videos, markers, encode_jobs + RLS + Realtime.
-- =============================================================================

create extension if not exists "pgcrypto";

-- -----------------------------------------------------------------------------
-- 1. VIDEOS — one row per ingested clip (written by the SPA on upload complete)
-- -----------------------------------------------------------------------------
create table if not exists public.videos (
  id             uuid primary key default gen_random_uuid(),
  title          text        not null,
  file_name      text,
  r2_url         text,
  size_mb        numeric(10,2),
  scene          text default 'General',
  camera         text default 'Card A',
  status         text        not null default 'ingested'
                 check (status in ('ingested','queued','encoding','ready','published','archived')),
  -- Platform-ready delivery links, written by the encode worker when each
  -- render finishes. Shape: {"instagram":"https://...","youtube":"https://..."}
  platform_links jsonb       not null default '{}'::jsonb,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now()
);

comment on column public.videos.status is
  'Lifecycle: ingested -> queued -> encoding -> ready -> published -> archived';
comment on column public.videos.platform_links is
  'JSONB map of platform key -> final delivery URL, filled by the FFmpeg worker.';

-- -----------------------------------------------------------------------------
-- 2. MARKERS — review-station timecode notes (SPA writes these)
-- -----------------------------------------------------------------------------
create table if not exists public.markers (
  id               uuid primary key default gen_random_uuid(),
  video_id         uuid references public.videos(id) on delete set null,
  timecode_sec     numeric(12,3) not null,
  timecode_display text,
  note             text not null,
  category         text default 'Social Teaser',
  created_by       text,
  created_at       timestamptz not null default now()
);

-- -----------------------------------------------------------------------------
-- 3. ENCODE JOBS — the worker queue; the SPA's Distribution Grid reads this
-- -----------------------------------------------------------------------------
create table if not exists public.encode_jobs (
  id            uuid primary key default gen_random_uuid(),
  video_id      uuid references public.videos(id) on delete cascade,
  platform      text not null
                check (platform in ('instagram','youtube','facebook','canva','whatsapp')),
  quality_tier  text not null default 'standard'
                check (quality_tier in ('low','standard','high')),
  status        text not null default 'queued'
                check (status in ('queued','rendering','ready','failed')),
  output_url    text,
  ffmpeg_log    text,
  attempts      int  not null default 0,
  created_at    timestamptz not null default now(),
  started_at    timestamptz,
  finished_at   timestamptz
);

create index if not exists encode_jobs_status_idx
  on public.encode_jobs (status, created_at);
create index if not exists videos_links_gin_idx
  on public.videos using gin (platform_links);

-- -----------------------------------------------------------------------------
-- 4. UPDATED_AT trigger (keeps updated_at honest for realtime consumers)
-- -----------------------------------------------------------------------------
create or replace function public.touch_updated_at()
returns trigger language plpgsql as $$
begin
  new.updated_at = now();
  return new;
end $$;

drop trigger if exists videos_touch on public.videos;
create trigger videos_touch before update on public.videos
  for each row execute function public.touch_updated_at();

-- -----------------------------------------------------------------------------
-- 5. WORKER HELPER — claim the oldest queued job atomically (no double-claim
--    when more than one worker box is running)
-- -----------------------------------------------------------------------------
create or replace function public.claim_next_encode_job()
returns setof public.encode_jobs
language sql security definer as $$
  update public.encode_jobs
     set status = 'rendering',
         started_at = now(),
         attempts = attempts + 1
   where id = (
     select id from public.encode_jobs
      where status = 'queued' and attempts < 3
      order by created_at
      for update skip locked
      limit 1
   )
  returning *;
$$;

-- -----------------------------------------------------------------------------
-- 6. WORKER HELPER — finish a job and push the link onto the video row so the
--    SPA grid (subscribed to both tables) lights up in one round trip
-- -----------------------------------------------------------------------------
create or replace function public.finish_encode_job(
  p_job_id     uuid,
  p_output_url text,
  p_log        text default null
)
returns void language plpgsql security definer as $$
declare
  v_video_id uuid;
  v_platform text;
begin
  select video_id, platform into v_video_id, v_platform
    from public.encode_jobs where id = p_job_id;

  update public.encode_jobs
     set status = 'ready', output_url = p_output_url,
         ffmpeg_log = p_log, finished_at = now()
   where id = p_job_id;

  if v_video_id is not null then
    update public.videos
       set platform_links = platform_links || jsonb_build_object(v_platform, p_output_url),
           status = case when status = 'encoding' then 'ready' else status end
     where id = v_video_id;
  end if;
end $$;

-- -----------------------------------------------------------------------------
-- 7. ROW LEVEL SECURITY
--    anon key (the SPA) can read everything and insert, but only the service
--    role key (the worker box) can update job rows. Keeps the public key safe
--    even though it ships inside the HTML.
-- -----------------------------------------------------------------------------
alter table public.videos      enable row level security;
alter table public.markers     enable row level security;
alter table public.encode_jobs enable row level security;

drop policy if exists "anon read videos"   on public.videos;
drop policy if exists "anon insert videos" on public.videos;
drop policy if exists "anon read markers"  on public.markers;
drop policy if exists "anon insert markers"on public.markers;
drop policy if exists "anon read jobs"     on public.encode_jobs;
drop policy if exists "anon queue jobs"    on public.encode_jobs;

create policy "anon read videos"   on public.videos      for select using (true);
create policy "anon insert videos" on public.videos      for insert with check (true);
create policy "anon read markers"  on public.markers     for select using (true);
create policy "anon insert markers"on public.markers     for insert with check (true);
create policy "anon read jobs"     on public.encode_jobs for select using (true);
create policy "anon queue jobs"    on public.encode_jobs for insert with check (true);
-- NOTE: no UPDATE/DELETE policies for anon => only the service role can update.

-- -----------------------------------------------------------------------------
-- 8. REALTIME — publication for the tables the SPA subscribes to
-- -----------------------------------------------------------------------------
alter publication supabase_realtime add table public.videos;
alter publication supabase_realtime add table public.encode_jobs;
alter publication supabase_realtime add table public.markers;

-- Verify:
--   select id, platform, status, output_url from encode_jobs order by created_at desc limit 10;
--   select title, status, platform_links from videos order by created_at desc limit 10;
