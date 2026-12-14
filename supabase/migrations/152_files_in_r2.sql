-- 152: every file lives in Cloudflare R2. The file worker asks this who may touch the files that used to be in Supabase Storage.
-- Same rules as the old bucket policies; the names are unchanged, only with the old bucket's name in front (order-files/..., introducer-ids/..., stock-cars/...).
-- stock-cars pictures are public to view, so the worker asks only for put and delete. Run after 151. Safe to run twice.
create or replace function public.file_auth(p_path text, p_action text) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare bucket text := split_part(coalesce(p_path, ''), '/', 1); name_ text := substr(coalesce(p_path, ''), length(split_part(coalesce(p_path, ''), '/', 1)) + 2);
begin
  if auth.uid() is null or name_ = '' then return false; end if;
  if bucket = 'order-files' then
    if p_action = 'read' then return coalesce(public.money_can_read(name_), false); end if;
    if p_action = 'put' then return coalesce(public.money_can_upload(name_), false); end if;
    if p_action = 'delete' then return coalesce(public.is_staff(), false); end if;
  elsif bucket = 'introducer-ids' then
    if p_action = 'read' then return name_ like auth.uid()::text || '/%' or coalesce(public.is_admin(), false); end if;
    if p_action = 'put' then return name_ like auth.uid()::text || '/%'; end if;
  elsif bucket = 'stock-cars' then
    if p_action in ('put', 'delete') then return coalesce(public.stock_boss(), false); end if;
  end if;
  return false;
end $$;
revoke all on function public.file_auth(text, text) from public, anon;
grant execute on function public.file_auth(text, text) to authenticated;
notify pgrst, 'reload schema';
select to_regprocedure('public.file_auth(text,text)') is not null as files_ready;
