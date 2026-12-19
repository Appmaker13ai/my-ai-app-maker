alter table appora_private.app_entitlements add column if not exists used_at timestamptz;

create or replace function public.complete_app_edit(
  p_user_id uuid, p_app_id uuid, p_app_format text, p_html_content text
)
returns jsonb language plpgsql security definer set search_path = ''
as $function$
declare v_entitlement_id uuid;
begin
  if coalesce(auth.jwt() ->> 'role','') <> 'service_role' then raise exception 'not_authorized'; end if;
  if p_user_id is null or p_app_id is null or p_app_format not in ('html','apk')
     or p_html_content is null or length(p_html_content)<100 or length(p_html_content)>2000000 then
    raise exception 'invalid_app_edit';
  end if;
  if not exists(select 1 from public.user_apps where id=p_app_id and user_id=p_user_id for update) then
    raise exception 'app_not_owned_by_customer';
  end if;
  select id into v_entitlement_id from appora_private.app_entitlements
  where user_id=p_user_id and app_id=p_app_id and entitlement_type='app_edit'
    and app_format=p_app_format and used_at is null
  order by created_at asc for update skip locked limit 1;
  if v_entitlement_id is null then raise exception 'no_unused_edit_entitlement'; end if;
  update public.user_apps set html_content=p_html_content,updated_at=now()
  where id=p_app_id and user_id=p_user_id;
  update appora_private.app_entitlements set used_at=now()
  where id=v_entitlement_id and user_id=p_user_id and used_at is null;
  return jsonb_build_object('ok',true,'used_entitlement_id',v_entitlement_id,'app_id',p_app_id,'app_format',p_app_format);
end;
$function$;
revoke all on function public.complete_app_edit(uuid,uuid,text,text) from public,anon,authenticated;
grant execute on function public.complete_app_edit(uuid,uuid,text,text) to service_role;
