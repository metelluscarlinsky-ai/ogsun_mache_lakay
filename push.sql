create table if not exists push_config (id int primary key, public_key text, private_key text);
create table if not exists push_subscriptions (endpoint text primary key, role text not null, user_id text not null, subscription jsonb not null, created_at timestamptz default now());
create table if not exists push_sent (key text primary key, created_at timestamptz default now());
alter table push_config enable row level security;
alter table push_subscriptions enable row level security;
alter table push_sent enable row level security;
notify pgrst, 'reload schema';
