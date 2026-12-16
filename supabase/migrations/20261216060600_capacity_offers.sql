-- Xe trống. heading_province không loại kết quả tìm kiếm.

grant usage on schema capacity to authenticated, service_role;

create table capacity.offers (
  id uuid primary key default gen_random_uuid(),
  carrier_org_id uuid not null references party.organizations (id),
  vehicle_id uuid not null references party.vehicles (id),
  available_point extensions.geography(Point, 4326) not null,
  available_province text not null references geo.provinces (code),
  available_from timestamptz not null default now(),
  heading_province text references geo.provinces (code),
  source text not null default 'manual',
  status text not null default 'open',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint offers_source_known check (source in ('manual', 'os')),
  constraint offers_status_known check (
    status in ('open', 'matched', 'expired', 'withdrawn')
  )
);

create index offers_carrier_org_id_idx on capacity.offers (carrier_org_id);
create index offers_vehicle_id_idx on capacity.offers (vehicle_id);
create index offers_available_province_idx on capacity.offers (available_province);
create index offers_available_point_idx on capacity.offers using gist (available_point);

create trigger offers_touch_updated_at
  before update on capacity.offers
  for each row execute function party.touch_updated_at();

alter table capacity.offers enable row level security;

revoke all on capacity.offers from public, anon, authenticated;
grant select on capacity.offers to authenticated;

create policy "members read own offers"
  on capacity.offers
  for select
  to authenticated
  using (
    (select party.is_ops())
    or carrier_org_id in (
      select org_id from unnest((select party.current_org_ids())) as org_id
    )
  );

create or replace function api.create_offer(p_payload jsonb)
returns capacity.offers
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_org uuid;
  v_vehicle party.vehicles;
  v_lng double precision;
  v_lat double precision;
  v_province text;
  v_heading text;
  v_from timestamptz;
  v_row capacity.offers;
begin
  v_org := nullif(p_payload ->> 'carrier_org_id', '')::uuid;
  if v_org is null or not party.has_role(v_org, array['carrier_admin', 'dispatcher']) then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  if p_payload ? 'status' and coalesce(p_payload ->> 'status', 'open') <> 'open' then
    raise exception 'invalid_status' using errcode = 'P0001';
  end if;

  select * into v_vehicle
  from party.vehicles
  where id = nullif(p_payload ->> 'vehicle_id', '')::uuid
  for update;

  if not found then
    raise exception 'vehicle_not_found' using errcode = 'P0002';
  end if;
  if v_vehicle.organization_id <> v_org then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if v_vehicle.docs_valid_until is not null and v_vehicle.docs_valid_until < current_date then
    raise exception 'vehicle_docs_expired' using errcode = 'P0001';
  end if;

  begin
    v_lng := (p_payload ->> 'lng')::double precision;
    v_lat := (p_payload ->> 'lat')::double precision;
  exception
    when invalid_text_representation then
      raise exception 'point_invalid' using errcode = 'P0001';
  end;
  if v_lng is null or v_lat is null or v_lng < -180 or v_lng > 180 or v_lat < -90 or v_lat > 90 then
    raise exception 'point_invalid' using errcode = 'P0001';
  end if;

  v_province := geo.resolve_province(p_payload ->> 'available_province');
  if v_province is null then
    raise exception 'province_unknown' using errcode = 'P0001';
  end if;

  if nullif(btrim(p_payload ->> 'heading_province'), '') is null then
    v_heading := null;
  else
    v_heading := geo.resolve_province(p_payload ->> 'heading_province');
    if v_heading is null then
      raise exception 'province_unknown' using errcode = 'P0001';
    end if;
  end if;

  if nullif(p_payload ->> 'available_from', '') is null then
    v_from := now();
  else
    begin
      v_from := (p_payload ->> 'available_from')::timestamptz;
    exception
      when invalid_text_representation then
        raise exception 'available_from_invalid' using errcode = 'P0001';
    end;
  end if;

  insert into capacity.offers (
    carrier_org_id,
    vehicle_id,
    available_point,
    available_province,
    available_from,
    heading_province,
    source,
    status
  )
  values (
    v_org,
    v_vehicle.id,
    extensions.ST_SetSRID(extensions.ST_MakePoint(v_lng, v_lat), 4326)::extensions.geography,
    v_province,
    v_from,
    v_heading,
    'manual',
    'open'
  )
  returning * into v_row;

  insert into outbox.events (aggregate, aggregate_id, type, payload)
  values ('offer', v_row.id, 'offer.published', jsonb_build_object('offer_id', v_row.id));

  return v_row;
end;
$$;

revoke all on function api.create_offer(jsonb) from public, anon;
grant execute on function api.create_offer(jsonb) to authenticated;
