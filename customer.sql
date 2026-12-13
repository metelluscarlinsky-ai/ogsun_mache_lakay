-- Supabase > SQL Editor. Li pa efase anyen.
create table if not exists customers (
  phone text primary key,
  name text not null,
  email text not null,
  password_hash text not null,
  created_at timestamptz default now()
);
alter table customers enable row level security;
alter table orders add column if not exists delivery_status text default 'pending';
alter table orders add column if not exists customer_lat double precision;
alter table orders add column if not exists customer_lng double precision;
alter table drivers add column if not exists lat double precision;
alter table drivers add column if not exists lng double precision;
alter table drivers add column if not exists location_at timestamptz;
alter table merchants add column if not exists lat double precision;
alter table merchants add column if not exists lng double precision;
