-- Ezy Fajrcall v1.3: push tokens, buddy escalation order, "I'm calling" ack,
-- and the push queue read by the fajr-push edge function. Run once, after
-- fajr_buddies.sql. Safe to run again.

alter table fajr.devices add column if not exists fcm_token text not null default '';
alter table fajr.sessions add column if not exists acked_by text;
alter table fajr.sessions add column if not exists acked_at timestamptz;

-- Pushes already sent, so each buddy gets each alert / stop only once.
create table if not exists fajr.pushes (
  owner_code text not null,
  day int not null,
  buddy_code text not null,
  kind text not null,            -- 'alert' or 'stop'
  sent_at timestamptz not null default now(),
  primary key (owner_code, day, buddy_code, kind)
);
alter table fajr.pushes enable row level security;

-- Minutes between buddy 1, buddy 2, buddy 3 ... (escalation step).
create or replace function fajr._step() returns interval language sql immutable as $$ select interval '5 minutes' $$;

-- When buddy number p_rank (0 = first) should be alerted for a session.
-- If someone pressed "I'm calling", the next buddies wait 10 more minutes.
create or replace function fajr._due(p_alert timestamptz, p_rank int, p_acked timestamptz)
returns timestamptz language sql immutable as $$
  select greatest(p_alert + fajr._step() * p_rank,
                  coalesce(p_acked + interval '10 minutes', '-infinity'::timestamptz))
$$;

create or replace function public.fajr_set_token(p_code text, p_secret text, p_token text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform fajr._auth(p_code, p_secret);
  update fajr.devices set fcm_token = left(coalesce(p_token,''), 400) where code = upper(p_code);
end $$;

-- A buddy pressed "Call now": tell the others to wait.
create or replace function public.fajr_ack(p_code text, p_secret text, p_owner_code text, p_day int)
returns void language plpgsql security definer set search_path = '' as $$
declare v_name text;
begin
  perform fajr._auth(p_code, p_secret);
  if not exists (select 1 from fajr.links where owner_code = upper(p_owner_code) and buddy_code = upper(p_code)) then
    raise exception 'not_buddy';
  end if;
  select coalesce(nullif(name,''), code) into v_name from fajr.devices where code = upper(p_code);
  update fajr.sessions set acked_by = v_name, acked_at = now()
    where code = upper(p_owner_code) and day = p_day and not awake;
end $$;

-- Watch status now also says which buddy number I am and who is calling.
create or replace function public.fajr_watch_status(p_code text, p_secret text)
returns json language plpgsql security definer set search_path = '' as $$
begin
  perform fajr._auth(p_code, p_secret);
  return json_build_object('now', now(), 'sessions', coalesce((
    select json_agg(json_build_object('code', d.code, 'name', d.name, 'phone', d.phone,
      'day', s.day, 'alert_at', s.alert_at, 'awake', s.awake,
      'rank', r.rank, 'acked_by', s.acked_by, 'acked_at', s.acked_at) order by s.alert_at)
    from (select l.owner_code, l.buddy_code,
                 (row_number() over (partition by l.owner_code order by l.created_at, l.buddy_code) - 1)::int as rank
          from fajr.links l) r
    join fajr.devices d on d.code = r.owner_code
    join fajr.sessions s on s.code = r.owner_code
    where r.buddy_code = upper(p_code)
      and s.alert_at between now() - interval '3 hours' and now() + interval '48 hours'), '[]'::json));
end $$;

-- Owner's own view: who pressed "I'm calling" (shown on the owner's phone).
create or replace function public.fajr_my_day(p_code text, p_secret text, p_day int)
returns json language plpgsql security definer set search_path = '' as $$
begin
  perform fajr._auth(p_code, p_secret);
  return (select json_build_object('awake', s.awake, 'acked_by', s.acked_by, 'acked_at', s.acked_at)
          from fajr.sessions s where s.code = upper(p_code) and s.day = p_day);
end $$;

-- For the fajr-push edge function only (service role): pushes to send now.
create or replace function public.fajr_due_pushes()
returns json language plpgsql security definer set search_path = '' as $$
begin
  return coalesce((select json_agg(x) from (
    -- Alerts: owner not awake, this buddy's turn has come, not sent yet.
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
    -- Stops: owner woke up; silence every buddy phone that may be ringing
    -- or has a pre-armed alarm for this morning.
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
    limit 500) x), '[]'::json);
end $$;

create or replace function public.fajr_mark_pushed(p_items json)
returns void language plpgsql security definer set search_path = '' as $$
begin
  insert into fajr.pushes(owner_code, day, buddy_code, kind)
  select i->>'owner_code', (i->>'day')::int, i->>'buddy_code', i->>'kind'
  from json_array_elements(p_items) i
  on conflict do nothing;
  delete from fajr.pushes where sent_at < now() - interval '3 days';
end $$;

-- A token that FCM says is dead is cleared so we stop sending to it.
create or replace function public.fajr_clear_token(p_token text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  update fajr.devices set fcm_token = '' where fcm_token = p_token;
end $$;

revoke all on function fajr._step(), fajr._due(timestamptz,int,timestamptz) from public, anon, authenticated;
revoke all on function public.fajr_set_token(text,text,text), public.fajr_ack(text,text,text,int),
  public.fajr_watch_status(text,text), public.fajr_my_day(text,text,int),
  public.fajr_due_pushes(), public.fajr_mark_pushed(json), public.fajr_clear_token(text) from public;
-- The push queue is for the server only, never for phones.
revoke all on function public.fajr_due_pushes(), public.fajr_mark_pushed(json),
  public.fajr_clear_token(text) from anon, authenticated;
grant execute on function public.fajr_set_token(text,text,text), public.fajr_ack(text,text,text,int),
  public.fajr_watch_status(text,text), public.fajr_my_day(text,text,int) to anon, authenticated;
grant execute on function public.fajr_due_pushes(), public.fajr_mark_pushed(json),
  public.fajr_clear_token(text) to service_role;
grant usage on schema fajr to service_role;

-- Run the push sender every 30 seconds.
create extension if not exists pg_cron;
create extension if not exists pg_net with schema extensions;
select cron.unschedule('fajr-push') where exists (select 1 from cron.job where jobname = 'fajr-push');
select cron.schedule('fajr-push', '30 seconds', $cron$
  select net.http_post(
    url := 'https://biyyybzorugmvuttzhmt.supabase.co/functions/v1/fajr-push',
    headers := '{"Content-Type":"application/json"}'::jsonb,
    body := '{}'::jsonb,
    timeout_milliseconds := 25000)
$cron$);
