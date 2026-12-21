-- Ezy Fajrcall v1.4: faster escalation and max 3 buddies. Run once, after
-- fajr_v13.sql. Safe to run again.

-- Buddy 1 at once, buddy 2 two minutes later, buddy 3 two minutes after that.
create or replace function fajr._step() returns interval language sql immutable as $$ select interval '2 minutes' $$;

-- A buddy who pressed "Call now" gets 5 minutes before the next one rings.
create or replace function fajr._due(p_alert timestamptz, p_rank int, p_acked timestamptz)
returns timestamptz language sql immutable as $$
  select greatest(p_alert + fajr._step() * p_rank,
                  coalesce(p_acked + interval '5 minutes', '-infinity'::timestamptz))
$$;

-- At most 3 buddies per person.
create or replace function public.fajr_add_buddy(p_code text, p_secret text, p_buddy_code text)
returns text language plpgsql security definer set search_path = '' as $$
declare v_name text;
begin
  perform fajr._auth(p_code, p_secret);
  if upper(p_buddy_code) = upper(p_code) then raise exception 'self_buddy'; end if;
  select name into v_name from fajr.devices where code = upper(p_buddy_code);
  if not found then raise exception 'buddy_not_found'; end if;
  if (select count(*) from fajr.links where owner_code = upper(p_code)) >= 3
     and not exists (select 1 from fajr.links where owner_code = upper(p_code) and buddy_code = upper(p_buddy_code)) then
    raise exception 'too_many_buddies';
  end if;
  insert into fajr.links(owner_code, buddy_code) values (upper(p_code), upper(p_buddy_code))
  on conflict do nothing;
  return v_name;
end $$;

revoke all on function fajr._step(), fajr._due(timestamptz,int,timestamptz) from public, anon, authenticated;
revoke all on function public.fajr_add_buddy(text,text,text) from public;
grant execute on function public.fajr_add_buddy(text,text,text) to anon, authenticated;
