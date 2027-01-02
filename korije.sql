-- Supabase > SQL Editor. Li pa efase okenn done.
alter table merchants add column if not exists referred_by text;
alter table promo_codes add column if not exists percent numeric;
alter table promo_codes add column if not exists used integer default 0;
alter table promo_codes add column if not exists active boolean default true;
alter table promo_codes add column if not exists starts_at timestamptz;
alter table promo_codes add column if not exists ends_at timestamptz;
alter table promo_codes add column if not exists max_uses integer;
alter table promo_codes add column if not exists merchant_id text;
alter table promo_codes add column if not exists min_amount numeric default 0;
do $$ begin
  if exists (select 1 from information_schema.columns where table_name='promo_codes' and column_name='discount_percent') then
    alter table promo_codes alter column discount_percent drop not null;
    update promo_codes set percent = discount_percent, used = times_used, active = is_active, ends_at = expires_at where percent is null;
  end if;
end $$;
create unique index if not exists promo_codes_code_uniq on promo_codes (code);
insert into promo_codes (code, percent, starts_at, ends_at) values ('BONANE2027', 10, '2027-01-01 00:00:00-05', '2027-02-01 00:00:00-05') on conflict (code) do nothing;
alter table reviews alter column customer_id type text;
alter table conversations alter column customer_id type text;
-- Bloke aksè dirèk ak kle anon an
alter table merchants enable row level security;
alter table drivers enable row level security;
alter table orders enable row level security;
alter table products enable row level security;
alter table payments enable row level security;
revoke all on reviews, conversations, messages, promo_codes from anon, authenticated;
notify pgrst, 'reload schema';
