-- Rental booking backend: one shop per Supabase project.
-- Run this whole file once in the Supabase SQL editor.

create extension if not exists pgcrypto;

create type user_role as enum ('customer', 'owner');
create type booking_status as enum ('pending', 'confirmed', 'returned', 'cancelled');
create type extra_charge as enum ('day', 'once');

create table settings (
  id int primary key default 1 check (id = 1),
  name text not null default 'My Rentals',
  currency text not null default 'PHP',
  tax_pct numeric(5,2) not null default 0,
  deposit_pct numeric(5,2) not null default 20,
  max_days int not null default 14,
  max_qty int not null default 5,
  min_notice_days int not null default 0,
  auto_confirm boolean not null default false,
  promo_code text,
  promo_pct numeric(5,2) not null default 0,
  loyalty_after int not null default 0,
  loyalty_pct numeric(5,2) not null default 0,
  closed_dates date[] not null default '{}',
  pay_text text not null default '',
  faq text not null default '',
  contact text not null default ''
);
insert into settings default values on conflict do nothing;

create table profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null default '',
  phone text not null default '',
  role user_role not null default 'customer',
  created_at timestamptz not null default now()
);

create table items (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  category text not null default 'General',
  price_per_day numeric(12,2) not null check (price_per_day >= 0),
  units int not null check (units >= 0),
  note text not null default '',
  image_url text,
  active boolean not null default true,
  created_at timestamptz not null default now()
);

create table extras (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  price numeric(12,2) not null check (price >= 0),
  charge extra_charge not null default 'once',
  active boolean not null default true
);

create table bookings (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  user_id uuid not null references auth.users(id),
  item_id uuid not null references items(id),
  item_name text not null,
  qty int not null check (qty > 0),
  start_date date not null,
  end_date date not null,
  customer_name text not null,
  phone text not null,
  email text not null default '',
  notes text not null default '',
  extras jsonb not null default '[]',
  promo text,
  total numeric(12,2) not null,
  deposit numeric(12,2) not null,
  deposit_paid boolean not null default false,
  status booking_status not null default 'pending',
  stripe_session_id text,
  created_at timestamptz not null default now(),
  check (end_date >= start_date)
);
create index on bookings (item_id, start_date, end_date);
create index on bookings (user_id);

create table reviews (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid not null unique references bookings(id) on delete cascade,
  item_id uuid not null references items(id) on delete cascade,
  user_id uuid not null references auth.users(id),
  author text not null,
  stars int not null check (stars between 1 and 5),
  body text not null default '',
  created_at timestamptz not null default now()
);

create table receipts (
  id uuid primary key default gen_random_uuid(),
  number text not null unique,
  booking_id uuid not null references bookings(id) on delete cascade,
  user_id uuid not null references auth.users(id),
  amount numeric(12,2) not null,
  currency text not null default 'PHP',
  method text not null default 'card',
  stripe_payment_intent text,
  paid_at timestamptz not null default now()
);

create view item_ratings as
  select item_id, round(avg(stars), 1) as avg_stars, count(*) as reviews from reviews group by item_id;

-- ---------- helpers ----------
create or replace function is_owner() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from profiles where id = auth.uid() and role = 'owner')
$$;

create or replace function handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  -- works for email sign-up (full_name, phone sent by the site) and Google sign-in (name from Google)
  insert into profiles (id, full_name, phone) values (new.id,
    coalesce(new.raw_user_meta_data->>'full_name', new.raw_user_meta_data->>'name', ''),
    coalesce(new.raw_user_meta_data->>'phone', ''));
  return new;
end $$;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function handle_new_user();

-- ---------- row level security (the roles and permissions) ----------
alter table settings enable row level security;
alter table profiles enable row level security;
alter table items enable row level security;
alter table extras enable row level security;
alter table bookings enable row level security;
alter table reviews enable row level security;

create policy settings_read on settings for select using (true);
create policy settings_write on settings for update using (is_owner()) with check (is_owner());

create policy items_read on items for select using (active or is_owner());
create policy items_write on items for all using (is_owner()) with check (is_owner());
create policy extras_read on extras for select using (active or is_owner());
create policy extras_write on extras for all using (is_owner()) with check (is_owner());

-- customers read only their own bookings; owners read all. Nobody inserts directly:
-- customers book through create_booking(), which validates and prices on the server.
create policy bookings_read on bookings for select using (user_id = auth.uid() or is_owner());
create policy bookings_owner_update on bookings for update using (is_owner()) with check (is_owner());
create policy bookings_owner_delete on bookings for delete using (is_owner());

create policy reviews_read on reviews for select using (true);
create policy reviews_owner_delete on reviews for delete using (is_owner());

-- customers read only their own receipts; owners read all. Receipts are created by the
-- Stripe webhook (service role) or by mark_paid() below, never directly from the browser.
alter table receipts enable row level security;
create policy receipts_read on receipts for select using (user_id = auth.uid() or is_owner());

create policy profiles_read on profiles for select using (id = auth.uid() or is_owner());
create policy profiles_update_self on profiles for update using (id = auth.uid()) with check (id = auth.uid());
revoke update on profiles from authenticated, anon;
grant update (full_name, phone) on profiles to authenticated;   -- customers cannot change their own role

-- ---------- availability ----------
create or replace function availability(p_item uuid, p_from date, p_to date) returns int
language plpgsql stable security definer set search_path = public as $$
declare v_units int; v_worst int; v_closed date[];
begin
  select units into v_units from items where id = p_item and active;
  if v_units is null then return 0; end if;
  select closed_dates into v_closed from settings where id = 1;
  if exists (select 1 from generate_series(p_from, p_to, interval '1 day') g where g::date = any (v_closed)) then
    return 0;
  end if;
  select coalesce(max(used), 0) into v_worst from (
    select coalesce((select sum(qty) from bookings k
                      where k.item_id = p_item and k.status in ('pending', 'confirmed')
                        and k.start_date <= g::date and k.end_date >= g::date), 0) as used
    from generate_series(p_from, p_to, interval '1 day') g
  ) t;
  return greatest(0, v_units - v_worst);
end $$;
grant execute on function availability(uuid, date, date) to anon, authenticated;

-- ---------- create a booking (server-side rules and pricing) ----------
create or replace function create_booking(
  p_item uuid, p_qty int, p_from date, p_to date,
  p_name text, p_phone text, p_email text, p_notes text,
  p_extras uuid[], p_promo text
) returns bookings
language plpgsql security definer set search_path = public as $$
declare
  s settings; it items; x extras; nb bookings;
  v_days int; v_free int; v_base numeric; v_x numeric := 0; v_names jsonb := '[]'::jsonb;
  v_sub0 numeric; v_promo numeric := 0; v_loy numeric := 0; v_disc numeric;
  v_sub numeric; v_tax numeric; v_total numeric; v_dep numeric; v_done int;
begin
  if auth.uid() is null then raise exception 'Log in to book'; end if;
  select * into s from settings where id = 1;
  select * into it from items where id = p_item and active for update;  -- row lock serializes bookings per item
  if not found then raise exception 'Item not found'; end if;

  v_days := (p_to - p_from) + 1;
  if v_days < 1 then raise exception 'Return date must be on or after pick-up'; end if;
  if v_days > s.max_days then raise exception 'Maximum rental is % days', s.max_days; end if;
  if p_qty < 1 or p_qty > s.max_qty then raise exception 'Quantity must be between 1 and %', s.max_qty; end if;
  if p_from < current_date + s.min_notice_days then raise exception 'Book at least % day(s) ahead', s.min_notice_days; end if;
  if length(trim(coalesce(p_name, ''))) < 2 or length(regexp_replace(coalesce(p_phone, ''), '\D', '', 'g')) < 7 then
    raise exception 'Name and phone are required';
  end if;

  v_free := availability(p_item, p_from, p_to);
  if p_qty > v_free then raise exception 'Only % available for those dates', v_free; end if;

  v_base := p_qty * it.price_per_day * v_days;
  for x in select * from extras where id = any (coalesce(p_extras, '{}')) and active loop
    v_x := v_x + case when x.charge = 'day' then x.price * v_days * p_qty else x.price end;
    v_names := v_names || to_jsonb(x.name);
  end loop;
  v_sub0 := v_base + v_x;

  if coalesce(s.promo_code, '') <> '' and upper(trim(coalesce(p_promo, ''))) = upper(s.promo_code) then
    v_promo := v_sub0 * s.promo_pct / 100;
  end if;
  if s.loyalty_after > 0 then
    select count(*) into v_done from bookings where user_id = auth.uid() and status = 'returned';
    if v_done >= s.loyalty_after then v_loy := v_sub0 * s.loyalty_pct / 100; end if;
  end if;
  v_disc := greatest(v_promo, v_loy);
  v_sub := v_sub0 - v_disc;
  v_tax := v_sub * s.tax_pct / 100;
  v_total := round(v_sub + v_tax, 2);
  v_dep := round(v_total * s.deposit_pct / 100, 2);

  insert into bookings (code, user_id, item_id, item_name, qty, start_date, end_date,
                        customer_name, phone, email, notes, extras, promo, total, deposit, status)
  values (upper(substr(md5(random()::text || clock_timestamp()::text), 1, 7)), auth.uid(), it.id, it.name,
          p_qty, p_from, p_to, trim(p_name), trim(p_phone), trim(coalesce(p_email, '')), left(coalesce(p_notes, ''), 300),
          v_names, case when v_promo > 0 and v_promo >= v_loy then upper(trim(p_promo)) end,
          v_total, v_dep, case when s.auto_confirm then 'confirmed' else 'pending' end::booking_status)
  returning * into nb;
  return nb;
end $$;
revoke execute on function create_booking(uuid,int,date,date,text,text,text,text,uuid[],text) from public, anon;
grant execute on function create_booking(uuid,int,date,date,text,text,text,text,uuid[],text) to authenticated;

-- ---------- customer cancel (own booking, before pick-up) or owner cancel ----------
create or replace function cancel_booking(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  update bookings set status = 'cancelled'
   where id = p_id and status in ('pending', 'confirmed')
     and (is_owner() or (user_id = auth.uid() and start_date > current_date));
  if not found then raise exception 'This booking can no longer be cancelled'; end if;
end $$;
revoke execute on function cancel_booking(uuid) from public, anon;
grant execute on function cancel_booking(uuid) to authenticated;

-- ---------- reviews only after the owner marks the booking returned ----------
create or replace function add_review(p_booking uuid, p_stars int, p_body text) returns void
language plpgsql security definer set search_path = public as $$
declare bk bookings;
begin
  select * into bk from bookings where id = p_booking and user_id = auth.uid() and status = 'returned';
  if not found then raise exception 'You can review a rental after it has been returned'; end if;
  insert into reviews (booking_id, item_id, user_id, author, stars, body)
  values (bk.id, bk.item_id, auth.uid(),
          coalesce(nullif((select full_name from profiles where id = auth.uid()), ''), 'Customer'),
          p_stars, left(coalesce(p_body, ''), 200));
end $$;
revoke execute on function add_review(uuid,int,text) from public, anon;
grant execute on function add_review(uuid,int,text) to authenticated;

-- ---------- owner records a cash / bank / e-wallet payment and issues the receipt ----------
create or replace function mark_paid(p_booking uuid, p_method text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not is_owner() then raise exception 'Owner only'; end if;
  update bookings set deposit_paid = true,
         status = case when status = 'pending' then 'confirmed'::booking_status else status end
   where id = p_booking and not deposit_paid;
  insert into receipts (number, booking_id, user_id, amount, currency, method)
  select 'R-' || code, id, user_id, deposit, (select currency from settings where id = 1),
         coalesce(nullif(p_method, ''), 'cash')
    from bookings where id = p_booking
  on conflict (number) do nothing;
end $$;
revoke execute on function mark_paid(uuid,text) from public, anon;
grant execute on function mark_paid(uuid,text) to authenticated;

-- ---------- owner manages roles ----------
create or replace function set_role(p_user uuid, p_role user_role) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not is_owner() then raise exception 'Owner only'; end if;
  if p_user = auth.uid() then raise exception 'You cannot change your own role'; end if;
  update profiles set role = p_role where id = p_user;
end $$;
revoke execute on function set_role(uuid,user_role) from public, anon;
grant execute on function set_role(uuid,user_role) to authenticated;

-- ---------- item photos ----------
insert into storage.buckets (id, name, public) values ('item-images', 'item-images', true) on conflict do nothing;
create policy "item images read" on storage.objects for select using (bucket_id = 'item-images');
create policy "item images owner write" on storage.objects for all
  using (bucket_id = 'item-images' and public.is_owner())
  with check (bucket_id = 'item-images' and public.is_owner());

-- ---------- first owner ----------
-- Sign up on your site, then run (with your email):
-- update profiles set role = 'owner' where id = (select id from auth.users where email = 'you@example.com');
