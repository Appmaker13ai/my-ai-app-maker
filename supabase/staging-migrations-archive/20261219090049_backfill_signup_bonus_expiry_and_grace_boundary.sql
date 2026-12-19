update appora_private.credit_grants g
set expires_at = s.latest_subscription_end,
    metadata = g.metadata || jsonb_build_object(
      'subscription_expiry_attached', true,
      'subscription_expires_at', s.latest_subscription_end
    )
from (
  select user_id, max(ends_at) as latest_subscription_end
  from appora_private.billing_subscriptions
  group by user_id
) s
where g.user_id = s.user_id
  and g.grant_type = 'bonus'
  and g.source = 'signup_welcome_bonus'
  and g.expires_at is null;

create or replace function appora_private.consume_credits(
  p_user_id uuid, p_amount bigint, p_source text,
  p_idempotency_key text, p_metadata jsonb default '{}'::jsonb
)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_balance bigint;
  v_grant record;
  v_take bigint;
  v_left bigint;
  v_allocations jsonb := '[]'::jsonb;
begin
  if coalesce(auth.jwt() ->> 'role', '') <> 'service_role' then raise exception 'not_authorized'; end if;
  if p_user_id is null or p_amount <= 0 or p_amount > 1000000
     or p_idempotency_key is null or length(trim(p_idempotency_key))=0
     or p_source is null or length(trim(p_source))=0 then
    raise exception 'invalid_credit_debit';
  end if;

  insert into appora_private.credit_accounts(user_id) values (p_user_id)
    on conflict (user_id) do nothing;
  select balance into v_balance from appora_private.credit_accounts
    where user_id=p_user_id for update;

  if exists (select 1 from appora_private.credit_ledger
             where user_id=p_user_id and idempotency_key=p_idempotency_key) then
    return jsonb_build_object('ok',true,'duplicate',true,'balance',v_balance);
  end if;

  perform appora_private.expire_credit_grants(p_user_id);
  select balance into v_balance from appora_private.credit_accounts where user_id=p_user_id;
  if v_balance < p_amount then
    return jsonb_build_object('ok',false,'reason','insufficient_credits','balance',v_balance);
  end if;

  v_left:=p_amount;
  for v_grant in
    select id,remaining_amount
    from appora_private.credit_grants
    where user_id=p_user_id and remaining_amount>0
      and (
        expires_at is null or expires_at>now()
        or (grant_type in ('monthly_plan','yearly_plan','bonus')
            and expires_at>now()-interval '7 days')
      )
    order by expires_at asc nulls last,created_at asc
    for update
  loop
    exit when v_left=0;
    v_take:=least(v_left,v_grant.remaining_amount);
    update appora_private.credit_grants
    set remaining_amount=remaining_amount-v_take where id=v_grant.id;
    v_allocations:=v_allocations||jsonb_build_array(
      jsonb_build_object('grant_id',v_grant.id,'amount',v_take)
    );
    v_left:=v_left-v_take;
  end loop;

  if v_left<>0 then raise exception 'credit_grant_balance_mismatch'; end if;

  update appora_private.credit_accounts
  set balance=balance-p_amount,updated_at=now()
  where user_id=p_user_id returning balance into v_balance;

  insert into appora_private.credit_ledger(
    user_id,entry_type,amount,balance_after,source,idempotency_key,metadata
  ) values (
    p_user_id,'debit',-p_amount,v_balance,p_source,p_idempotency_key,
    coalesce(p_metadata,'{}'::jsonb)||jsonb_build_object('allocations',v_allocations)
  );
  return jsonb_build_object('ok',true,'duplicate',false,'balance',v_balance);
end;
$function$;

create or replace function appora_private.restore_ai_reservation_credits(
  p_user_id uuid, p_request_id uuid, p_restore_amount bigint, p_reason text
)
returns bigint
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_res appora_private.ai_credit_reservations%rowtype;
  v_item jsonb;
  v_grant_id uuid;
  v_alloc bigint;
  v_restore bigint;
  v_left bigint;
  v_total bigint:=0;
  v_balance bigint;
begin
  if coalesce(auth.jwt()->>'role','')<>'service_role' then raise exception 'not_authorized'; end if;
  select * into v_res from appora_private.ai_credit_reservations
  where request_id=p_request_id and user_id=p_user_id for update;
  if not found then raise exception 'ai_reservation_not_found'; end if;
  if p_restore_amount<0 or p_restore_amount>v_res.reserved_credits then
    raise exception 'invalid_ai_restore_amount';
  end if;

  v_left:=p_restore_amount;
  for v_item in
    select value from jsonb_array_elements(v_res.allocations) with ordinality as a(value,ord)
    order by ord desc
  loop
    exit when v_left=0;
    v_grant_id:=(v_item->>'grant_id')::uuid;
    v_alloc:=(v_item->>'amount')::bigint;
    v_restore:=least(v_left,v_alloc);

    update appora_private.credit_grants
    set remaining_amount=remaining_amount+v_restore
    where id=v_grant_id and user_id=p_user_id
      and (expires_at is null or expires_at>now()
        or (grant_type in ('monthly_plan','yearly_plan','bonus')
            and expires_at>now()-interval '7 days'))
      and remaining_amount+v_restore<=granted_amount;

    if found then
      v_total:=v_total+v_restore;
      v_left:=v_left-v_restore;
    end if;
  end loop;

  if v_total>0 then
    update appora_private.credit_accounts
    set balance=balance+v_total,updated_at=now()
    where user_id=p_user_id returning balance into v_balance;

    insert into appora_private.credit_ledger(
      user_id,entry_type,amount,balance_after,source,idempotency_key,metadata
    ) values (
      p_user_id,'refund',v_total,v_balance,'ai_'||p_reason||'_release',
      'ai-restore:'||p_request_id::text,
      jsonb_build_object('request_id',p_request_id,'requested_restore',p_restore_amount,
        'restored',v_total,'reason',p_reason)
    ) on conflict (user_id,idempotency_key) do nothing;
  end if;
  return v_total;
end;
$function$;

create or replace function public.get_billing_summary(p_user_id uuid)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_balance bigint;
  v_subscriptions jsonb;
  v_entitlements jsonb;
  v_payments jsonb;
  v_credit_history jsonb;
begin
  if coalesce(auth.jwt()->>'role','')<>'service_role' then raise exception 'not_authorized'; end if;
  perform appora_private.expire_credit_grants(p_user_id);

  select coalesce(a.balance,0) into v_balance
  from (select p_user_id as user_id) x
  left join appora_private.credit_accounts a on a.user_id=x.user_id;

  select coalesce(jsonb_agg(jsonb_build_object(
    'plan_code',s.plan_code,'billing_interval',s.billing_interval,
    'starts_at',s.starts_at,'ends_at',s.ends_at,'status',s.status
  ) order by s.ends_at desc),'[]'::jsonb)
  into v_subscriptions from appora_private.billing_subscriptions s
  where s.user_id=p_user_id and s.status='active' and s.ends_at>now();

  select coalesce(jsonb_agg(jsonb_build_object(
    'app_id',e.app_id,'entitlement_type',e.entitlement_type,
    'app_format',e.app_format,'created_at',e.created_at,'used_at',e.used_at
  ) order by e.created_at desc),'[]'::jsonb)
  into v_entitlements from appora_private.app_entitlements e where e.user_id=p_user_id;

  select coalesce(jsonb_agg(jsonb_build_object(
    'product_code',p.product_code,'amount_paise',p.amount_paise,
    'status',p.status,'fulfillment_status',p.fulfillment_status,'created_at',p.created_at
  ) order by p.created_at desc),'[]'::jsonb)
  into v_payments from (
    select * from public.payment_orders where user_id=p_user_id
    order by created_at desc limit 10
  ) p;

  select coalesce(jsonb_agg(jsonb_build_object(
    'entry_type',c.entry_type,'amount',c.amount,'balance_after',c.balance_after,
    'source',c.source,'reason',coalesce(c.metadata->>'reason',c.metadata->>'operation_type'),
    'created_at',c.created_at
  ) order by c.created_at desc),'[]'::jsonb)
  into v_credit_history from (
    select entry_type,amount,balance_after,source,metadata,created_at
    from appora_private.credit_ledger where user_id=p_user_id
    order by created_at desc limit 20
  ) c;

  return jsonb_build_object('balance',v_balance,'subscriptions',v_subscriptions,
    'entitlements',v_entitlements,'recent_payments',v_payments,
    'recent_credit_history',v_credit_history);
end;
$function$;

create or replace function public.fulfill_payment_order(p_order_id uuid)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_order public.payment_orders%rowtype;
  v_now timestamptz:=now();
  v_amount bigint;
  v_bonus bigint:=0;
  v_interval text;
  v_starts_at timestamptz;
  v_ends_at timestamptz;
  v_subscription_end timestamptz;
  v_previous_end timestamptz;
  v_active_end timestamptz;
  v_expiry timestamptz;
  v_result jsonb;
  v_balance bigint;
  v_grace_renewal boolean:=false;
begin
  if coalesce(auth.jwt()->>'role','')<>'service_role' then raise exception 'not_authorized'; end if;
  select * into v_order from public.payment_orders where id=p_order_id for update;
  if not found then raise exception 'payment_order_not_found'; end if;
  if v_order.fulfillment_status='fulfilled' then
    return jsonb_build_object('ok',true,'duplicate',true,'status','fulfilled');
  end if;
  if v_order.fulfillment_enabled is not true then
    return jsonb_build_object('ok',false,'eligible',false,'status','not_enabled');
  end if;
  if v_order.status<>'paid' or v_order.payment_captured is not true
     or v_order.razorpay_payment_id is null then raise exception 'payment_not_confirmed'; end if;

  case v_order.product_code
    when 'topup_mini' then v_amount:=20;
    when 'topup_29' then v_amount:=50;
    when 'topup_49' then v_amount:=100;
    when 'topup_starter' then v_amount:=50;
    when 'topup_smart' then v_amount:=100;
    when 'topup_99' then v_amount:=200;
    when 'topup_199' then v_amount:=500;
    when 'monthly_basic' then v_amount:=800; v_interval:='month';
    when 'monthly_pro' then v_amount:=1700; v_interval:='month';
    when 'monthly_business' then v_amount:=3500; v_interval:='month';
    when 'yearly_basic' then v_amount:=3000; v_interval:='year';
    when 'yearly_pro' then v_amount:=6500; v_interval:='year';
    when 'yearly_business' then v_amount:=16000; v_interval:='year';
    when 'app_html','app_apk','edit_html','edit_apk' then
      if v_order.app_id is null then raise exception 'app_id_required_for_entitlement'; end if;
      if not exists(select 1 from public.user_apps a where a.id=v_order.app_id and a.user_id=v_order.user_id) then
        raise exception 'app_not_owned_by_customer';
      end if;
      insert into appora_private.app_entitlements(
        user_id,app_id,payment_order_id,entitlement_type,app_format
      ) values (
        v_order.user_id,v_order.app_id,v_order.id,
        case when v_order.product_code like 'edit_%' then 'app_edit' else 'app_download' end,
        case when v_order.product_code like '%_html' then 'html' else 'apk' end
      );
      update public.payment_orders set fulfillment_status='fulfilled',fulfilled_at=v_now,updated_at=v_now
      where id=v_order.id;
      return jsonb_build_object('ok',true,'duplicate',false,'status','fulfilled',
        'entitlement',case when v_order.product_code like 'edit_%' then 'app_edit' else 'app_download' end,
        'format',case when v_order.product_code like '%_html' then 'html' else 'apk' end);
    else raise exception 'unsupported_product_code';
  end case;

  insert into appora_private.credit_accounts(user_id) values(v_order.user_id)
  on conflict(user_id) do nothing;
  perform 1 from appora_private.credit_accounts where user_id=v_order.user_id for update;

  if v_order.product_code like 'topup_%' then
    perform appora_private.expire_credit_grants(v_order.user_id);
    select max(s.ends_at) into v_subscription_end
    from appora_private.billing_subscriptions s
    where s.user_id=v_order.user_id and s.billing_interval in ('month','year')
      and s.status='active' and s.ends_at>v_now;
    v_expiry:=coalesce(v_subscription_end,v_now+interval '24 hours');

    v_result:=appora_private.grant_credits(
      v_order.user_id,v_amount,'topup',v_order.product_code,
      'payment:'||v_order.id::text||':topup',v_expiry,
      jsonb_build_object('payment_order_id',v_order.id,
        'razorpay_payment_id',v_order.razorpay_payment_id,
        'validity_policy',case when v_subscription_end is null
          then '24_hours_without_active_subscription' else 'active_subscription_expiry' end,
        'subscription_expires_at',v_subscription_end)
    );
  else
    select max(s.ends_at) into v_active_end
    from appora_private.billing_subscriptions s
    where s.user_id=v_order.user_id and s.billing_interval in ('month','year')
      and s.status='active' and s.ends_at>v_now;
    select max(s.ends_at) into v_previous_end
    from appora_private.billing_subscriptions s
    where s.user_id=v_order.user_id and s.billing_interval in ('month','year');

    v_starts_at:=greatest(coalesce((
      select max(s.ends_at) from appora_private.billing_subscriptions s
      where s.user_id=v_order.user_id and s.billing_interval=v_interval
        and s.status='active' and s.ends_at>v_now
    ),v_now),v_now);
    v_ends_at:=case when v_interval='month'
      then v_starts_at+interval '1 month' else v_starts_at+interval '1 year' end;

    v_grace_renewal:=v_active_end is null and v_previous_end is not null
      and v_previous_end<=v_now and v_previous_end+interval '7 days'>v_now;

    if v_previous_end is not null and v_active_end is null
       and v_previous_end+interval '7 days'<=v_now then
      update appora_private.credit_grants set expires_at=v_previous_end
      where user_id=v_order.user_id and grant_type='bonus'
        and source='signup_welcome_bonus' and expires_at is null;
    end if;

    perform appora_private.expire_credit_grants(v_order.user_id);

    if v_grace_renewal then
      update appora_private.credit_grants
      set expires_at=v_ends_at,
          metadata=metadata||jsonb_build_object(
            'carried_forward_on_renewal',true,'renewal_payment_order_id',v_order.id)
      where user_id=v_order.user_id
        and grant_type in ('monthly_plan','yearly_plan','bonus')
        and remaining_amount>0
        and (expires_at=v_previous_end
          or (grant_type='bonus' and source='signup_welcome_bonus' and expires_at is null));
    else
      update appora_private.credit_grants
      set expires_at=v_ends_at,
          metadata=metadata||jsonb_build_object('subscription_expires_at',v_ends_at)
      where user_id=v_order.user_id and grant_type='bonus'
        and source='signup_welcome_bonus' and expires_at is null;
    end if;

    insert into appora_private.billing_subscriptions(
      user_id,payment_order_id,plan_code,billing_interval,starts_at,ends_at,status
    ) values(v_order.user_id,v_order.id,v_order.product_code,v_interval,v_starts_at,v_ends_at,'active');

    v_result:=appora_private.grant_credits(
      v_order.user_id,v_amount,
      case when v_interval='month' then 'monthly_plan' else 'yearly_plan' end,
      v_order.product_code,'payment:'||v_order.id::text||':plan',v_ends_at,
      jsonb_build_object('payment_order_id',v_order.id,'plan_code',v_order.product_code,
        'period_end',v_ends_at,'renewal_grace_carry_forward',v_grace_renewal)
    );

    v_bonus:=100;
    v_result:=appora_private.grant_credits(
      v_order.user_id,v_bonus,'bonus','subscription_welcome_bonus',
      'payment:'||v_order.id::text||':bonus',v_ends_at,
      jsonb_build_object('payment_order_id',v_order.id,
        'reason','subscription_purchase_bonus','bonus_credits',v_bonus,
        'renewal_grace_carry_forward',v_grace_renewal)
    );
  end if;

  select balance into v_balance from appora_private.credit_accounts where user_id=v_order.user_id;
  update public.payment_orders set fulfillment_status='fulfilled',fulfilled_at=v_now,updated_at=v_now
  where id=v_order.id;

  return jsonb_build_object('ok',true,'duplicate',false,'status','fulfilled',
    'credits',v_amount,'bonus_credits',v_bonus,'balance',v_balance);
end;
$function$;
