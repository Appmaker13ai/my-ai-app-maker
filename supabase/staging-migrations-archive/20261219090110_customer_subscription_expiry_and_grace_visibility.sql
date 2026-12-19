create or replace function public.get_billing_summary(p_user_id uuid)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_balance bigint;
  v_subscriptions jsonb;
  v_latest_subscription jsonb;
  v_entitlements jsonb;
  v_payments jsonb;
  v_credit_history jsonb;
begin
  if coalesce(auth.jwt()->>'role','')<>'service_role' then
    raise exception 'not_authorized';
  end if;
  perform appora_private.expire_credit_grants(p_user_id);

  select coalesce(a.balance,0) into v_balance
  from (select p_user_id as user_id) x
  left join appora_private.credit_accounts a on a.user_id=x.user_id;

  select coalesce(jsonb_agg(jsonb_build_object(
    'plan_code',s.plan_code,'billing_interval',s.billing_interval,
    'starts_at',s.starts_at,'ends_at',s.ends_at,'status',s.status
  ) order by s.ends_at desc),'[]'::jsonb)
  into v_subscriptions
  from appora_private.billing_subscriptions s
  where s.user_id=p_user_id and s.status='active' and s.ends_at>now();

  select case when s.payment_order_id is null then null else jsonb_build_object(
    'plan_code',s.plan_code,'billing_interval',s.billing_interval,
    'starts_at',s.starts_at,'ends_at',s.ends_at,'status',s.status,
    'grace_deadline',s.ends_at+interval '7 days',
    'grace_active',s.ends_at<=now() and s.ends_at+interval '7 days'>now()
  ) end
  into v_latest_subscription
  from (
    select * from appora_private.billing_subscriptions
    where user_id=p_user_id
    order by ends_at desc,created_at desc limit 1
  ) s;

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

  return jsonb_build_object(
    'balance',v_balance,'subscriptions',v_subscriptions,
    'latest_subscription',v_latest_subscription,'entitlements',v_entitlements,
    'recent_payments',v_payments,'recent_credit_history',v_credit_history
  );
end;
$function$;
