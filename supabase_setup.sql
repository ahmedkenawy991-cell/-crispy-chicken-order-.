-- Crispy Chicken: align database with index.html and admin.html
create extension if not exists pgcrypto;
create table if not exists public.orders (
 id uuid primary key default gen_random_uuid(), order_number text not null unique,
 created_at timestamptz not null default now(), updated_at timestamptz,
 status text not null default 'new' check(status in ('new','received','confirmed','preparing','ready','out','delivered','cancelled')),
 order_type text not null check(order_type in ('delivery','pickup')), customer_name text not null, customer_phone text not null,
 emirate text, area text, address text, map_link text, notes text,
 payment_method text not null check(payment_method in ('cash','card')), items jsonb not null default '[]'::jsonb,
 total numeric(10,2) not null check(total>=0), language text not null default 'ar' check(language in ('ar','en')),
 status_history jsonb not null default '[]'::jsonb, eta text, reason text
);
alter table public.orders add column if not exists status_history jsonb not null default '[]'::jsonb;
alter table public.orders add column if not exists eta text;
alter table public.orders add column if not exists reason text;
alter table public.orders add column if not exists updated_at timestamptz;
create unique index if not exists orders_order_number_uidx on public.orders(order_number);
create index if not exists orders_created_at_idx on public.orders(created_at desc);
alter table public.orders enable row level security;
alter table public.orders force row level security;
revoke all on public.orders from anon, authenticated;
grant insert (order_number,order_type,customer_name,customer_phone,emirate,area,address,map_link,notes,payment_method,items,total,language) on public.orders to anon,authenticated;
grant select on public.orders to authenticated;
grant update (status,status_history,eta,reason,updated_at) on public.orders to authenticated;
do $$ declare p record; begin
 for p in select policyname from pg_policies where schemaname='public' and tablename='orders' loop
  execute format('drop policy if exists %I on public.orders',p.policyname);
 end loop;
end $$;
create policy "customers_insert_new_orders" on public.orders for insert to anon,authenticated with check (
 status='new' and length(trim(customer_name)) between 1 and 120
 and length(regexp_replace(customer_phone,'[^0-9]','','g')) between 9 and 15
 and jsonb_typeof(items)='array' and jsonb_array_length(items) between 1 and 60 and total>=0
);
create policy "admins_read_orders" on public.orders for select to authenticated using ((auth.jwt()->'app_metadata'->>'role')='admin');
create policy "admins_update_orders" on public.orders for update to authenticated using ((auth.jwt()->'app_metadata'->>'role')='admin') with check ((auth.jwt()->'app_metadata'->>'role')='admin');

create table if not exists public.menu_config(id integer primary key check(id=1),data jsonb not null default '{}'::jsonb,updated_at timestamptz not null default now());
insert into public.menu_config(id,data) values(1,'{}'::jsonb) on conflict(id) do nothing;
alter table public.menu_config enable row level security;
alter table public.menu_config force row level security;
revoke all on public.menu_config from anon,authenticated;
grant select on public.menu_config to anon,authenticated;
grant insert,update on public.menu_config to authenticated;
drop policy if exists "public_read_menu_config" on public.menu_config;
drop policy if exists "admins_write_menu_config" on public.menu_config;
create policy "public_read_menu_config" on public.menu_config for select to anon,authenticated using(true);
create policy "admins_write_menu_config" on public.menu_config for all to authenticated using ((auth.jwt()->'app_metadata'->>'role')='admin') with check ((auth.jwt()->'app_metadata'->>'role')='admin');

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('menu-images','menu-images',true,15728640,array['image/jpeg','image/png','image/webp'])
on conflict(id) do update set public=true,file_size_limit=15728640,allowed_mime_types=array['image/jpeg','image/png','image/webp'];
drop policy if exists "public_read_crispy_menu_images" on storage.objects;
drop policy if exists "admins_upload_crispy_menu_images" on storage.objects;
drop policy if exists "admins_delete_crispy_menu_images" on storage.objects;
create policy "public_read_crispy_menu_images" on storage.objects for select to anon,authenticated using(bucket_id='menu-images');
create policy "admins_upload_crispy_menu_images" on storage.objects for insert to authenticated with check(bucket_id='menu-images' and (auth.jwt()->'app_metadata'->>'role')='admin');
create policy "admins_delete_crispy_menu_images" on storage.objects for delete to authenticated using(bucket_id='menu-images' and (auth.jwt()->'app_metadata'->>'role')='admin');
-- Admin Auth user must have app_metadata.role = 'admin'. Never expose service_role/secret keys in HTML.
