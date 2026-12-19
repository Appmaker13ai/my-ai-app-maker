-- APPORA AI: private customer APK build jobs.
-- Applied to Supabase project emanhokulamwlkxfhkka.

create table if not exists public.apk_build_jobs (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  app_id uuid not null references public.user_apps(id) on delete cascade,
  storage_path text not null,
  apk_storage_path text,
  status text not null default 'queued'
    check (status in ('queued', 'building', 'completed', 'failed')),
  github_run_id bigint,
  error_code text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists apk_build_jobs_user_created_idx
  on public.apk_build_jobs (user_id, created_at desc);

create index if not exists apk_build_jobs_app_created_idx
  on public.apk_build_jobs (app_id, created_at desc);

alter table public.apk_build_jobs enable row level security;

revoke all on table public.apk_build_jobs from anon, authenticated;
grant all on table public.apk_build_jobs to service_role;
