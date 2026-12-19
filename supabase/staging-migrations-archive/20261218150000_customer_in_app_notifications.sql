-- Customer-facing in-app notifications for durable jobs and Credits ledger events.
create table if not exists public.app_notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  category text not null check (category in ('apk','ai','credits')),
  title text not null,
  message text not null,
  dedupe_key text not null unique,
  related_entity_type text,
  related_entity_id uuid,
  read_at timestamptz,
  created_at timestamptz not null default now()
);

create index if not exists app_notifications_user_created_idx
  on public.app_notifications(user_id, created_at desc);
create index if not exists app_notifications_user_unread_idx
  on public.app_notifications(user_id, created_at desc) where read_at is null;

alter table public.app_notifications enable row level security;
revoke all on public.app_notifications from anon, authenticated;
grant select on public.app_notifications to authenticated;

drop policy if exists "Users can read their own app notifications" on public.app_notifications;
create policy "Users can read their own app notifications"
  on public.app_notifications for select to authenticated
  using ((select auth.uid()) = user_id);

create or replace function public.mark_app_notification_read(p_notification_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := auth.uid();
  v_updated integer;
begin
  if v_user_id is null then
    raise exception 'not_authenticated';
  end if;

  update public.app_notifications
     set read_at = coalesce(read_at, now())
   where id = p_notification_id
     and user_id = v_user_id;
  get diagnostics v_updated = row_count;

  return jsonb_build_object('ok', true, 'updated', v_updated);
end;
$$;

revoke all on function public.mark_app_notification_read(uuid) from public, anon;
grant execute on function public.mark_app_notification_read(uuid) to authenticated;

create or replace function appora_private.emit_job_status_notification()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_new jsonb := to_jsonb(new);
  v_old jsonb := case when tg_op = 'UPDATE' then to_jsonb(old) else '{}'::jsonb end;
  v_status text := coalesce(v_new ->> 'status', '');
  v_previous_status text := coalesce(v_old ->> 'status', '');
  v_user_id uuid := nullif(v_new ->> 'user_id', '')::uuid;
  v_job_id uuid := nullif(v_new ->> 'id', '')::uuid;
  v_app_name text := coalesce(nullif(v_new ->> 'app_name', ''), 'Your app');
  v_category text;
  v_title text;
  v_message text;
begin
  if tg_op = 'UPDATE' and v_status is not distinct from v_previous_status then
    return new;
  end if;

  if tg_table_name = 'apk_build_jobs' then
    v_category := 'apk';
    if v_status = 'completed' then
      v_title := 'APK build completed';
      v_message := 'Your Android APK is ready to download. Re-downloads are free.';
    elsif v_status = 'failed' then
      v_title := 'APK build failed';
      v_message := 'Your APK build could not be completed. Any eligible reserved Credits are handled by the refund process.';
    else
      return new;
    end if;
  elsif tg_table_name = 'ai_generation_jobs' then
    v_category := 'ai';
    if v_status = 'succeeded' then
      v_title := 'AI app generation completed';
      v_message := 'Your app has been generated and saved successfully.';
    elsif v_status = 'failed' then
      v_title := 'AI app generation failed';
      v_message := 'Your app could not be generated. Reserved Credits are released according to the billing rules.';
    else
      return new;
    end if;
  elsif tg_table_name = 'ai_edit_jobs' then
    v_category := 'ai';
    if v_status = 'succeeded' then
      v_title := 'AI app edit completed';
      v_message := 'Your updated app has been saved successfully.';
    elsif v_status = 'failed' then
      v_title := 'AI app edit failed';
      v_message := 'Your previous app remains safe. Reserved Credits are released according to the billing rules.';
    else
      return new;
    end if;
  else
    return new;
  end if;

  if v_user_id is null or v_job_id is null then
    return new;
  end if;

  insert into public.app_notifications
    (user_id, category, title, message, dedupe_key, related_entity_type, related_entity_id)
  values
    (v_user_id, v_category, v_title, v_message,
     'job:' || tg_table_name || ':' || v_job_id::text || ':' || v_status,
     tg_table_name, v_job_id)
  on conflict (dedupe_key) do nothing;

  return new;
end;
$$;

drop trigger if exists notify_apk_build_job_status on public.apk_build_jobs;
create trigger notify_apk_build_job_status
  after insert or update of status on public.apk_build_jobs
  for each row execute function appora_private.emit_job_status_notification();

drop trigger if exists notify_ai_generation_job_status on public.ai_generation_jobs;
create trigger notify_ai_generation_job_status
  after insert or update of status on public.ai_generation_jobs
  for each row execute function appora_private.emit_job_status_notification();

drop trigger if exists notify_ai_edit_job_status on public.ai_edit_jobs;
create trigger notify_ai_edit_job_status
  after insert or update of status on public.ai_edit_jobs
  for each row execute function appora_private.emit_job_status_notification();

create or replace function appora_private.emit_credit_ledger_notification()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_title text;
  v_message text;
  v_amount bigint := abs(new.amount);
begin
  if new.entry_type = 'grant' then
    v_title := 'Credits added';
    v_message := v_amount::text || ' Credits have been added to your balance.';
  elsif new.entry_type = 'refund' then
    v_title := 'Credits refunded';
    v_message := v_amount::text || ' Credits have been returned to your balance.';
  elsif new.entry_type = 'debit' then
    v_title := 'Credits used';
    v_message := v_amount::text || ' Credits have been used. Check Billing & Credits for details.';
  else
    return new;
  end if;

  insert into public.app_notifications
    (user_id, category, title, message, dedupe_key, related_entity_type, related_entity_id)
  values
    (new.user_id, 'credits', v_title, v_message,
     'credit-ledger:' || new.id::text, 'credit_ledger', new.id)
  on conflict (dedupe_key) do nothing;

  return new;
end;
$$;

drop trigger if exists notify_credit_ledger_change on appora_private.credit_ledger;
create trigger notify_credit_ledger_change
  after insert on appora_private.credit_ledger
  for each row execute function appora_private.emit_credit_ledger_notification();
