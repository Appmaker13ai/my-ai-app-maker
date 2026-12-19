alter table public.payment_orders
  drop constraint if exists payment_orders_product_code_check;
alter table public.payment_orders
  add constraint payment_orders_product_code_check
  check (product_code = any (array[
    'app_html','app_apk','edit_html','edit_apk',
    'topup_mini','topup_starter','topup_smart','topup_29','topup_49',
    'topup_99','topup_199',
    'monthly_basic','monthly_pro','monthly_business',
    'yearly_basic','yearly_pro','yearly_business'
  ]::text[]));

create or replace function public.sync_customer_profile()
returns trigger
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_balance bigint;
  v_grant_id uuid;
  v_bonus_key text;
begin
  if coalesce(new.raw_user_meta_data ->> 'account_type', '') = 'generated_app_user' then
    delete from public.customer_profiles where user_id = new.id;
    return new;
  end if;

  insert into public.customer_profiles (user_id, full_name, email, phone)
  values (
    new.id,
    coalesce(new.raw_user_meta_data ->> 'full_name', ''),
    coalesce(new.email, ''),
    nullif(new.raw_user_meta_data ->> 'phone', '')
  )
  on conflict (user_id) do update
  set email = excluded.email,
      full_name = case when excluded.full_name <> '' then excluded.full_name else public.customer_profiles.full_name end,
      phone = coalesce(excluded.phone, public.customer_profiles.phone);

  if tg_op = 'INSERT' then
    v_bonus_key := 'welcome-bonus:' || new.id::text;
    insert into appora_private.credit_accounts(user_id)
    values (new.id) on conflict (user_id) do nothing;

    select balance into v_balance
    from appora_private.credit_accounts
    where user_id = new.id for update;

    if not exists (
      select 1 from appora_private.credit_ledger
      where user_id = new.id and idempotency_key = v_bonus_key
    ) then
      insert into appora_private.credit_grants(
        user_id, grant_type, source, granted_amount, remaining_amount,
        expires_at, idempotency_key, metadata
      ) values (
        new.id, 'bonus', 'signup_welcome_bonus', 100, 100,
        null, v_bonus_key,
        jsonb_build_object('reason','new_customer_signup','bonus_credits',100)
      ) returning id into v_grant_id;

      update appora_private.credit_accounts
      set balance = balance + 100, updated_at = now()
      where user_id = new.id returning balance into v_balance;

      insert into appora_private.credit_ledger(
        user_id, grant_id, entry_type, amount, balance_after,
        source, idempotency_key, metadata
      ) values (
        new.id, v_grant_id, 'grant', 100, v_balance,
        'signup_welcome_bonus', v_bonus_key,
        jsonb_build_object('reason','new_customer_signup','bonus_credits',100)
      );
    end if;
  end if;
  return new;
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
  v_now timestamptz := now();
  v_amount bigint;
  v_bonus bigint := 0;
  v_interval text;
  v_starts_at timestamptz;
  v_ends_at timestamptz;
  v_subscription_end timestamptz;
  v_expiry timestamptz;
  v_result jsonb;
  v_balance bigint;
begin
  if coalesce(auth.jwt() ->> 'role', '') <> 'service_role' then
    raise exception 'not_authorized';
  end if;

  select * into v_order from public.payment_orders where id = p_order_id for update;
  if not found then raise exception 'payment_order_not_found'; end if;
  if v_order.fulfillment_status = 'fulfilled' then
    return jsonb_build_object('ok', true, 'duplicate', true, 'status', 'fulfilled');
  end if;
  if v_order.fulfillment_enabled is not true then
    return jsonb_build_object('ok', false, 'eligible', false, 'status', 'not_enabled');
  end if;
  if v_order.status <> 'paid' or v_order.payment_captured is not true
     or v_order.razorpay_payment_id is null then
    raise exception 'payment_not_confirmed';
  end if;

  case v_order.product_code
    when 'topup_mini' then v_amount := 20;
    when 'topup_29' then v_amount := 50;
    when 'topup_49' then v_amount := 100;
    when 'topup_starter' then v_amount := 50;
    when 'topup_smart' then v_amount := 100;
    when 'topup_99' then v_amount := 200;
    when 'topup_199' then v_amount := 500;
    when 'monthly_basic' then v_amount := 800; v_interval := 'month';
    when 'monthly_pro' then v_amount := 1700; v_interval := 'month';
    when 'monthly_business' then v_amount := 3500; v_interval := 'month';
    when 'yearly_basic' then v_amount := 3000; v_interval := 'year';
    when 'yearly_pro' then v_amount := 6500; v_interval := 'year';
    when 'yearly_business' then v_amount := 16000; v_interval := 'year';
    when 'app_html', 'app_apk', 'edit_html', 'edit_apk' then
      if v_order.app_id is null then raise exception 'app_id_required_for_entitlement'; end if;
      if not exists (
        select 1 from public.user_apps a
        where a.id = v_order.app_id and a.user_id = v_order.user_id
      ) then raise exception 'app_not_owned_by_customer'; end if;
      insert into appora_private.app_entitlements(
        user_id, app_id, payment_order_id, entitlement_type, app_format
      ) values (
        v_order.user_id, v_order.app_id, v_order.id,
        case when v_order.product_code like 'edit_%' then 'app_edit' else 'app_download' end,
        case when v_order.product_code like '%_html' then 'html' else 'apk' end
      );
      update public.payment_orders
      set fulfillment_status = 'fulfilled', fulfilled_at = v_now, updated_at = v_now
      where id = v_order.id;
      return jsonb_build_object(
        'ok', true, 'duplicate', false, 'status', 'fulfilled',
        'entitlement', case when v_order.product_code like 'edit_%' then 'app_edit' else 'app_download' end,
        'format', case when v_order.product_code like '%_html' then 'html' else 'apk' end
      );
    else raise exception 'unsupported_product_code';
  end case;

  if v_order.product_code like 'topup_%' then
    select max(s.ends_at) into v_subscription_end
    from appora_private.billing_subscriptions s
    where s.user_id = v_order.user_id
      and s.billing_interval in ('month', 'year')
      and s.status = 'active' and s.ends_at > v_now;
    v_expiry := coalesce(v_subscription_end, v_now + interval '24 hours');

    v_result := appora_private.grant_credits(
      v_order.user_id, v_amount, 'topup', v_order.product_code,
      'payment:' || v_order.id::text || ':topup', v_expiry,
      jsonb_build_object(
        'payment_order_id', v_order.id,
        'razorpay_payment_id', v_order.razorpay_payment_id,
        'validity_policy', case
          when v_subscription_end is null then '24_hours_without_active_subscription'
          else 'active_subscription_expiry'
        end,
        'subscription_expires_at', v_subscription_end
      )
    );
  else
    select max(s.ends_at) into v_starts_at
    from appora_private.billing_subscriptions s
    where s.user_id = v_order.user_id
      and s.billing_interval = v_interval
      and s.status = 'active' and s.ends_at > v_now;
    v_starts_at := greatest(coalesce(v_starts_at, v_now), v_now);
    v_ends_at := case
      when v_interval = 'month' then v_starts_at + interval '1 month'
      else v_starts_at + interval '1 year'
    end;

    insert into appora_private.billing_subscriptions(
      user_id, payment_order_id, plan_code, billing_interval, starts_at, ends_at, status
    ) values (
      v_order.user_id, v_order.id, v_order.product_code, v_interval, v_starts_at, v_ends_at, 'active'
    );

    v_result := appora_private.grant_credits(
      v_order.user_id, v_amount,
      case when v_interval = 'month' then 'monthly_plan' else 'yearly_plan' end,
      v_order.product_code, 'payment:' || v_order.id::text || ':plan', v_ends_at,
      jsonb_build_object('payment_order_id', v_order.id, 'plan_code', v_order.product_code, 'period_end', v_ends_at)
    );
  end if;

  select balance into v_balance from appora_private.credit_accounts where user_id = v_order.user_id;
  update public.payment_orders
  set fulfillment_status = 'fulfilled', fulfilled_at = v_now, updated_at = v_now
  where id = v_order.id;

  return jsonb_build_object(
    'ok', true, 'duplicate', false, 'status', 'fulfilled',
    'credits', v_amount, 'bonus_credits', v_bonus, 'balance', v_balance
  );
end;
$function$;
