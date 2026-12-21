-- 05: server-side order total validation + secret tracking links
-- Run AFTER 01 and 02. Safe to re-run.

-- ===== A. approved price table (not readable by customers) =====
create table if not exists public.menu_prices(name text primary key, price numeric(10,2) not null check(price>=0));
alter table public.menu_prices enable row level security;
alter table public.menu_prices force row level security;
revoke all on public.menu_prices from anon, authenticated;
insert into public.menu_prices(name,price) values
  ('Saving Meal Original',24),
  ('Super Meal Original',47),
  ('Ideal Meal Original',69),
  ('Special Family Original',89),
  ('Mega Meal Original',105),
  ('Crispy Strips Original Meal',22),
  ('Strips Family Original',79),
  ('DAILY OFFER Original Meal',33),
  ('Daily Original Meal',16),
  ('Saving Meal Spicy',24),
  ('Super Meal Spicy',47),
  ('Ideal Meal Spicy',69),
  ('Special Family Spicy',89),
  ('Mega Meal Spicy',105),
  ('Crispy Strips Spicy Meal',22),
  ('Strips Family Spicy',79),
  ('DAILY OFFER Spicy Meal',33),
  ('Daily Spicy Meal',16),
  ('Super Meal - Mix',47),
  ('Ideal Meal Mix',69),
  ('Special Family Mix',89),
  ('Mega Meal Mix',105),
  ('Strips Family - Mix',79),
  ('Economy Meal-Mix',128),
  ('DAILY OFFER MIX Meal',33),
  ('Daily MIX Meal',16),
  ('Volcano Sandwich Single',13),
  ('Volcano Sandwich Double',17),
  ('Twist Original Sandwiches',7),
  ('Tornado Original Sandwich',9),
  ('Supreme Original Sandwich',7),
  ('Super Crunchy Or Sandwich',7),
  ('Dynamite Spicy Sandwich',8),
  ('Shawarma Original Sandwich',7),
  ('Max Double Sandwich',15),
  ('Chicken Burger Sandwich',7),
  ('Beef Burger Sandwich',7),
  ('Fajita Sandwiches',8),
  ('Buffalo Sandwich',10),
  ('Twist Spicy Sandwiches',7),
  ('Tornado Spicy Sandwiche',9),
  ('Supreme Spicy Sandwich',7),
  ('Super Crunchy Spicy Sandwich',7),
  ('Shawarma Spicy Sandwich',7),
  ('Fajita Spicy Sandwiches',8),
  ('Steak Sandwich',15),
  ('Volcano Combo Single',18),
  ('Volcano Combo Double',22),
  ('Twin Twist Original',18),
  ('TWIN BEEF BURGER',19),
  ('Beef Burger Combo',12),
  ('TWIN Chicken Burger',19),
  ('Chicken Bueger Combo',12),
  ('Max Double Combo',20),
  ('Twin SUPREM MIX',18),
  ('Twin Twist Mix',18),
  ('Fajita Combo',13),
  ('Suprem Or Combo',12),
  ('Twist Or Combo',12),
  ('Super Crunchy Or Combo',12),
  ('Tornado Or Combo',14),
  ('Twin Suprem Spicy',18),
  ('Twin Twist Spicy',18),
  ('Supreme Spicy Combo',12),
  ('Twist Spicy Combo',12),
  ('Super Crunchy Spicy Combo',12),
  ('Tornado Spicy Combo',14),
  ('Fajita Spicy Combo',13),
  ('Steak Combo',20),
  ('White Rice',4),
  ('Spiced Rice',5),
  ('Crispy Rice',10),
  ('Gravey Sauce',1),
  ('Garlic - Small',1),
  ('Coleslaw Small',3),
  ('Coleslaw Large',7),
  ('French Fries Small',2),
  ('French Fries-Box',10),
  ('Snack Box Original Meal',15),
  ('Snack Box Spicy Meal',15),
  ('Crispy Snack Original Meal',15),
  ('Crispy Snack Spicy Meal',15)
on conflict(name) do update set price=excluded.price;

-- ===== B. secret tracking token =====
alter table public.orders add column if not exists track_token text;
do $$ begin
  if not exists (select 1 from pg_constraint where conname='orders_track_token_fmt') then
    alter table public.orders add constraint orders_track_token_fmt check (track_token is null or track_token ~ '^[a-f0-9]{32}$');
  end if;
end $$;
create unique index if not exists orders_track_token_uidx on public.orders(track_token) where track_token is not null;
grant insert (track_token) on public.orders to anon, authenticated;

-- ===== C. replace insert guard: now also validates prices, fee and total =====
create or replace function public.orders_before_insert() returns trigger
language plpgsql security definer set search_path=public as $$
declare n int; ph text; e jsonb; cfg jsonb; maxpct numeric:=0; base numeric; unit numeric;
        sum_t numeric:=0; fee numeric:=0;
begin
  new.status:='new'; new.created_at:=now(); new.updated_at:=null; new.eta:=null; new.reason:=null;
  new.status_history:=jsonb_build_array(jsonb_build_array('new',(extract(epoch from now())*1000)::bigint));
  if new.track_token is null then raise exception 'bad_token'; end if;
  if exists (select 1 from jsonb_array_elements(new.items) x
             where jsonb_typeof(x)<>'array' or jsonb_array_length(x)<3
                or jsonb_typeof(x->0)<>'string' or length(x->>0)>120
                or jsonb_typeof(x->1)<>'number' or (x->>1)::numeric<1 or (x->>1)::numeric>99
                or jsonb_typeof(x->2)<>'number' or (x->>2)::numeric<0) then
    raise exception 'bad_items';
  end if;
  -- price check: published admin config wins, else approved table; discount can't exceed the biggest offer
  select data into cfg from public.menu_config where id=1;
  cfg:=coalesce(cfg,'{}'::jsonb);
  if jsonb_typeof(cfg->'offers')='array' then
    select coalesce(max((o->>'pct')::numeric),0) into maxpct from jsonb_array_elements(cfg->'offers') o where (o->>'pct') ~ '^[0-9.]+$';
  end if;
  for e in select * from jsonb_array_elements(new.items) loop
    base:=null;
    if (cfg->'prices'->>(e->>0)) ~ '^[0-9.]+$' then base:=(cfg->'prices'->>(e->>0))::numeric; end if;
    if base is null and jsonb_typeof(cfg->'items')='array' then
      select (c->>'price')::numeric into base from jsonb_array_elements(cfg->'items') c where c->>'name'=e->>0 and (c->>'price') ~ '^[0-9.]+$' limit 1;
    end if;
    if base is null then select price into base from public.menu_prices where name=e->>0; end if;
    if base is null then raise exception 'unknown_item'; end if;
    unit:=(e->>2)::numeric;
    if unit>base+0.01 or unit<round(base*(100-maxpct))/100-0.01 then raise exception 'price_mismatch'; end if;
    sum_t:=sum_t+unit*(e->>1)::numeric;
  end loop;
  if new.order_type='delivery' then fee:=5; end if;
  if abs(new.total-(round(sum_t*100)/100+fee))>0.01 then raise exception 'total_mismatch'; end if;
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

-- ===== D. customer tracking by secret token (returns only this one order) =====
create or replace function public.track_order(p_token text) returns jsonb
language sql security definer stable set search_path=public as $$
  select jsonb_build_object('i',order_number,'ty',order_type,'n',split_part(customer_name,' ',1),'tot',total,
    's',status,'h',status_history,'e',coalesce(eta,''),'r',coalesce(reason,''),'lg',language)
  from public.orders where track_token=p_token and p_token ~ '^[a-f0-9]{32}$' limit 1
$$;
revoke all on function public.track_order(text) from public;
grant execute on function public.track_order(text) to anon, authenticated;
