create or replace function appora_private.expire_credit_grants(p_user_id uuid)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_grant record;
  v_balance bigint;
  v_expired bigint := 0;
  v_count integer := 0;
begin
  if coalesce(auth.jwt() ->> 'role', '') <> 'service_role' then
    raise exception 'not_authorized';
  end if;
  if p_user_id is null then raise exception 'invalid_user'; end if;
  insert into appora_private.credit_accounts(user_id)
  values (p_user_id) on conflict (user_id) do nothing;
  select balance into v_balance
  from appora_private.credit_accounts where user_id=p_user_id for update;

  for v_grant in
    select id, remaining_amount
    from appora_private.credit_grants
    where user_id=p_user_id and remaining_amount>0 and expires_at is not null
      and case when grant_type in ('monthly_plan','yearly_plan','bonus')
        then expires_at + interval '7 days' <= now()
        else expires_at <= now() end
    for update
  loop
    update appora_private.credit_grants set remaining_amount=0
    where id=v_grant.id and user_id=p_user_id
    returning v_grant.remaining_amount into v_expired;
    if v_expired>0 then
      update appora_private.credit_accounts
      set balance=greatest(balance-v_expired,0),updated_at=now()
      where user_id=p_user_id returning balance into v_balance;
      insert into appora_private.credit_ledger(
        user_id,grant_id,entry_type,amount,balance_after,source,idempotency_key,metadata
      ) values (
        p_user_id,v_grant.id,'expiry',-v_expired,v_balance,'grant_expiry',
        'expiry:'||v_grant.id::text,
        jsonb_build_object('expired_at',now(),'policy','subscription_7_day_grace')
      ) on conflict (user_id,idempotency_key) do nothing;
      v_count:=v_count+1;
      v_expired:=v_expired+v_grant.remaining_amount;
    end if;
  end loop;

  select balance into v_balance from appora_private.credit_accounts where user_id=p_user_id;
  return jsonb_build_object('ok',true,'expired_grants',v_count,
    'expired_credits',v_expired,'balance',coalesce(v_balance,0));
end;
$function$;

revoke all on function appora_private.expire_credit_grants(uuid) from public, anon, authenticated;
grant execute on function appora_private.expire_credit_grants(uuid) to service_role;
