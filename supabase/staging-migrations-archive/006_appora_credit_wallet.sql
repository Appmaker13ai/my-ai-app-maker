-- APPORA AI credit wallet foundation.
-- Not live billing: grants are callable only by trusted server-side service_role code.
-- Do not expose this schema through the Supabase Data API.

create schema if not exists appora_private;
revoke all on schema appora_private from public, anon, authenticated;
grant usage on schema appora_private to service_role;

create table if not exists appora_private.credit_accounts (
  user_id uuid primary key references auth.users(id) on delete cascade,
  balance bigint not null default 0 check (balance >= 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists appora_private.credit_grants (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  grant_type text not null check (grant_type in ('topup','monthly_plan','yearly_plan','bonus','refund','admin_adjustment')),
  source text not null,
  granted_amount bigint not null check (granted_amount > 0),
  remaining_amount bigint not null check (remaining_amount >= 0 and remaining_amount <= granted_amount),
  expires_at timestamptz,
  idempotency_key text not null,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  unique (user_id, idempotency_key)
);

create index if not exists credit_grants_user_expiry_idx
  on appora_private.credit_grants (user_id, expires_at, created_at)
  where remaining_amount > 0;

create table if not exists appora_private.credit_ledger (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  grant_id uuid references appora_private.credit_grants(id) on delete set null,
  entry_type text not null check (entry_type in ('grant','debit','expiry','refund','adjustment')),
  amount bigint not null check (amount <> 0),
  balance_after bigint not null check (balance_after >= 0),
  source text not null,
  idempotency_key text not null,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  unique (user_id, idempotency_key)
);

create index if not exists credit_ledger_user_created_idx
  on appora_private.credit_ledger (user_id, created_at desc);

alter table appora_private.credit_accounts enable row level security;
alter table appora_private.credit_grants enable row level security;
alter table appora_private.credit_ledger enable row level security;
revoke all on all tables in schema appora_private from public, anon, authenticated;
grant select, insert, update, delete on all tables in schema appora_private to service_role;

create or replace function appora_private.grant_credits(
  p_user_id uuid,
  p_amount bigint,
  p_grant_type text,
  p_source text,
  p_idempotency_key text,
  p_expires_at timestamptz default null,
  p_metadata jsonb default '{}'::jsonb
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $appora$
declare
  v_balance bigint;
  v_grant_id uuid;
begin
  if coalesce(auth.jwt() ->> 'role', '') <> 'service_role' then
    raise exception 'not_authorized';
  end if;
  if p_user_id is null or p_amount <= 0 or p_amount > 1000000
     or p_idempotency_key is null or length(trim(p_idempotency_key)) = 0
     or p_grant_type not in ('topup','monthly_plan','yearly_plan','bonus','refund','admin_adjustment')
     or p_source is null or length(trim(p_source)) = 0 then
    raise exception 'invalid_credit_grant';
  end if;

  insert into appora_private.credit_accounts(user_id) values (p_user_id)
    on conflict (user_id) do nothing;
  select balance into v_balance from appora_private.credit_accounts
    where user_id = p_user_id for update;

  if exists (select 1 from appora_private.credit_ledger
             where user_id = p_user_id and idempotency_key = p_idempotency_key) then
    return jsonb_build_object('ok', true, 'duplicate', true, 'balance', v_balance);
  end if;

  insert into appora_private.credit_grants(
    user_id, grant_type, source, granted_amount, remaining_amount,
    expires_at, idempotency_key, metadata
  ) values (
    p_user_id, p_grant_type, p_source, p_amount, p_amount,
    p_expires_at, p_idempotency_key, coalesce(p_metadata, '{}'::jsonb)
  ) returning id into v_grant_id;

  update appora_private.credit_accounts
    set balance = balance + p_amount, updated_at = now()
    where user_id = p_user_id returning balance into v_balance;

  insert into appora_private.credit_ledger(
    user_id, grant_id, entry_type, amount, balance_after, source, idempotency_key, metadata
  ) values (
    p_user_id, v_grant_id, 'grant', p_amount, v_balance, p_source,
    p_idempotency_key, coalesce(p_metadata, '{}'::jsonb)
  );
  return jsonb_build_object('ok', true, 'duplicate', false, 'balance', v_balance, 'grant_id', v_grant_id);
end;
$appora$;

create or replace function appora_private.consume_credits(
  p_user_id uuid,
  p_amount bigint,
  p_source text,
  p_idempotency_key text,
  p_metadata jsonb default '{}'::jsonb
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $appora$
declare
  v_balance bigint;
  v_grant record;
  v_take bigint;
  v_left bigint;
  v_allocations jsonb := '[]'::jsonb;
begin
  if coalesce(auth.jwt() ->> 'role', '') <> 'service_role' then
    raise exception 'not_authorized';
  end if;
  if p_user_id is null or p_amount <= 0 or p_amount > 1000000
     or p_idempotency_key is null or length(trim(p_idempotency_key)) = 0
     or p_source is null or length(trim(p_source)) = 0 then
    raise exception 'invalid_credit_debit';
  end if;

  insert into appora_private.credit_accounts(user_id) values (p_user_id)
    on conflict (user_id) do nothing;
  select balance into v_balance from appora_private.credit_accounts
    where user_id = p_user_id for update;

  if exists (select 1 from appora_private.credit_ledger
             where user_id = p_user_id and idempotency_key = p_idempotency_key) then
    return jsonb_build_object('ok', true, 'duplicate', true, 'balance', v_balance);
  end if;

  -- Expire unused lots before calculating the spendable balance.
  for v_grant in
    select id, remaining_amount from appora_private.credit_grants
    where user_id = p_user_id and remaining_amount > 0 and expires_at <= now()
    for update
  loop
    update appora_private.credit_grants set remaining_amount = 0 where id = v_grant.id;
    update appora_private.credit_accounts
      set balance = greatest(balance - v_grant.remaining_amount, 0), updated_at = now()
      where user_id = p_user_id returning balance into v_balance;
    insert into appora_private.credit_ledger(
      user_id, grant_id, entry_type, amount, balance_after, source, idempotency_key, metadata
    ) values (
      p_user_id, v_grant.id, 'expiry', -v_grant.remaining_amount, v_balance, 'grant_expiry',
      'expiry:' || v_grant.id::text, jsonb_build_object('expired_at', now())
    ) on conflict (user_id, idempotency_key) do nothing;
  end loop;

  select balance into v_balance from appora_private.credit_accounts where user_id = p_user_id;
  if v_balance < p_amount then
    return jsonb_build_object('ok', false, 'reason', 'insufficient_credits', 'balance', v_balance);
  end if;

  v_left := p_amount;
  for v_grant in
    select id, remaining_amount from appora_private.credit_grants
    where user_id = p_user_id and remaining_amount > 0
      and (expires_at is null or expires_at > now())
    order by expires_at asc nulls last, created_at asc
    for update
  loop
    exit when v_left = 0;
    v_take := least(v_left, v_grant.remaining_amount);
    update appora_private.credit_grants
      set remaining_amount = remaining_amount - v_take where id = v_grant.id;
    v_allocations := v_allocations || jsonb_build_array(
      jsonb_build_object('grant_id', v_grant.id, 'amount', v_take)
    );
    v_left := v_left - v_take;
  end loop;

  update appora_private.credit_accounts
    set balance = balance - p_amount, updated_at = now()
    where user_id = p_user_id returning balance into v_balance;
  insert into appora_private.credit_ledger(
    user_id, entry_type, amount, balance_after, source, idempotency_key, metadata
  ) values (
    p_user_id, 'debit', -p_amount, v_balance, p_source, p_idempotency_key,
    coalesce(p_metadata, '{}'::jsonb) || jsonb_build_object('allocations', v_allocations)
  );
  return jsonb_build_object('ok', true, 'duplicate', false, 'balance', v_balance);
end;
$appora$;

revoke all on function appora_private.grant_credits(uuid,bigint,text,text,text,timestamptz,jsonb) from public, anon, authenticated;
revoke all on function appora_private.consume_credits(uuid,bigint,text,text,jsonb) from public, anon, authenticated;
grant execute on function appora_private.grant_credits(uuid,bigint,text,text,text,timestamptz,jsonb) to service_role;
grant execute on function appora_private.consume_credits(uuid,bigint,text,text,jsonb) to service_role;

-- No customer-facing balance API, payment webhook, or automatic credit grants are enabled here.
-- Integrate those only after payment verification and per-action credit costs are approved.