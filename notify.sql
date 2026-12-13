do $$ begin
  alter publication supabase_realtime add table orders;
exception when duplicate_object then null;
end $$;
