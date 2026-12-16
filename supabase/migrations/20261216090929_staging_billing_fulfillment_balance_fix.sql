undefined
revoke all on function public.fulfill_payment_order(uuid) from public, anon, authenticated;
grant execute on function public.fulfill_payment_order(uuid) to service_role;
