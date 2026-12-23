alter table public.measurements
  add column if not exists soil_moisture_1 real,
  add column if not exists soil_moisture_2 real,
  add column if not exists water_level_ok boolean,
  add column if not exists device_id text;

create index if not exists measurements_device_created_idx
  on public.measurements (device_id, created_at desc);

create table if not exists public.devices (
  device_id text primary key,
  name text not null,
  device_type text not null default 'plant_station',
  share_code text unique,
  sleep_interval_min integer not null default 30 check (sleep_interval_min between 1 and 1440),
  auto_water_enabled boolean not null default false,
  moisture_threshold integer not null default 35 check (moisture_threshold between 0 and 100),
  water_duration_sec integer not null default 5 check (water_duration_sec between 1 and 15),
  water_now_pending boolean not null default false,
  water_interval_hours integer,
  next_scheduled_water_at timestamptz,
  last_watered_at timestamptz
);

alter table public.devices
  add column if not exists share_code text unique,
  add column if not exists device_type text not null default 'plant_station',
  add column if not exists sleep_interval_min integer not null default 30 check (sleep_interval_min between 1 and 1440);

create table if not exists public.intercom_state (
  device_id text primary key references public.devices(device_id) on delete cascade,
  is_awake boolean not null default false,
  awake_until timestamptz,
  keep_awake boolean not null default false,
  live_cloud_enabled boolean not null default false,
  flash_enabled boolean not null default false,
  capture_now_pending boolean not null default false,
  sleep_now_pending boolean not null default false,
  local_ip text,
  awake_window_sec integer not null default 120 check (awake_window_sec between 30 and 900),
  last_ring_at timestamptz,
  last_snapshot_url text,
  updated_at timestamptz not null default now()
);

create table if not exists public.intercom_events (
  id bigint generated always as identity primary key,
  device_id text not null references public.devices(device_id) on delete cascade,
  event_type text not null default 'ring',
  image_url text,
  created_at timestamptz not null default now()
);

create index if not exists intercom_events_device_created_idx
  on public.intercom_events (device_id, created_at desc);

create table if not exists public.device_push_tokens (
  id bigint generated always as identity primary key,
  device_id text not null references public.devices(device_id) on delete cascade,
  fcm_token text not null,
  platform text not null default 'android',
  updated_at timestamptz not null default now(),
  unique (device_id, fcm_token)
);

alter table public.measurements enable row level security;
alter table public.devices enable row level security;
alter table public.intercom_state enable row level security;
alter table public.intercom_events enable row level security;
alter table public.device_push_tokens enable row level security;

drop policy if exists "anon can read measurements" on public.measurements;
create policy "anon can read measurements"
  on public.measurements for select to anon using (true);

drop policy if exists "anon can add measurements" on public.measurements;
create policy "anon can add measurements"
  on public.measurements for insert to anon with check (true);

drop policy if exists "anon can read devices" on public.devices;
create policy "anon can read devices"
  on public.devices for select to anon using (true);

drop policy if exists "anon can add devices" on public.devices;
create policy "anon can add devices"
  on public.devices for insert to anon with check (true);

drop policy if exists "anon can update devices" on public.devices;
create policy "anon can update devices"
  on public.devices for update to anon using (true) with check (true);

drop policy if exists "anon can read intercom_state" on public.intercom_state;
create policy "anon can read intercom_state"
  on public.intercom_state for select to anon using (true);

drop policy if exists "anon can insert intercom_state" on public.intercom_state;
create policy "anon can insert intercom_state"
  on public.intercom_state for insert to anon with check (true);

drop policy if exists "anon can update intercom_state" on public.intercom_state;
create policy "anon can update intercom_state"
  on public.intercom_state for update to anon using (true) with check (true);

drop policy if exists "anon can read intercom_events" on public.intercom_events;
create policy "anon can read intercom_events"
  on public.intercom_events for select to anon using (true);

drop policy if exists "anon can insert intercom_events" on public.intercom_events;
create policy "anon can insert intercom_events"
  on public.intercom_events for insert to anon with check (true);

drop policy if exists "anon can read device_push_tokens" on public.device_push_tokens;
create policy "anon can read device_push_tokens"
  on public.device_push_tokens for select to anon using (true);

drop policy if exists "anon can insert device_push_tokens" on public.device_push_tokens;
create policy "anon can insert device_push_tokens"
  on public.device_push_tokens for insert to anon with check (true);

drop policy if exists "anon can update device_push_tokens" on public.device_push_tokens;
create policy "anon can update device_push_tokens"
  on public.device_push_tokens for update to anon using (true) with check (true);

drop policy if exists "anon can delete device_push_tokens" on public.device_push_tokens;
create policy "anon can delete device_push_tokens"
  on public.device_push_tokens for delete to anon using (true);

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('intercom-media', 'intercom-media', true, 2097152, array['image/jpeg', 'image/png'])
on conflict (id) do update set
  public = excluded.public,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "anon can read intercom media" on storage.objects;
create policy "anon can read intercom media"
  on storage.objects for select to anon using (bucket_id = 'intercom-media');

drop policy if exists "anon can upload intercom media" on storage.objects;
create policy "anon can upload intercom media"
  on storage.objects for insert to anon with check (bucket_id = 'intercom-media');

drop policy if exists "anon can update intercom media" on storage.objects;
create policy "anon can update intercom media"
  on storage.objects for update to anon using (bucket_id = 'intercom-media') with check (bucket_id = 'intercom-media');

drop policy if exists "anon can delete intercom media" on storage.objects;
create policy "anon can delete intercom media"
  on storage.objects for delete to anon using (bucket_id = 'intercom-media');
