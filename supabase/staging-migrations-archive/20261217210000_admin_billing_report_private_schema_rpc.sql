create or replace function public.admin_billing_report()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_customers jsonb;
  v_payments jsonb;
  v_subscriptions jsonb;
  v_entitlements jsonb;
  v_credit_grants jsonb;
begin
  if coalesce(auth.jwt() ->> 'role', '') <> 'service_role' then
    raise exception 'not_authorized';
  end if;

  select coalesce(jsonb_agg(row_data order by created_at desc), '[]'::jsonb)
    into v_customers
  from (
    select p.created_at,
      jsonb_build_object(
        'user_id', p.user_id, 'full_name', p.full_name, 'email', p.email,
        'phone', p.phone, 'created_at', p.created_at,
        'apps_created', coalesce(a.apps_created, 0),
        'credit_balance', coalesce(c.balance, 0)
      ) as row_data
    from public.customer_profiles p
    left join (
      select user_id, count(*)::integer as apps_created
      from public.user_apps group by user_id
    ) a on a.user_id = p.user_id
    left join appora_private.credit_accounts c on c.user_id = p.user_id
    order by p.created_at desc limit 500
  ) customer_rows;

  select coalesce(jsonb_agg(row_data order by created_at desc), '[]'::jsonb)
    into v_payments
  from (
    select created_at, jsonb_build_object(
      'id', id, 'user_id', user_id, 'product_code', product_code,
      'amount_paise', amount_paise, 'currency', currency, 'status', status,
      'created_at', created_at, 'paid_at', paid_at,
      'fulfillment_status', fulfillment_status
    ) as row_data
    from public.payment_orders order by created_at desc limit 500
  ) payment_rows;

  select coalesce(jsonb_agg(row_data order by ends_at desc), '[]'::jsonb)
    into v_subscriptions
  from (
    select ends_at, jsonb_build_object(
      'user_id', user_id, 'plan_code', plan_code,
      'billing_interval', billing_interval, 'status', status,
      'starts_at', starts_at, 'ends_at', ends_at
    ) as row_data
    from appora_private.billing_subscriptions
    order by ends_at desc limit 500
  ) subscription_rows;

  select coalesce(jsonb_agg(row_data order by created_at desc), '[]'::jsonb)
    into v_entitlements
  from (
    select created_at, jsonb_build_object(
      'user_id', user_id, 'app_id', app_id,
      'entitlement_type', entitlement_type, 'app_format', app_format,
      'created_at', created_at, 'used_at', used_at
    ) as row_data
    from appora_private.app_entitlements
    order by created_at desc limit 500
  ) entitlement_rows;

  select coalesce(jsonb_agg(row_data order by created_at desc), '[]'::jsonb)
    into v_credit_grants
  from (
    select created_at, jsonb_build_object(
      'user_id', user_id, 'grant_type', grant_type, 'source', source,
      'granted_amount', granted_amount, 'remaining_amount', remaining_amount,
      'expires_at', expires_at, 'created_at', created_at
    ) as row_data
    from appora_private.credit_grants
    order by created_at desc limit 500
  ) grant_rows;

  return jsonb_build_object(
    'customers', v_customers, 'payments', v_payments,
    'subscriptions', v_subscriptions, 'entitlements', v_entitlements,
    'credit_grants', v_credit_grants,
    'limits', jsonb_build_object(
      'customers', 500, 'payments', 500, 'subscriptions', 500,
      'entitlements', 500, 'credit_grants', 500
    )
  );
end;
$function$;

revoke all on function public.admin_billing_report() from public, anon, authenticated;
grant execute on function public.admin_billing_report() to service_role;
