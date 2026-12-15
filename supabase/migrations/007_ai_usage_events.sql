-- APPORA AI provider usage metering (measurement only; no credit debits).
create table if not exists public.ai_usage_events (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  appora_app_id uuid,
  operation_type text not null check (operation_type in ('generate','edit')),
  model_id text not null,
  prompt_tokens bigint check (prompt_tokens is null or prompt_tokens >= 0),
  output_tokens bigint check (output_tokens is null or output_tokens >= 0),
  thinking_tokens bigint check (thinking_tokens is null or thinking_tokens >= 0),
  total_tokens bigint check (total_tokens is null or total_tokens >= 0),
  created_at timestamptz not null default now()
);

create index if not exists ai_usage_events_user_created_idx
  on public.ai_usage_events(user_id, created_at desc);
create index if not exists ai_usage_events_created_idx
  on public.ai_usage_events(created_at desc);

alter table public.ai_usage_events enable row level security;
revoke all on public.ai_usage_events from public, anon;
grant insert, select on public.ai_usage_events to authenticated;

create policy "Users can insert their own AI usage events"
  on public.ai_usage_events for insert to authenticated
  with check (user_id = (select auth.uid()));

create policy "Users can read their own AI usage events"
  on public.ai_usage_events for select to authenticated
  using (user_id = (select auth.uid()));

create policy "APPORA admin can read all AI usage events"
  on public.ai_usage_events for select to authenticated
  using (lower(coalesce(auth.jwt() ->> 'email', '')) = 'mahenderdeshwalia@gmail.com');

comment on table public.ai_usage_events is
  'Provider-reported token measurements only. This table does not charge credits or contain prompts/app content.';
