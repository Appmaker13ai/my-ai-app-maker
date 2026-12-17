-- Durable background jobs for Staging AI app generation.
create table if not exists public.ai_generation_jobs (
  id uuid primary key,
  request_id uuid not null unique,
  user_id uuid not null references auth.users(id) on delete cascade,
  appora_app_id uuid not null,
  app_name text not null,
  app_idea text not null,
  prompt text not null,
  reserved_credits bigint not null check (reserved_credits > 0 and reserved_credits <= 1000000),
  status text not null default 'queued' check (status in ('queued','running','succeeded','failed')),
  github_run_id bigint,
  saved_app_id uuid references public.user_apps(id) on delete set null,
  error_code text,
  attempts integer not null default 0,
  usage_metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists ai_generation_jobs_user_recent_idx
  on public.ai_generation_jobs(user_id, created_at desc);
create index if not exists ai_generation_jobs_active_idx
  on public.ai_generation_jobs(status, updated_at)
  where status in ('queued','running');
alter table public.ai_generation_jobs enable row level security;
revoke all on table public.ai_generation_jobs from public, anon, authenticated;
grant all on table public.ai_generation_jobs to service_role;

create or replace function appora_private.create_ai_generation_job(
  p_job_id uuid, p_user_id uuid, p_request_id uuid, p_appora_app_id uuid,
  p_app_name text, p_app_idea text, p_prompt text, p_reserved_credits bigint
) returns jsonb
language plpgsql security definer set search_path = ''
as $function$
declare
  v_res jsonb;
  v_existing public.ai_generation_jobs%rowtype;
  v_active public.ai_generation_jobs%rowtype;
begin
  if coalesce(auth.jwt()->>'role','') <> 'service_role' then raise exception 'not_authorized'; end if;
  if p_job_id is null or p_user_id is null or p_request_id is null or p_appora_app_id is null
     or p_job_id <> p_request_id
     or p_app_name is null or length(btrim(p_app_name))=0 or length(p_app_name)>160
     or p_app_idea is null or length(btrim(p_app_idea))=0 or length(p_app_idea)>20000
     or p_prompt is null or length(p_prompt)<100 or length(p_prompt)>100000
     or p_reserved_credits is null or p_reserved_credits<=0 or p_reserved_credits>1000000 then
    raise exception 'invalid_ai_generation_job';
  end if;

  select * into v_existing from public.ai_generation_jobs where request_id=p_request_id for update;
  if found then
    if v_existing.user_id<>p_user_id then raise exception 'ai_generation_job_conflict'; end if;
    return jsonb_build_object('ok',true,'existing',true,'job_id',v_existing.id,'status',v_existing.status);
  end if;

  select * into v_active from public.ai_generation_jobs
   where user_id=p_user_id and status in ('queued','running')
   order by created_at desc limit 1 for update;
  if found then
    return jsonb_build_object('ok',true,'existing',true,'job_id',v_active.id,'status',v_active.status);
  end if;

  v_res := appora_private.reserve_ai_credits(p_user_id,p_request_id,p_reserved_credits,'generate');
  if coalesce((v_res->>'ok')::boolean,false) is not true
     or coalesce(v_res->>'status','') <> 'reserved' then
    return coalesce(v_res,'{"ok":false,"reason":"credit_reservation_failed"}'::jsonb);
  end if;

  insert into public.ai_generation_jobs(
    id,request_id,user_id,appora_app_id,app_name,app_idea,prompt,reserved_credits,status
  ) values (
    p_job_id,p_request_id,p_user_id,p_appora_app_id,btrim(p_app_name),p_app_idea,p_prompt,p_reserved_credits,'queued'
  );
  return jsonb_build_object('ok',true,'existing',false,'job_id',p_job_id,'status','queued',
    'reserved_credits',p_reserved_credits,'balance',v_res->'balance');
end;
$function$;

create or replace function appora_private.complete_ai_generation_job(
  p_job_id uuid, p_github_run_id bigint, p_html_content text,
  p_actual_credits bigint, p_usage_metadata jsonb
) returns jsonb
language plpgsql security definer set search_path = ''
as $function$
declare
  v_job public.ai_generation_jobs%rowtype;
  v_saved jsonb;
  v_app_id uuid;
begin
  if coalesce(auth.jwt()->>'role','') <> 'service_role' then raise exception 'not_authorized'; end if;
  select * into v_job from public.ai_generation_jobs where id=p_job_id for update;
  if not found or v_job.status not in ('running','succeeded') then raise exception 'ai_generation_job_not_claimed'; end if;
  if v_job.github_run_id is distinct from p_github_run_id then raise exception 'ai_generation_runner_mismatch'; end if;
  if v_job.status='succeeded' then
    return jsonb_build_object('ok',true,'duplicate',true,'app_id',v_job.saved_app_id,'status','succeeded');
  end if;

  v_saved := appora_private.save_ai_generated_app(
    v_job.user_id,v_job.app_name,v_job.app_idea,p_html_content,v_job.appora_app_id,
    v_job.request_id,p_actual_credits,coalesce(p_usage_metadata,'{}'::jsonb)
  );
  v_app_id := nullif(v_saved->>'app_id','')::uuid;
  if v_app_id is null then raise exception 'ai_generation_app_save_failed'; end if;

  update public.ai_generation_jobs
     set status='succeeded',saved_app_id=v_app_id,error_code=null,
         usage_metadata=coalesce(p_usage_metadata,'{}'::jsonb),updated_at=now()
   where id=p_job_id;
  return jsonb_build_object('ok',true,'app_id',v_app_id,'status','succeeded','duplicate',coalesce((v_saved->>'duplicate')::boolean,false));
end;
$function$;

create or replace function appora_private.fail_ai_generation_job(
  p_job_id uuid, p_github_run_id bigint, p_error_code text
) returns jsonb
language plpgsql security definer set search_path = ''
as $function$
declare
  v_job public.ai_generation_jobs%rowtype;
  v_res appora_private.ai_credit_reservations%rowtype;
  v_release jsonb;
begin
  if coalesce(auth.jwt()->>'role','') <> 'service_role' then raise exception 'not_authorized'; end if;
  select * into v_job from public.ai_generation_jobs where id=p_job_id for update;
  if not found then return jsonb_build_object('ok',false,'reason','job_not_found'); end if;
  if v_job.github_run_id is distinct from p_github_run_id then raise exception 'ai_generation_runner_mismatch'; end if;
  if v_job.status='succeeded' then return jsonb_build_object('ok',true,'status','succeeded','already_saved',true); end if;
  if v_job.status='failed' then return jsonb_build_object('ok',true,'status','failed','duplicate',true); end if;

  select * into v_res from appora_private.ai_credit_reservations
   where request_id=v_job.request_id and user_id=v_job.user_id for update;
  if found and v_res.status='reserved' then
    v_release := appora_private.release_ai_credits(v_job.user_id,v_job.request_id,'generation_failed');
  elsif found and v_res.status='settled' then
    raise exception 'cannot_fail_settled_generation';
  end if;

  update public.ai_generation_jobs
     set status='failed',error_code=left(coalesce(nullif(p_error_code,''),'generation_failed'),80),updated_at=now()
   where id=p_job_id;
  return jsonb_build_object('ok',true,'status','failed','credits_released',coalesce(v_release->>'status','not_reserved'));
end;
$function$;

create or replace function public.appora_create_ai_generation_job(
  p_job_id uuid, p_user_id uuid, p_request_id uuid, p_appora_app_id uuid,
  p_app_name text, p_app_idea text, p_prompt text, p_reserved_credits bigint
) returns jsonb language sql security definer set search_path = ''
as $function$ select appora_private.create_ai_generation_job($1,$2,$3,$4,$5,$6,$7,$8); $function$;

create or replace function public.appora_complete_ai_generation_job(
  p_job_id uuid, p_github_run_id bigint, p_html_content text,
  p_actual_credits bigint, p_usage_metadata jsonb default '{}'::jsonb
) returns jsonb language sql security definer set search_path = ''
as $function$ select appora_private.complete_ai_generation_job($1,$2,$3,$4,$5); $function$;

create or replace function public.appora_fail_ai_generation_job(
  p_job_id uuid, p_github_run_id bigint, p_error_code text
) returns jsonb language sql security definer set search_path = ''
as $function$ select appora_private.fail_ai_generation_job($1,$2,$3); $function$;

revoke all on function public.appora_create_ai_generation_job(uuid,uuid,uuid,uuid,text,text,text,bigint) from public,anon,authenticated;
revoke all on function public.appora_complete_ai_generation_job(uuid,bigint,text,bigint,jsonb) from public,anon,authenticated;
revoke all on function public.appora_fail_ai_generation_job(uuid,bigint,text) from public,anon,authenticated;
grant execute on function public.appora_create_ai_generation_job(uuid,uuid,uuid,uuid,text,text,text,bigint) to service_role;
grant execute on function public.appora_complete_ai_generation_job(uuid,bigint,text,bigint,jsonb) to service_role;
grant execute on function public.appora_fail_ai_generation_job(uuid,bigint,text) to service_role;

create or replace function appora_private.recover_stale_ai_credit_reservations(p_user_id uuid)
returns jsonb language plpgsql security definer set search_path = ''
as $function$
declare
  v_res record;
  v_result jsonb;
  v_recovered jsonb := '[]'::jsonb;
  v_count integer := 0;
begin
  if coalesce(auth.jwt()->>'role','') <> 'service_role' then raise exception 'not_authorized'; end if;
  if p_user_id is null then raise exception 'invalid_user'; end if;
  for v_res in
    select r.request_id
      from appora_private.ai_credit_reservations r
     where r.user_id=p_user_id and r.status='reserved' and r.saved_app_id is null
       and r.created_at<now()-interval '10 minutes'
       and not exists (
         select 1 from public.ai_generation_jobs j
          where j.request_id=r.request_id and j.status in ('queued','running')
       )
     order by r.created_at for update skip locked
  loop
    v_result := appora_private.release_ai_credits(p_user_id,v_res.request_id,'stale_interrupted_request');
    if coalesce(v_result->>'status','')='released' then
      v_count:=v_count+1;
      v_recovered:=v_recovered||jsonb_build_array(jsonb_build_object(
        'request_id',v_res.request_id,
        'restored_credits',coalesce((v_result->>'restored_credits')::bigint,0)
      ));
    end if;
  end loop;
  return jsonb_build_object('ok',true,'recovered_count',v_count,'recovered',v_recovered);
end;
$function$;

create or replace function public.appora_recover_stale_ai_credit_reservations(p_user_id uuid)
returns jsonb language sql security definer set search_path = ''
as $function$ select appora_private.recover_stale_ai_credit_reservations(p_user_id); $function$;

revoke all on function public.appora_recover_stale_ai_credit_reservations(uuid) from public,anon,authenticated;
grant execute on function public.appora_recover_stale_ai_credit_reservations(uuid) to service_role;
