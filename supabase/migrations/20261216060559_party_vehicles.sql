-- Xe của nhà vận tải. create_offer từ chối giấy tờ hết hạn.

create table party.vehicles (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references party.organizations (id) on delete cascade,
  plate_no text not null,
  vehicle_type text not null,
  capacity_kg integer not null,
  temp_min_c numeric,
  temp_max_c numeric,
  docs_valid_until date,
  os_vehicle_id text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, plate_no),
  constraint vehicles_capacity_positive check (capacity_kg > 0),
  constraint vehicles_type_known check (
    vehicle_type in (
      'container_20', 'container_40', 'box', 'tarp', 'reefer', 'dump', 'special'
    )
  ),
  constraint vehicles_temp_range check (
    (temp_min_c is null and temp_max_c is null)
    or (temp_min_c is not null and temp_max_c is not null and temp_min_c <= temp_max_c)
  ),
  constraint vehicles_plate_present check (btrim(plate_no) <> '')
);

create index vehicles_organization_id_idx on party.vehicles (organization_id);

create trigger vehicles_touch_updated_at
  before update on party.vehicles
  for each row execute function party.touch_updated_at();

alter table party.vehicles enable row level security;

revoke all on party.vehicles from public, anon, authenticated;
grant select on party.vehicles to authenticated;

create policy "members read own vehicles"
  on party.vehicles
  for select
  to authenticated
  using (
    (select party.is_ops())
    or organization_id in (
      select org_id from unnest((select party.current_org_ids())) as org_id
    )
  );
