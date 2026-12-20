-- Crispy Chicken: server-side hardening. Run AFTER supabase_setup.sql (safe to run again).
-- 1) order-number format, field limits   2) forced defaults + validation + rate limit on INSERT
-- 3) closed orders can never be edited or reopened; history is append-only

-- ---- 1. constraints (NOT VALID = applies to new rows, never blocks existing ones) ----
alter table public.orders drop constraint if exists orders_order_number_format;
alter table public.orders add constraint orders_order_number_format check (order_number ~ '^[A-Za-z0-9-]{3,40}$') not valid;
alter table public.orders drop constraint if exists orders_field_limits;
alter table public.orders add constraint orders_field_limits check (
  length(customer_name)<=120 and length(customer_phone)<=20
  and coalesce(length(emirate),0)<=40 and coalesce(length(area),0)<=120 and coalesce(length(address),0)<=250
  and coalesce(length(map_link),0)<=500 and coalesce(length(notes),0)<=500
  and (map_link is null or map_link='' or map_link ~* '^https?://')
  and total<=10000 and pg_column_size(items)<=30000) not valid;

create index if not exists orders_phone_recent_idx on public.orders ((regexp_replace(customer_phone,'[^0-9]','','g')), created_at desc);

-- ---- 2. INSERT guard (runs as definer so it can count rows the customer cannot read) ----
create or replace function public.orders_before_insert() returns trigger
language plpgsql security definer set search_path=public as $$
declare n int; ph text;
begin
  new.status:='new'; new.created_at:=now(); new.updated_at:=null; new.eta:=null; new.reason:=null;
  new.status_history:=jsonb_build_array(jsonb_build_array('new',(extract(epoch from now())*1000)::bigint));
  -- items must be [[name, qty 1..99, price>=0], ...]
  if exists (select 1 from jsonb_array_elements(new.items) e
             where jsonb_typeof(e)<>'array' or jsonb_array_length(e)<3
                or jsonb_typeof(e->0)<>'string' or length(e->>0)>120
                or jsonb_typeof(e->1)<>'number' or (e->>1)::numeric<1 or (e->>1)::numeric>99
                or jsonb_typeof(e->2)<>'number' or (e->>2)::numeric<0) then
    raise exception 'bad_items';
  end if;
  ph:=regexp_replace(new.customer_phone,'[^0-9]','','g');
  select count(*) into n from public.orders where regexp_replace(customer_phone,'[^0-9]','','g')=ph and created_at>now()-interval '10 minutes';
  if n>=5 then raise exception 'rate_limited_phone'; end if;
  select count(*) into n from public.orders where created_at>now()-interval '1 minute';
  if n>=60 then raise exception 'rate_limited_global'; end if;
  return new;
end $$;
revoke all on function public.orders_before_insert() from public, anon, authenticated;
drop trigger if exists orders_before_insert on public.orders;
create trigger orders_before_insert before insert on public.orders for each row execute function public.orders_before_insert();

-- ---- 3. UPDATE guard ----
create or replace function public.orders_before_update() returns trigger
language plpgsql set search_path=public as $$
begin
  if old.status in ('delivered','cancelled') then raise exception 'order_closed'; end if;
  if new.status='new' and old.status<>'new' then raise exception 'cannot_reopen'; end if;
  if jsonb_array_length(new.status_history)<jsonb_array_length(old.status_history) then raise exception 'history_append_only'; end if;
  new.updated_at:=now();
  return new;
end $$;
revoke all on function public.orders_before_update() from public, anon, authenticated;
drop trigger if exists orders_before_update on public.orders;
create trigger orders_before_update before update on public.orders for each row execute function public.orders_before_update();
