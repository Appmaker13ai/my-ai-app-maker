alter table appora_private.ai_edit_failure_limits
  add column if not exists provider_cooldown_until timestamptz;

create or replace function appora_private.check_ai_edit_limit(p_user_id uuid,p_app_id uuid)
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
  if v_row.provider_cooldown_until is not null and v_row.provider_cooldown_until>now() then
    return jsonb_build_object('ok',true,'allowed',false,'blocked_reason','provider_cooldown',
      'consecutive_failures',v_row.consecutive_failures,'blocked_until',v_row.provider_cooldown_until,
      'retry_after_seconds',greatest(1,ceil(extract(epoch from (v_row.provider_cooldown_until-now())))::integer));
  end if;
  if v_row.blocked_until is not null and v_row.blocked_until>now() then
    return jsonb_build_object('ok',true,'allowed',false,'blocked_reason','failed_attempts',
      'consecutive_failures',v_row.consecutive_failures,'blocked_until',v_row.blocked_until,
      'retry_after_seconds',greatest(1,ceil(extract(epoch from (v_row.blocked_until-now())))::integer));
  end if;
  if v_row.blocked_until is not null and v_row.blocked_until<=now() then
    update appora_private.ai_edit_failure_limits set consecutive_failures=0,blocked_until=null,updated_at=now()
     where user_id=p_user_id and app_id=p_app_id;
    return jsonb_build_object('ok',true,'allowed',true,'consecutive_failures',0);
  end if;
  if v_row.provider_cooldown_until is not null and v_row.provider_cooldown_until<=now() then
    update appora_private.ai_edit_failure_limits set provider_cooldown_until=null,updated_at=now()
     where user_id=p_user_id and app_id=p_app_id;
  end if;
  return jsonb_build_object('ok',true,'allowed',true,'consecutive_failures',v_row.consecutive_failures);
end;
$$;

create or replace function appora_private.set_ai_edit_provider_cooldown(p_user_id uuid,p_app_id uuid)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, appora_private, public
as $$
declare v_until timestamptz;
begin
  if not exists (select 1 from public.user_apps where id=p_app_id and user_id=p_user_id) then
    return jsonb_build_object('ok',false,'error','App not found or access denied.');
  end if;
  v_until:=now()+interval '1 minute';
  insert into appora_private.ai_edit_failure_limits(user_id,app_id,consecutive_failures,provider_cooldown_until,updated_at)
  values(p_user_id,p_app_id,0,v_until,now())
  on conflict(user_id,app_id) do update
    set provider_cooldown_until=v_until,updated_at=now();
  return jsonb_build_object('ok',true,'provider_cooldown_until',v_until);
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
  insert into appora_private.ai_edit_failure_limits(user_id,app_id,consecutive_failures,blocked_until,provider_cooldown_until,updated_at)
  values(p_user_id,p_app_id,0,null,null,now())
  on conflict(user_id,app_id) do update
    set consecutive_failures=0,blocked_until=null,provider_cooldown_until=null,updated_at=now();
  return jsonb_build_object('ok',true,'consecutive_failures',0);
end;
$$;

revoke all on function appora_private.set_ai_edit_provider_cooldown(uuid,uuid) from public,anon,authenticated;
grant execute on function appora_private.set_ai_edit_provider_cooldown(uuid,uuid) to service_role;

create or replace function public.appora_set_ai_edit_provider_cooldown(p_user_id uuid,p_app_id uuid)
returns jsonb language sql security definer
set search_path = pg_catalog, appora_private, public
as $$ select appora_private.set_ai_edit_provider_cooldown(p_user_id,p_app_id); $$;
revoke all on function public.appora_set_ai_edit_provider_cooldown(uuid,uuid) from public,anon,authenticated;
grant execute on function public.appora_set_ai_edit_provider_cooldown(uuid,uuid) to service_role;
