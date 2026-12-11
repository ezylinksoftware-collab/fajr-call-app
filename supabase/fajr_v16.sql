-- Ezy Fajrcall v1.6: "Delete my data" (Google Play account/data deletion rule).
-- Deletes everything the server holds for one phone. Safe to run again.
create or replace function public.fajr_delete_me(p_code text, p_secret text)
returns void language plpgsql security definer set search_path = '' as $$
declare v_code text := upper(p_code);
begin
  perform fajr._auth(p_code, p_secret);
  update fajr.sessions set acked_by = null, acked_code = null where acked_code = v_code;
  delete from fajr.pushes where owner_code = v_code or buddy_code = v_code;
  -- links + sessions go with the device (on delete cascade)
  delete from fajr.devices where code = v_code;
end $$;

revoke all on function public.fajr_delete_me(text,text) from public;
grant execute on function public.fajr_delete_me(text,text) to anon, authenticated;
