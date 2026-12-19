-- Make release safe when a reserve request never reached the database.
-- This lets the application always attempt a release after an uncertain reserve response.
create or replace function appora_private.release_ai_credits(
  p_user_id uuid,
  p_request_id uuid,
  p_reason text default 'failed'
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_res appora_private.ai_credit_reservations%rowtype;
  v_restored bigint;
  v_balance bigint;
begin
  if coalesce(auth.jwt()->>'role','') <> 'service_role' then
    raise exception 'not_authorized';
  end if;

  select * into v_res
    from appora_private.ai_credit_reservations
   where request_id=p_request_id and user_id=p_user_id
   for update;

  if not found then
    return jsonb_build_object(
      'ok',true,'duplicate',false,'status','not_found',
      'restored_credits',0
    );
  end if;

  if v_res.status='released' then
    select balance into v_balance
      from appora_private.credit_accounts
     where user_id=p_user_id;
    return jsonb_build_object(
      'ok',true,'duplicate',true,'status','released','balance',v_balance
    );
  end if;

  if v_res.status<>'reserved' then
    raise exception 'ai_reservation_already_settled';
  end if;

  v_restored := appora_private.restore_ai_reservation_credits(
    p_user_id,p_request_id,v_res.reserved_credits,p_reason
  );

  update appora_private.ai_credit_reservations
     set status='released',updated_at=now()
   where request_id=p_request_id;

  select balance into v_balance
    from appora_private.credit_accounts
   where user_id=p_user_id;

  return jsonb_build_object(
    'ok',true,'duplicate',false,'status','released',
    'restored_credits',v_restored,'balance',v_balance
  );
end;
$function$;

revoke all on function appora_private.release_ai_credits(uuid,uuid,text)
  from public, anon, authenticated;
grant execute on function appora_private.release_ai_credits(uuid,uuid,text)
  to service_role;
