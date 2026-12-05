-- Ezy Fajrcall wake-up buddy backend. Separate schema; only reachable via the fajr_* RPCs below.
create schema if not exists fajr;
revoke all on schema fajr from public, anon, authenticated;

create table if not exists fajr.devices (
  code text primary key,
  secret_hash text not null,
  name text not null default '',
  phone text not null default '',
  created_at timestamptz not null default now(),
  last_seen timestamptz not null default now()
);
create table if not exists fajr.links (
  owner_code text not null references fajr.devices(code) on delete cascade,
  buddy_code text not null references fajr.devices(code) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (owner_code, buddy_code),
  check (owner_code <> buddy_code)
);
create index if not exists links_buddy_idx on fajr.links(buddy_code);
create table if not exists fajr.sessions (
  code text not null references fajr.devices(code) on delete cascade,
  day int not null,              -- yyyymmdd in the owner's local time
  alert_at timestamptz not null, -- if not awake by this time, buddies get alerted
  awake boolean not null default false,
  updated_at timestamptz not null default now(),
  primary key (code, day)
);
create index if not exists sessions_alert_idx on fajr.sessions(alert_at);
alter table fajr.devices enable row level security;
alter table fajr.links enable row level security;
alter table fajr.sessions enable row level security;

create or replace function fajr._auth(p_code text, p_secret text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if p_code is null or p_secret is null or not exists (
    select 1 from fajr.devices d
    where d.code = upper(p_code) and d.secret_hash = encode(sha256(convert_to(p_secret,'UTF8')),'hex')
  ) then
    raise exception 'auth_failed' using errcode = '28000';
  end if;
  update fajr.devices set last_seen = now() where code = upper(p_code);
end $$;

-- Register (p_code null) or update profile. Returns the device code.
create or replace function public.fajr_register(p_code text, p_secret text, p_name text, p_phone text)
returns text language plpgsql security definer set search_path = '' as $$
declare v_code text; v_alpha text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; i int;
begin
  if p_secret is null or length(p_secret) < 16 then raise exception 'bad_secret'; end if;
  if p_code is not null and exists (select 1 from fajr.devices where code = upper(p_code)) then
    perform fajr._auth(p_code, p_secret);
    update fajr.devices set name = left(coalesce(p_name,''),40), phone = left(coalesce(p_phone,''),20)
      where code = upper(p_code);
    return upper(p_code);
  end if;
  loop
    v_code := '';
    for i in 1..6 loop
      v_code := v_code || substr(v_alpha, 1 + floor(random()*length(v_alpha))::int, 1);
    end loop;
    exit when not exists (select 1 from fajr.devices where code = v_code);
  end loop;
  insert into fajr.devices(code, secret_hash, name, phone)
  values (v_code, encode(sha256(convert_to(p_secret,'UTF8')),'hex'),
          left(coalesce(p_name,''),40), left(coalesce(p_phone,''),20));
  return v_code;
end $$;

create or replace function public.fajr_add_buddy(p_code text, p_secret text, p_buddy_code text)
returns text language plpgsql security definer set search_path = '' as $$
declare v_name text;
begin
  perform fajr._auth(p_code, p_secret);
  if upper(p_buddy_code) = upper(p_code) then raise exception 'self_buddy'; end if;
  select name into v_name from fajr.devices where code = upper(p_buddy_code);
  if not found then raise exception 'buddy_not_found'; end if;
  if (select count(*) from fajr.links where owner_code = upper(p_code)) >= 5
     and not exists (select 1 from fajr.links where owner_code = upper(p_code) and buddy_code = upper(p_buddy_code)) then
    raise exception 'too_many_buddies';
  end if;
  insert into fajr.links(owner_code, buddy_code) values (upper(p_code), upper(p_buddy_code))
  on conflict do nothing;
  return v_name;
end $$;

create or replace function public.fajr_remove_buddy(p_code text, p_secret text, p_buddy_code text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform fajr._auth(p_code, p_secret);
  delete from fajr.links where owner_code = upper(p_code) and buddy_code = upper(p_buddy_code);
end $$;

-- People I chose as buddies, and people who chose me.
create or replace function public.fajr_overview(p_code text, p_secret text)
returns json language plpgsql security definer set search_path = '' as $$
begin
  perform fajr._auth(p_code, p_secret);
  return json_build_object(
    'my_buddies', coalesce((select json_agg(json_build_object('code', d.code, 'name', d.name) order by l.created_at)
                  from fajr.links l join fajr.devices d on d.code = l.buddy_code
                  where l.owner_code = upper(p_code)), '[]'::json),
    'watching',   coalesce((select json_agg(json_build_object('code', d.code, 'name', d.name) order by l.created_at)
                  from fajr.links l join fajr.devices d on d.code = l.owner_code
                  where l.buddy_code = upper(p_code)), '[]'::json));
end $$;

-- Replace my upcoming schedule. Rows for days >= p_from_day that are not in p_days are removed
-- (master switch off => p_days empty). Days already marked awake are left untouched.
create or replace function public.fajr_set_schedule(p_code text, p_secret text, p_from_day int, p_days int[], p_alerts timestamptz[])
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform fajr._auth(p_code, p_secret);
  if coalesce(array_length(p_days,1),0) <> coalesce(array_length(p_alerts,1),0) then raise exception 'bad_args'; end if;
  delete from fajr.sessions s where s.code = upper(p_code) and s.day >= p_from_day and not s.awake
    and not (s.day = any(coalesce(p_days, '{}')));
  insert into fajr.sessions(code, day, alert_at)
    select upper(p_code), d, a from unnest(coalesce(p_days,'{}'), coalesce(p_alerts,'{}')) as t(d, a)
  on conflict (code, day) do update set alert_at = excluded.alert_at, updated_at = now()
    where not fajr.sessions.awake;
  delete from fajr.sessions where code = upper(p_code) and updated_at < now() - interval '30 days';
end $$;

-- Move one day's alert time (retries shifted, or all attempts missed => alert now).
create or replace function public.fajr_update_day(p_code text, p_secret text, p_day int, p_alert_at timestamptz)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform fajr._auth(p_code, p_secret);
  insert into fajr.sessions(code, day, alert_at) values (upper(p_code), p_day, p_alert_at)
  on conflict (code, day) do update set alert_at = excluded.alert_at, updated_at = now()
    where not fajr.sessions.awake;
end $$;

create or replace function public.fajr_mark_awake(p_code text, p_secret text, p_day int)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform fajr._auth(p_code, p_secret);
  insert into fajr.sessions(code, day, alert_at, awake) values (upper(p_code), p_day, now(), true)
  on conflict (code, day) do update set awake = true, updated_at = now();
end $$;

-- For a buddy: sessions of the people who chose me, from 3h ago to 48h ahead.
create or replace function public.fajr_watch_status(p_code text, p_secret text)
returns json language plpgsql security definer set search_path = '' as $$
begin
  perform fajr._auth(p_code, p_secret);
  return json_build_object('now', now(), 'sessions', coalesce((
    select json_agg(json_build_object('code', d.code, 'name', d.name, 'phone', d.phone,
      'day', s.day, 'alert_at', s.alert_at, 'awake', s.awake) order by s.alert_at)
    from fajr.links l
    join fajr.devices d on d.code = l.owner_code
    join fajr.sessions s on s.code = l.owner_code
    where l.buddy_code = upper(p_code)
      and s.alert_at between now() - interval '3 hours' and now() + interval '48 hours'), '[]'::json));
end $$;

revoke all on function fajr._auth(text,text) from public, anon, authenticated;
revoke all on function public.fajr_register(text,text,text,text), public.fajr_add_buddy(text,text,text),
  public.fajr_remove_buddy(text,text,text), public.fajr_overview(text,text),
  public.fajr_set_schedule(text,text,int,int[],timestamptz[]), public.fajr_update_day(text,text,int,timestamptz),
  public.fajr_mark_awake(text,text,int), public.fajr_watch_status(text,text) from public;
grant execute on function public.fajr_register(text,text,text,text), public.fajr_add_buddy(text,text,text),
  public.fajr_remove_buddy(text,text,text), public.fajr_overview(text,text),
  public.fajr_set_schedule(text,text,int,int[],timestamptz[]), public.fajr_update_day(text,text,int,timestamptz),
  public.fajr_mark_awake(text,text,int), public.fajr_watch_status(text,text) to anon, authenticated;
