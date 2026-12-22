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

alter table public.measurements enable row level security;
alter table public.devices enable row level security;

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
