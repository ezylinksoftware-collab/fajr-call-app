-- Ezy Fajrcall v1.5: when a companion presses "Call now", the next
-- companions are NOT alerted at all (and any ringing / pre-armed alarm on
-- their phones is stopped). The owner waking up still sends a final "stop"
-- (the app shows "Masha Allah! X is up for prayer" to alerted companions).
-- Run once, after fajr_v14.sql. Safe to run again.

-- Who pressed "Call now" (code; acked_by keeps the display name).
alter table fajr.sessions add column if not exists acked_code text;

create or replace function public.fajr_ack(p_code text, p_secret text, p_owner_code text, p_day int)
returns void language plpgsql security definer set search_path = '' as $$
declare v_name text;
begin
  perform fajr._auth(p_code, p_secret);
  if not exists (select 1 from fajr.links where owner_code = upper(p_owner_code) and buddy_code = upper(p_code)) then
    raise exception 'not_buddy';
  end if;
  select coalesce(nullif(name,''), code) into v_name from fajr.devices where code = upper(p_code);
  update fajr.sessions set acked_by = v_name, acked_code = upper(p_code), acked_at = now()
    where code = upper(p_owner_code) and day = p_day and not awake and acked_at is null;
end $$;

-- Acked => nobody else is ever due.
create or replace function fajr._due(p_alert timestamptz, p_rank int, p_acked timestamptz)
returns timestamptz language sql immutable as $$
  select case when p_acked is not null then 'infinity'::timestamptz
              else p_alert + fajr._step() * p_rank end
$$;

create or replace function public.fajr_due_pushes()
returns json language plpgsql security definer set search_path = '' as $$
begin
  return coalesce((select json_agg(x) from (
    -- Alerts: owner not awake, nobody called yet, this companion's turn came.
    select 'alert' as kind, r.buddy_code, b.fcm_token as token, s.code as owner_code,
           o.name as owner_name, o.phone as owner_phone, s.day, r.rank
    from fajr.sessions s
    join (select l.owner_code, l.buddy_code,
                 (row_number() over (partition by l.owner_code order by l.created_at, l.buddy_code) - 1)::int as rank
          from fajr.links l) r on r.owner_code = s.code
    join fajr.devices o on o.code = s.code
    join fajr.devices b on b.code = r.buddy_code
    where not s.awake and b.fcm_token <> ''
      and s.alert_at > now() - interval '3 hours'
      and fajr._due(s.alert_at, r.rank, s.acked_at) <= now()
      and not exists (select 1 from fajr.pushes p where p.owner_code = s.code and p.day = s.day
                      and p.buddy_code = r.buddy_code and p.kind = 'alert')
    union all
    -- Stops: owner woke up; silence every companion phone.
    select 'stop', l.buddy_code, b.fcm_token, s.code, o.name, o.phone, s.day, 0
    from fajr.sessions s
    join fajr.links l on l.owner_code = s.code
    join fajr.devices o on o.code = s.code
    join fajr.devices b on b.code = l.buddy_code
    where s.awake and b.fcm_token <> ''
      and s.updated_at > now() - interval '3 hours'
      and s.alert_at between now() - interval '3 hours' and now() + interval '20 minutes'
      and not exists (select 1 from fajr.pushes p where p.owner_code = s.code and p.day = s.day
                      and p.buddy_code = l.buddy_code and p.kind = 'stop')
    union all
    -- Acks: a companion is calling; silence the other companions.
    select 'ack', l.buddy_code, b.fcm_token, s.code, o.name, o.phone, s.day, 0
    from fajr.sessions s
    join fajr.links l on l.owner_code = s.code
    join fajr.devices o on o.code = s.code
    join fajr.devices b on b.code = l.buddy_code
    where not s.awake and s.acked_at is not null and b.fcm_token <> ''
      and l.buddy_code <> coalesce(s.acked_code, '')
      and s.acked_at > now() - interval '3 hours'
      and not exists (select 1 from fajr.pushes p where p.owner_code = s.code and p.day = s.day
                      and p.buddy_code = l.buddy_code and p.kind in ('ack', 'stop'))
    limit 500) x), '[]'::json);
end $$;

revoke all on function fajr._due(timestamptz,int,timestamptz) from public, anon, authenticated;
revoke all on function public.fajr_due_pushes() from public, anon, authenticated;
revoke all on function public.fajr_ack(text,text,text,int) from public;
grant execute on function public.fajr_ack(text,text,text,int) to anon, authenticated;
grant execute on function public.fajr_due_pushes() to service_role;
