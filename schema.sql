-- =====================================================================
--  DropDesk — skema database sistem dropshipper (Supabase / Postgres)
--  Jalankan sekali di Supabase: SQL Editor -> New query -> Run
--  Setiap akun hanya bisa melihat & mengubah datanya sendiri (RLS).
-- =====================================================================

-- ---------- Pengaturan toko (1 baris per akun) ----------
create table if not exists public.store_settings (
  user_id      uuid primary key default auth.uid() references auth.users(id) on delete cascade,
  store_name   text not null default 'Toko Saya',
  store_phone  text,
  payment_info text,          -- mis. "BCA 123xxx a.n. ..." untuk tagihan ke pembeli
  default_markup numeric(6,2) not null default 30,
  updated_at   timestamptz not null default now()
);

-- ---------- Supplier ----------
create table if not exists public.suppliers (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null default auth.uid() references auth.users(id) on delete cascade,
  name        text not null,
  phone       text,
  platform    text,           -- WhatsApp / Shopee / Tokopedia / Website / dll
  link        text,
  address     text,
  notes       text,
  created_at  timestamptz not null default now()
);

-- ---------- Produk ----------
create table if not exists public.products (
  id           uuid primary key default gen_random_uuid(),
  user_id      uuid not null default auth.uid() references auth.users(id) on delete cascade,
  supplier_id  uuid references public.suppliers(id) on delete set null,
  name         text not null,
  sku          text,
  category     text,
  cost_price   numeric(14,2) not null default 0,   -- harga modal dari supplier
  sell_price   numeric(14,2) not null default 0,   -- harga jual ke pembeli
  weight_g     integer default 0,
  stock_status text not null default 'tersedia' check (stock_status in ('tersedia','terbatas','habis')),
  supplier_link text,
  image_url    text,
  notes        text,
  active       boolean not null default true,
  created_at   timestamptz not null default now()
);

-- ---------- Pelanggan ----------
create table if not exists public.customers (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null default auth.uid() references auth.users(id) on delete cascade,
  name        text not null,
  phone       text,
  address     text,
  city        text,
  notes       text,
  created_at  timestamptz not null default now()
);

-- ---------- Pesanan ----------
create table if not exists public.orders (
  id               uuid primary key default gen_random_uuid(),
  user_id          uuid not null default auth.uid() references auth.users(id) on delete cascade,
  order_no         text not null,
  order_date       date not null default current_date,
  customer_id      uuid references public.customers(id) on delete set null,
  customer_name    text not null,
  customer_phone   text,
  shipping_address text,
  channel          text default 'WhatsApp',
  courier          text,
  shipping_fee     numeric(14,2) not null default 0,  -- ongkir dibayar pembeli (diteruskan ke supplier)
  extra_cost       numeric(14,2) not null default 0,  -- biaya admin marketplace, packing, iklan, dll
  status           text not null default 'baru'
                   check (status in ('baru','dibayar','diproses','dikirim','selesai','batal','retur')),
  tracking_no      text,
  notes            text,
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now(),
  unique (user_id, order_no)
);

create table if not exists public.order_items (
  id           uuid primary key default gen_random_uuid(),
  user_id      uuid not null default auth.uid() references auth.users(id) on delete cascade,
  order_id     uuid not null references public.orders(id) on delete cascade,
  product_id   uuid references public.products(id) on delete set null,
  supplier_id  uuid references public.suppliers(id) on delete set null,
  product_name text not null,
  qty          integer not null default 1 check (qty > 0),
  cost_price   numeric(14,2) not null default 0,
  sell_price   numeric(14,2) not null default 0
);

-- ---------- Index ----------
create index if not exists suppliers_user_idx    on public.suppliers(user_id);
create index if not exists products_user_idx     on public.products(user_id);
create index if not exists products_supplier_idx on public.products(supplier_id);
create index if not exists customers_user_idx    on public.customers(user_id);
create index if not exists orders_user_date_idx  on public.orders(user_id, order_date desc);
create index if not exists orders_customer_idx   on public.orders(customer_id);
create index if not exists items_order_idx       on public.order_items(order_id);
create index if not exists items_user_idx        on public.order_items(user_id);
create index if not exists items_product_idx     on public.order_items(product_id);
create index if not exists items_supplier_idx    on public.order_items(supplier_id);

-- ---------- updated_at otomatis ----------
create or replace function public.ds_touch_updated_at()
returns trigger language plpgsql set search_path = '' as $$
begin
  new.updated_at := now();
  return new;
end $$;

drop trigger if exists orders_touch on public.orders;
create trigger orders_touch before update on public.orders
  for each row execute function public.ds_touch_updated_at();

drop trigger if exists settings_touch on public.store_settings;
create trigger settings_touch before update on public.store_settings
  for each row execute function public.ds_touch_updated_at();

-- ---------- Row Level Security: tiap akun hanya datanya sendiri ----------
do $$
declare t text;
begin
  foreach t in array array['store_settings','suppliers','products','customers','orders','order_items'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists "own rows" on public.%I', t);
    execute format(
      'create policy "own rows" on public.%I for all to authenticated
         using ((select auth.uid()) = user_id)
         with check ((select auth.uid()) = user_id)', t);
  end loop;
end $$;
