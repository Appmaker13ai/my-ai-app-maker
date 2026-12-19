create table if not exists appora_private.ai_edit_failure_limits (
  user_id uuid not null,
  app_id uuid not null,
  consecutive_failures integer not null default 0 check (consecutive_failures >= 0),
  blocked_until timestamptz,
  last_failure_at timestamptz,
  updated_at timestamptz not null default now(),
  primary key (user_id, app_id)
);

alter table appora_private.ai_edit_failure_limits enable row level security;
revoke all on appora_private.ai_edit_failure_limits from public, anon, authenticated;
grant all on appora_private.ai_edit_failure_limits to service_role;

create or replace function appora_private.check_ai_edit_limit(p_user_id uuid, p_app_id uuid)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, appora_private, public
as $$
declare v_row appora_private.ai_edit_failure_limits%rowtype;
begin
  if not exists (select 1 from public.user_apps where id=p_app_id and user_id=p_user_id) then
    return jsonb_build_object('ok',false,'error','App not found or access denied.');
  end if;
  select * into v_row from appora_private.ai_edit_failure_limits
   where user_id=p_user_id and app_id=p_app_id for update;
  if not found then return jsonb_build_object('ok',true,'allowed',true,'consecutive_failures',0); end if;
  if v_row.blocked_until is not null and v_row.blocked_until>now() then
    return jsonb_build_object('ok',true,'allowed',false,'consecutive_failures',v_row.consecutive_failures,
      'blocked_until',v_row.blocked_until,
      'retry_after_seconds',greatest(1,ceil(extract(epoch from (v_row.blocked_until-now())))::integer));
  end if;
  if v_row.blocked_until is not null and v_row.blocked_until<=now() then
    update appora_private.ai_edit_failure_limits set consecutive_failures=0,blocked_until=null,updated_at=now()
     where user_id=p_user_id and app_id=p_app_id;
    return jsonb_build_object('ok',true,'allowed',true,'consecutive_failures',0);
  end if;
  return jsonb_build_object('ok',true,'allowed',true,'consecutive_failures',v_row.consecutive_failures);
end;
$$;

create or replace function appora_private.record_ai_edit_failure(p_user_id uuid,p_app_id uuid)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, appora_private, public
as $$
declare v_count integer; v_blocked_until timestamptz;
begin
  if not exists (select 1 from public.user_apps where id=p_app_id and user_id=p_user_id) then
    return jsonb_build_object('ok',false,'error','App not found or access denied.');
  end if;
  insert into appora_private.ai_edit_failure_limits(user_id,app_id,consecutive_failures,last_failure_at,updated_at)
  values(p_user_id,p_app_id,1,now(),now())
  on conflict(user_id,app_id) do update
    set consecutive_failures=case
      when appora_private.ai_edit_failure_limits.blocked_until is not null
       and appora_private.ai_edit_failure_limits.blocked_until<=now() then 1
      else appora_private.ai_edit_failure_limits.consecutive_failures+1 end,
      blocked_until=null,last_failure_at=now(),updated_at=now()
  returning consecutive_failures into v_count;
  if v_count>=3 then
    v_blocked_until:=now()+interval '30 minutes';
    update appora_private.ai_edit_failure_limits set blocked_until=v_blocked_until,updated_at=now()
     where user_id=p_user_id and app_id=p_app_id;
  end if;
  return jsonb_build_object('ok',true,'consecutive_failures',v_count,'blocked',(v_blocked_until is not null),
    'blocked_until',v_blocked_until);
end;
$$;

create or replace function appora_private.reset_ai_edit_failures(p_user_id uuid,p_app_id uuid)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, appora_private, public
as $$
begin
  if not exists (select 1 from public.user_apps where id=p_app_id and user_id=p_user_id) then
    return jsonb_build_object('ok',false,'error','App not found or access denied.');
  end if;
  insert into appora_private.ai_edit_failure_limits(user_id,app_id,consecutive_failures,blocked_until,updated_at)
  values(p_user_id,p_app_id,0,null,now())
  on conflict(user_id,app_id) do update set consecutive_failures=0,blocked_until=null,updated_at=now();
  return jsonb_build_object('ok',true,'consecutive_failures',0);
end;
$$;

revoke all on function appora_private.check_ai_edit_limit(uuid,uuid) from public,anon,authenticated;
revoke all on function appora_private.record_ai_edit_failure(uuid,uuid) from public,anon,authenticated;
revoke all on function appora_private.reset_ai_edit_failures(uuid,uuid) from public,anon,authenticated;
grant execute on function appora_private.check_ai_edit_limit(uuid,uuid) to service_role;
grant execute on function appora_private.record_ai_edit_failure(uuid,uuid) to service_role;
grant execute on function appora_private.reset_ai_edit_failures(uuid,uuid) to service_role;