-- Đơn tìm xe. Điểm lấy là stop seq 1, điểm giao là stop seq cuối.
-- Địa chỉ stop chỉ có tỉnh và xã. Client không ghi thẳng.

grant usage on schema listing to authenticated, service_role;

create table listing.listings (
  id uuid primary key default gen_random_uuid(),
  shipper_org_id uuid not null references party.organizations (id),
  pickup_point extensions.geography(Point, 4326) not null,
  pickup_province text not null references geo.provinces (code),
  dropoff_point extensions.geography(Point, 4326) not null,
  dropoff_province text not null references geo.provinces (code),
  pickup_window tstzrange not null,
  cargo_type text not null,
  weight_kg integer not null,
  requires_temp boolean not null default false,
  temp_min_c numeric,
  temp_max_c numeric,
  vehicle_type text not null,
  mode text not null,
  target_price_vnd bigint,
  status text not null default 'draft',
  expires_at timestamptz not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint listings_weight_positive check (weight_kg > 0),
  constraint listings_price_nonnegative check (target_price_vnd is null or target_price_vnd >= 0),
  constraint listings_status_known check (
    status in ('draft', 'open', 'booked', 'closed', 'expired', 'cancelled')
  ),
  constraint listings_vehicle_type_known check (
    vehicle_type in (
      'container_20', 'container_40', 'box', 'tarp', 'reefer', 'dump', 'special'
    )
  ),
  constraint listings_mode_known check (mode in ('ftl', 'ltl', 'multi_drop')),
  constraint listings_temp_range check (
    (not requires_temp and temp_min_c is null and temp_max_c is null)
    or (requires_temp and temp_min_c is not null and temp_max_c is not null and temp_min_c <= temp_max_c)
  ),
  constraint listings_window_not_empty check (not isempty(pickup_window))
);

create index listings_shipper_org_id_idx on listing.listings (shipper_org_id);
create index listings_pickup_province_idx on listing.listings (pickup_province);
create index listings_dropoff_province_idx on listing.listings (dropoff_province);
create index listings_pickup_point_idx on listing.listings using gist (pickup_point);
create index listings_dropoff_point_idx on listing.listings using gist (dropoff_point);

create trigger listings_touch_updated_at
  before update on listing.listings
  for each row execute function party.touch_updated_at();

create table listing.listing_stops (
  id uuid primary key default gen_random_uuid(),
  listing_id uuid not null references listing.listings (id) on delete cascade,
  seq integer not null,
  point extensions.geography(Point, 4326) not null,
  province text not null references geo.provinces (code),
  commune text not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (listing_id, seq),
  constraint listing_stops_seq_positive check (seq >= 1),
  constraint listing_stops_commune_present check (btrim(commune) <> '')
);

create index listing_stops_listing_id_idx on listing.listing_stops (listing_id);
create index listing_stops_point_idx on listing.listing_stops using gist (point);

create trigger listing_stops_touch_updated_at
  before update on listing.listing_stops
  for each row execute function party.touch_updated_at();

alter table listing.listings enable row level security;
alter table listing.listing_stops enable row level security;

revoke all on listing.listings from public, anon, authenticated;
revoke all on listing.listing_stops from public, anon, authenticated;
grant select on listing.listings to authenticated;
grant select on listing.listing_stops to authenticated;

create policy "members read own listings"
  on listing.listings
  for select
  to authenticated
  using (
    (select party.is_ops())
    or shipper_org_id in (
      select org_id from unnest((select party.current_org_ids())) as org_id
    )
  );

create policy "members read own stops"
  on listing.listing_stops
  for select
  to authenticated
  using (
    (select party.is_ops())
    or exists (
      select 1
      from listing.listings as listing_row
      where listing_row.id = listing_id
        and listing_row.shipper_org_id in (
          select org_id from unnest((select party.current_org_ids())) as org_id
        )
    )
  );

create or replace function api.create_listing(p_payload jsonb)
returns listing.listings
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_org uuid;
  v_window tstzrange;
  v_weight integer;
  v_requires boolean;
  v_tmin numeric;
  v_tmax numeric;
  v_expires timestamptz;
  v_vehicle text;
  v_mode text;
  v_cargo text;
  v_price bigint;
  v_row listing.listings;
  v_item jsonb;
  v_ord integer;
  v_seq integer;
  v_lng double precision;
  v_lat double precision;
  v_province text;
  v_commune text;
  v_point extensions.geography;
  v_count integer;
begin
  v_org := nullif(p_payload ->> 'shipper_org_id', '')::uuid;
  if v_org is null or not party.has_role(v_org, array['shipper_admin', 'shipper_member']) then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  if p_payload -> 'stops' is null
     or jsonb_typeof(p_payload -> 'stops') <> 'array'
     or jsonb_array_length(p_payload -> 'stops') < 2 then
    raise exception 'stops_invalid' using errcode = 'P0001';
  end if;

  begin
    v_window := (p_payload ->> 'pickup_window')::tstzrange;
  exception
    when invalid_text_representation or datatype_mismatch then
      raise exception 'pickup_window_invalid' using errcode = 'P0001';
  end;
  if v_window is null or isempty(v_window) or upper(v_window) is null or upper(v_window) <= now() then
    raise exception 'pickup_window_passed' using errcode = 'P0001';
  end if;

  begin
    v_weight := (p_payload ->> 'weight_kg')::integer;
  exception
    when invalid_text_representation then
      raise exception 'weight_kg_invalid' using errcode = 'P0001';
  end;
  if v_weight is null or v_weight <= 0 then
    raise exception 'weight_kg_invalid' using errcode = 'P0001';
  end if;

  v_requires := coalesce((p_payload ->> 'requires_temp')::boolean, false);
  v_tmin := (p_payload ->> 'temp_min_c')::numeric;
  v_tmax := (p_payload ->> 'temp_max_c')::numeric;
  if v_requires and (v_tmin is null or v_tmax is null or v_tmin > v_tmax) then
    raise exception 'temp_range_invalid' using errcode = 'P0001';
  end if;
  if not v_requires then
    v_tmin := null;
    v_tmax := null;
  end if;

  v_vehicle := p_payload ->> 'vehicle_type';
  if v_vehicle not in (
    'container_20', 'container_40', 'box', 'tarp', 'reefer', 'dump', 'special'
  ) then
    raise exception 'vehicle_type_invalid' using errcode = 'P0001';
  end if;

  v_mode := p_payload ->> 'mode';
  if v_mode not in ('ftl', 'ltl', 'multi_drop') then
    raise exception 'mode_invalid' using errcode = 'P0001';
  end if;

  v_cargo := nullif(btrim(p_payload ->> 'cargo_type'), '');
  if v_cargo is null then
    raise exception 'cargo_type_invalid' using errcode = 'P0001';
  end if;

  if nullif(p_payload ->> 'target_price_vnd', '') is null then
    v_price := null;
  else
    begin
      v_price := (p_payload ->> 'target_price_vnd')::bigint;
    exception
      when invalid_text_representation then
        raise exception 'price_invalid' using errcode = 'P0001';
    end;
    if v_price < 0 then
      raise exception 'price_invalid' using errcode = 'P0001';
    end if;
  end if;

  if nullif(p_payload ->> 'expires_at', '') is null then
    v_expires := upper(v_window);
  else
    begin
      v_expires := (p_payload ->> 'expires_at')::timestamptz;
    exception
      when invalid_text_representation then
        raise exception 'expires_at_invalid' using errcode = 'P0001';
    end;
  end if;
  if v_expires is null or v_expires <= now() then
    raise exception 'expires_at_passed' using errcode = 'P0001';
  end if;

  insert into listing.listings (
    shipper_org_id,
    pickup_point,
    pickup_province,
    dropoff_point,
    dropoff_province,
    pickup_window,
    cargo_type,
    weight_kg,
    requires_temp,
    temp_min_c,
    temp_max_c,
    vehicle_type,
    mode,
    target_price_vnd,
    status,
    expires_at
  )
  values (
    v_org,
    extensions.ST_SetSRID(extensions.ST_MakePoint(105.8542, 21.0285), 4326)::extensions.geography,
    '01',
    extensions.ST_SetSRID(extensions.ST_MakePoint(106.7009, 10.7769), 4326)::extensions.geography,
    '79',
    v_window,
    v_cargo,
    v_weight,
    v_requires,
    v_tmin,
    v_tmax,
    v_vehicle,
    v_mode,
    v_price,
    'draft',
    v_expires
  )
  returning * into v_row;

  for v_item, v_ord in
    select item, ord::integer
    from jsonb_array_elements(p_payload -> 'stops') with ordinality as stop(item, ord)
  loop
    begin
      v_seq := coalesce((v_item ->> 'seq')::integer, v_ord);
      v_lng := (v_item ->> 'lng')::double precision;
      v_lat := (v_item ->> 'lat')::double precision;
    exception
      when invalid_text_representation then
        raise exception 'stops_invalid' using errcode = 'P0001';
    end;
    if v_seq is null or v_seq < 1 or v_lng is null or v_lat is null
       or v_lng < -180 or v_lng > 180 or v_lat < -90 or v_lat > 90 then
      raise exception 'stops_invalid' using errcode = 'P0001';
    end if;
    v_province := geo.resolve_province(v_item ->> 'province');
    if v_province is null then
      raise exception 'province_unknown' using errcode = 'P0001';
    end if;
    v_commune := nullif(btrim(v_item ->> 'commune'), '');
    if v_commune is null then
      raise exception 'commune_invalid' using errcode = 'P0001';
    end if;
    v_point := extensions.ST_SetSRID(extensions.ST_MakePoint(v_lng, v_lat), 4326)::extensions.geography;
    insert into listing.listing_stops (listing_id, seq, point, province, commune)
    values (v_row.id, v_seq, v_point, v_province, v_commune);
  end loop;

  select count(*) into v_count from listing.listing_stops where listing_id = v_row.id;
  if v_count < 2
     or not exists (
       select 1 from listing.listing_stops where listing_id = v_row.id and seq = 1
     ) then
    raise exception 'stops_invalid' using errcode = 'P0001';
  end if;

  update listing.listings as listing_row
     set pickup_point = pickup.point,
         pickup_province = pickup.province,
         dropoff_point = dropoff.point,
         dropoff_province = dropoff.province,
         updated_at = now()
    from listing.listing_stops as pickup,
         listing.listing_stops as dropoff
   where listing_row.id = v_row.id
     and pickup.listing_id = v_row.id
     and pickup.seq = 1
     and dropoff.listing_id = v_row.id
     and dropoff.seq = (
       select max(stop.seq) from listing.listing_stops as stop where stop.listing_id = v_row.id
     )
     and dropoff.seq > 1
  returning listing_row.* into v_row;

  if not found then
    raise exception 'stops_invalid' using errcode = 'P0001';
  end if;

  return v_row;
end;
$$;

create or replace function api.publish_listing(p_listing_id uuid)
returns listing.listings
language plpgsql
security definer
set search_path = ''
as $$
declare
  v listing.listings;
begin
  select * into v from listing.listings where id = p_listing_id for update;
  if not found then
    raise exception 'listing_not_found' using errcode = 'P0002';
  end if;

  if not party.has_role(v.shipper_org_id, array['shipper_admin', 'shipper_member']) then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  if v.status <> 'draft' then
    raise exception 'invalid_transition: % -> open', v.status using errcode = 'P0001';
  end if;

  update listing.listings
     set status = 'open',
         updated_at = now()
   where id = p_listing_id
  returning * into v;

  insert into outbox.events (aggregate, aggregate_id, type, payload)
  values ('listing', v.id, 'listing.published', jsonb_build_object('listing_id', v.id));

  return v;
end;
$$;

revoke all on function api.create_listing(jsonb) from public, anon;
revoke all on function api.publish_listing(uuid) from public, anon;
grant execute on function api.create_listing(jsonb) to authenticated;
grant execute on function api.publish_listing(uuid) to authenticated;
