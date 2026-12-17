-- Fix AI reservation refunds to use an allowed credit-ledger entry type.
-- The ledger constraint permits grant/debit/expiry/refund/adjustment only.
create or replace function appora_private.restore_ai_reservation_credits(
  p_user_id uuid,
  p_request_id uuid,
  p_restore_amount bigint,
  p_reason text
)
returns bigint
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_res appora_private.ai_credit_reservations%rowtype;
  v_item jsonb;
  v_grant_id uuid;
  v_alloc bigint;
  v_restore bigint;
  v_left bigint;
  v_total bigint := 0;
  v_balance bigint;
begin
  if coalesce(auth.jwt()->>'role', '') <> 'service_role' then
    raise exception 'not_authorized';
  end if;

  select * into v_res
    from appora_private.ai_credit_reservations
   where request_id=p_request_id and user_id=p_user_id
   for update;
  if not found then
    raise exception 'ai_reservation_not_found';
  end if;
  if p_restore_amount < 0 or p_restore_amount > v_res.reserved_credits then
    raise exception 'invalid_ai_restore_amount';
  end if;

  v_left := p_restore_amount;
  for v_item in
    select value
      from jsonb_array_elements(v_res.allocations) with ordinality as a(value,ord)
     order by ord desc
  loop
    exit when v_left=0;
    v_grant_id := (v_item->>'grant_id')::uuid;
    v_alloc := (v_item->>'amount')::bigint;
    v_restore := least(v_left,v_alloc);

    update appora_private.credit_grants
       set remaining_amount=remaining_amount+v_restore
     where id=v_grant_id
       and user_id=p_user_id
       and (expires_at is null or expires_at>now())
       and remaining_amount+v_restore<=granted_amount;

    if found then
      v_total := v_total+v_restore;
      v_left := v_left-v_restore;
    end if;
  end loop;

  if v_total>0 then
    update appora_private.credit_accounts
       set balance=balance+v_total,updated_at=now()
     where user_id=p_user_id
     returning balance into v_balance;

    insert into appora_private.credit_ledger(
      user_id,entry_type,amount,balance_after,source,idempotency_key,metadata
    ) values (
      p_user_id,'refund',v_total,v_balance,'ai_'||p_reason||'_release',
      'ai-restore:'||p_request_id::text,
      jsonb_build_object(
        'request_id',p_request_id,
        'requested_restore',p_restore_amount,
        'restored',v_total,
        'reason',p_reason
      )
    ) on conflict (user_id,idempotency_key) do nothing;
  end if;

  return v_total;
end;
$function$;

revoke all on function appora_private.restore_ai_reservation_credits(uuid,uuid,bigint,text)
  from public, anon, authenticated;
grant execute on function appora_private.restore_ai_reservation_credits(uuid,uuid,bigint,text)
  to service_role;
