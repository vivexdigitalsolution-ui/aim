-- 139: fix for 136. Saving a car file failed with: record "new" has no field "file_id".
-- The trigger that keeps the port checks in step looked for file_id on the car file itself. It now picks the right field for each table.
-- Run after 138 (or straight after 136: it only replaces one function). Safe to run twice.
create or replace function public.port_sync_trg() returns trigger
language plpgsql security definer set search_path = public as $$
declare fid uuid;
begin
  if tg_table_name = 'car_files' then
    fid := new.id;
  elsif tg_op = 'DELETE' then
    fid := old.file_id;
  else
    fid := new.file_id;
  end if;
  perform public.port_sync(fid);
  return null;
end $$;
revoke all on function public.port_sync_trg() from public, anon, authenticated;

select pg_get_functiondef('public.port_sync_trg()'::regprocedure) like '%tg_table_name%' as fixed;
