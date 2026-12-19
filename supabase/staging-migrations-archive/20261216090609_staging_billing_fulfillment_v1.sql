create schema if not exists appora_private;

create table if not exists appora_private.billing_subscriptions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  payment_order_id uuid not null unique references public.payment_orders(id) on delete restrict,
  plan_code text not null check (plan_code in ('monthly_basic','monthly_pro','monthly_business','yearly_basic','yearly_pro','yearly_business')),
  billing_interval text not null check (billing_interval in ('month','year')),
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  status text not null default 'active' check (status in ('active','expired','cancelled')),
  created_at timestamptz not null default now(),
  check (ends_at > starts_at)
);
alter table appora_private.billing_subscriptions enable row level security;
revoke all on appora_private.billing_subscriptions from public, anon, authenticated;
grant all on appora_private.billing_subscriptions to service_role;

create table if not exists appora_private.app_entitlements (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  app_id uuid not null references public.user_apps(id) on delete cascade,
  payment_order_id uuid not null unique references public.payment_orders(id) on delete restrict,
  entitlement_type text not null check (entitlement_type in ('app_download','app_edit')),
  app_format text not null check (app_format in ('html','apk')),
  created_at timestamptz not null default now()
);
alter table appora_private.app_entitlements enable row level security;
revoke all on appora_private.app_entitlements from public, anon, authenticated;
grant all on appora_private.app_entitlements to service_role;

alter table public.payment_orders
  add column if not exists fulfillment_status text not null default 'pending'
    check (fulfillment_status in ('pending','fulfilled')),
  add column if not exists fulfilled_at timestamptz;

create or replace function public.fulfill_payment_order(p_order_id uuid)
returns jsonb language plpgsql security definer set search_path = ''
as $function$
declare
  v_order public.payment_orders%rowtype;
  v_now timestamptz := now();
  v_amount bigint;
  v_bonus bigint := 0;
  v_interval text;
  v_starts_at timestamptz;
  v_ends_at timestamptz;
  v_month_end timestamptz;
  v_expiry timestamptz;
  v_result jsonb;
begin
  if coalesce(auth.jwt() ->> 'role', '') <> 'service_role' then raise exception 'not_authorized'; end if;
  select * into v_order from public.payment_orders where id=p_order_id for update;
  if not found then raise exception 'payment_order_not_found'; end if;
  if v_order.fulfillment_status='fulfilled' then return jsonb_build_object('ok',true,'duplicate',true,'status','fulfilled'); end if;
  if v_order.status<>'paid' or v_order.payment_captured is not true or v_order.razorpay_payment_id is null then raise exception 'payment_not_confirmed'; end if;

  case v_order.product_code
    when 'topup_mini' then v_amount:=20;
    when 'topup_starter' then v_amount:=50;
    when 'topup_smart' then v_amount:=100;
    when 'monthly_basic' then v_amount:=300; v_bonus:=20; v_interval:='month';
    when 'monthly_pro' then v_amount:=800; v_bonus:=50; v_interval:='month';
    when 'monthly_business' then v_amount:=2000; v_bonus:=100; v_interval:='month';
    when 'yearly_basic' then v_amount:=3600; v_bonus:=100; v_interval:='year';
    when 'yearly_pro' then v_amount:=9600; v_bonus:=100; v_interval:='year';
    when 'yearly_business' then v_amount:=24000; v_bonus:=100; v_interval:='year';
    when 'app_html','app_apk','edit_html','edit_apk' then
      if v_order.app_id is null then raise exception 'app_id_required_for_entitlement'; end if;
      if not exists(select 1 from public.user_apps a where a.id=v_order.app_id and a.user_id=v_order.user_id) then raise exception 'app_not_owned_by_customer'; end if;
      insert into appora_private.app_entitlements(user_id,app_id,payment_order_id,entitlement_type,app_format)
      values(v_order.user_id,v_order.app_id,v_order.id,
        case when v_order.product_code like 'edit_%' then 'app_edit' else 'app_download' end,
        case when v_order.product_code like '%_html' then 'html' else 'apk' end);
      update public.payment_orders set fulfillment_status='fulfilled',fulfilled_at=v_now,updated_at=v_now where id=v_order.id;
      return jsonb_build_object('ok',true,'duplicate',false,'status','fulfilled','entitlement',case when v_order.product_code like 'edit_%' then 'app_edit' else 'app_download' end,'format',case when v_order.product_code like '%_html' then 'html' else 'apk' end);
    else raise exception 'unsupported_product_code';
  end case;

  if v_order.product_code like 'topup_%' then
    select max(s.ends_at) into v_month_end from appora_private.billing_subscriptions s
    where s.user_id=v_order.user_id and s.billing_interval='month' and s.status='active' and s.ends_at>v_now;
    v_expiry:=greatest(coalesce(v_month_end,v_now+interval '7 days'),v_now+interval '7 days');
    v_result:=appora_private.grant_credits(v_order.user_id,v_amount,'topup',v_order.product_code,
      'payment:'||v_order.id::text||':topup',v_expiry,
      jsonb_build_object('payment_order_id',v_order.id,'razorpay_payment_id',v_order.razorpay_payment_id));
  else
    select max(s.ends_at) into v_starts_at from appora_private.billing_subscriptions s
    where s.user_id=v_order.user_id and s.billing_interval=v_interval and s.status='active' and s.ends_at>v_now;
    v_starts_at:=greatest(coalesce(v_starts_at,v_now),v_now);
    v_ends_at:=case when v_interval='month' then v_starts_at+interval '1 month' else v_starts_at+interval '1 year' end;
    insert into appora_private.billing_subscriptions(user_id,payment_order_id,plan_code,billing_interval,starts_at,ends_at,status)
    values(v_order.user_id,v_order.id,v_order.product_code,v_interval,v_starts_at,v_ends_at,'active');
    v_result:=appora_private.grant_credits(v_order.user_id,v_amount,
      case when v_interval='month' then 'monthly_plan' else 'yearly_plan' end,
      v_order.product_code,'payment:'||v_order.id::text||':plan',v_ends_at,
      jsonb_build_object('payment_order_id',v_order.id,'plan_code',v_order.product_code,'period_end',v_ends_at));
    if v_bonus>0 then
      perform appora_private.grant_credits(v_order.user_id,v_bonus,'bonus',v_order.product_code||'_bonus',
        'payment:'||v_order.id::text||':bonus',v_ends_at,
        jsonb_build_object('payment_order_id',v_order.id,'plan_code',v_order.product_code,'bonus',true));
    end if;
  end if;
  update public.payment_orders set fulfillment_status='fulfilled',fulfilled_at=v_now,updated_at=v_now where id=v_order.id;
  return jsonb_build_object('ok',true,'duplicate',false,'status','fulfilled','credits',v_amount,'bonus_credits',v_bonus,'balance',v_result->'balance');
end;
$function$;

revoke all on function public.fulfill_payment_order(uuid) from public,anon,authenticated;
grant execute on function public.fulfill_payment_order(uuid) to service_role;
