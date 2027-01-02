-- Supabase > SQL Editor. Li pa efase anyen.
alter table customers add column if not exists referral_code text;
alter table customers add column if not exists referred_by text;
alter table customers add column if not exists credit numeric default 0;
create unique index if not exists customers_referral_code_key on customers(referral_code);

create table if not exists referrals (
  id bigserial primary key,
  referrer_phone text not null,
  referred_phone text not null unique,
  referred_name text,
  code text,
  reward numeric default 0,
  created_at timestamptz default now()
);
create table if not exists customer_favorites (
  phone text not null,
  product_id text not null,
  created_at timestamptz default now(),
  primary key (phone, product_id)
);
create table if not exists customer_addresses (
  id bigserial primary key,
  phone text not null,
  label text,
  address text not null,
  lat double precision,
  lng double precision,
  created_at timestamptz default now()
);
create table if not exists promo_codes (
  code text primary key,
  percent numeric not null check (percent > 0 and percent <= 90),
  starts_at timestamptz,
  ends_at timestamptz,
  max_uses integer,
  used integer default 0,
  active boolean default true,
  created_at timestamptz default now()
);
create table if not exists promo_uses (
  id bigserial primary key,
  code text not null,
  phone text not null,
  order_id text,
  created_at timestamptz default now()
);
create table if not exists site_flags (key text primary key, value text);
alter table orders add column if not exists discount numeric default 0;
alter table orders add column if not exists promo_code text;

alter table referrals enable row level security;
alter table customer_favorites enable row level security;
alter table customer_addresses enable row level security;
alter table promo_codes enable row level security;
alter table promo_uses enable row level security;
alter table site_flags enable row level security;

insert into promo_codes (code, percent, starts_at, ends_at)
values ('BONANE2027', 10, '2027-01-01 00:00:00-05', '2027-02-01 00:00:00-05')
on conflict (code) do nothing;
