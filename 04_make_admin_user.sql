-- Gives the admin role to the staff login. Change the email, run once in Supabase > SQL Editor.
-- The user must already exist (Authentication > Users > Add user). Then sign out and sign in again.
update auth.users
set raw_app_meta_data = coalesce(raw_app_meta_data,'{}'::jsonb) || '{"role":"admin"}'::jsonb
where email = 'info.uae@crispychicken.rest';

-- Check: both triggers must be listed (orders_before_insert, orders_before_update)
select tgname from pg_trigger where tgrelid='public.orders'::regclass and not tgisinternal;
