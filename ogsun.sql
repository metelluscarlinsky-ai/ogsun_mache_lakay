-- Supabase > SQL Editor. Li ajoute sèlman kolòn ki manke, li pa efase anyen.
alter table orders add column if not exists merchant_id text;
alter table orders add column if not exists driver_id text;
alter table orders add column if not exists delivery_status text default 'pending';
alter table orders add column if not exists platform_fee numeric;
alter table orders add column if not exists affiliate_code text;
alter table orders add column if not exists customer_lat double precision;
alter table orders add column if not exists customer_lng double precision;
-- ID livrè yo se tèks (D123...), ID machann yo tou (M123...). Rezilta a dwe di "text":
select table_name, column_name, data_type from information_schema.columns
where table_name in ('orders','drivers','merchants','products')
  and column_name in ('id','merchant_id','driver_id')
order by table_name, column_name;
