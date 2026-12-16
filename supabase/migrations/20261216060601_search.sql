-- Tìm theo tuyến và cụm bản đồ. Không trả tọa độ gốc, không trả liên hệ.

create or replace function api.caller_has_any_role(p_roles text[])
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select party.is_ops()
    or exists (
      select 1
      from unnest(party.current_org_ids()) as org_id
      where party.has_role(org_id, p_roles)
    );
$$;

revoke all on function api.caller_has_any_role(text[]) from public, anon, authenticated;

create or replace function api.snap_point(p_point extensions.geography)
returns extensions.geography
language sql
immutable
set search_path = ''
as $$
  select case
    when p_point is null then null
    else extensions.ST_SetSRID(
      extensions.ST_SnapToGrid(p_point::extensions.geometry, 0.05),
      4326
    )::extensions.geography
  end;
$$;

revoke all on function api.snap_point(extensions.geography) from public, anon, authenticated;

create or replace function api.search_listings(p_filters jsonb)
returns table (
  id uuid,
  pickup_province text,
  dropoff_province text,
  pickup_snapped extensions.geography,
  dropoff_snapped extensions.geography,
  distance_km numeric,
  match_reasons text[],
  vehicle_type text,
  weight_kg integer,
  mode text,
  created_at timestamptz
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_filters jsonb := coalesce(p_filters, '{}'::jsonb);
  v_pickup extensions.geography;
  v_dropoff extensions.geography;
  v_radius numeric;
  v_limit integer;
  v_offset integer;
begin
  if not api.caller_has_any_role(array['carrier_admin', 'dispatcher']) then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  begin
    v_pickup := extensions.ST_SetSRID(
      extensions.ST_MakePoint(
        (v_filters #>> '{pickup,lng}')::double precision,
        (v_filters #>> '{pickup,lat}')::double precision
      ),
      4326
    )::extensions.geography;
    v_dropoff := extensions.ST_SetSRID(
      extensions.ST_MakePoint(
        (v_filters #>> '{dropoff,lng}')::double precision,
        (v_filters #>> '{dropoff,lat}')::double precision
      ),
      4326
    )::extensions.geography;
    v_radius := coalesce(nullif(v_filters ->> 'radius_m', '')::numeric, 30000);
    v_limit := coalesce(nullif(v_filters ->> 'limit', '')::integer, 20);
    v_offset := coalesce(nullif(v_filters ->> 'offset', '')::integer, 0);
  exception
    when invalid_text_representation then
      raise exception 'route_invalid' using errcode = 'P0001';
  end;

  if v_pickup is null or v_dropoff is null or v_radius <= 0 or v_radius > 200000 then
    raise exception 'radius_invalid' using errcode = 'P0001';
  end if;
  if v_limit < 1 or v_limit > 50 then
    raise exception 'limit_invalid' using errcode = 'P0001';
  end if;
  if v_offset < 0 then
    raise exception 'offset_invalid' using errcode = 'P0001';
  end if;

  return query
  select
    found.id,
    found.pickup_province,
    found.dropoff_province,
    found.pickup_snapped,
    found.dropoff_snapped,
    found.distance_km,
    found.match_reasons,
    found.vehicle_type,
    found.weight_kg,
    found.mode,
    found.created_at
  from (
    select
      listing_row.id,
      listing_row.pickup_province,
      listing_row.dropoff_province,
      api.snap_point(listing_row.pickup_point) as pickup_snapped,
      api.snap_point(listing_row.dropoff_point) as dropoff_snapped,
      round((extensions.ST_Distance(listing_row.pickup_point, v_pickup) / 1000.0)::numeric, 1) as distance_km,
      extensions.ST_Distance(listing_row.pickup_point, v_pickup) as distance_m,
      array_remove(array[
        'pickup_within_radius',
        'dropoff_within_radius',
        case when v_filters ? 'vehicle_type' then 'vehicle_type' end,
        case when v_filters ? 'weight_kg' then 'weight' end,
        case when coalesce((v_filters ->> 'requires_temp')::boolean, false) then 'temperature' end
      ]::text[], null) as match_reasons,
      listing_row.vehicle_type,
      listing_row.weight_kg,
      listing_row.mode,
      listing_row.created_at
    from listing.listings as listing_row
    where listing_row.status = 'open'
      and listing_row.expires_at > now()
      and extensions.ST_DWithin(listing_row.pickup_point, v_pickup, v_radius)
      and extensions.ST_DWithin(listing_row.dropoff_point, v_dropoff, v_radius)
      and (
        not (v_filters ? 'vehicle_type')
        or listing_row.vehicle_type = v_filters ->> 'vehicle_type'
      )
      and (
        not (v_filters ? 'weight_kg')
        or listing_row.weight_kg <= (v_filters ->> 'weight_kg')::integer
      )
      and (
        not coalesce((v_filters ->> 'requires_temp')::boolean, false)
        or (
          listing_row.requires_temp
          and listing_row.temp_min_c >= (v_filters ->> 'temp_min_c')::numeric
          and listing_row.temp_max_c <= (v_filters ->> 'temp_max_c')::numeric
        )
      )
  ) as found
  order by cardinality(found.match_reasons) desc, found.distance_m asc, found.created_at desc
  limit v_limit
  offset v_offset;
end;
$$;

create or replace function api.search_offers(p_filters jsonb)
returns table (
  id uuid,
  pickup_province text,
  dropoff_province text,
  pickup_snapped extensions.geography,
  dropoff_snapped extensions.geography,
  distance_km numeric,
  match_reasons text[],
  vehicle_type text,
  weight_kg integer,
  mode text,
  created_at timestamptz
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_filters jsonb := coalesce(p_filters, '{}'::jsonb);
  v_pickup extensions.geography;
  v_dropoff extensions.geography;
  v_b_province text;
  v_radius numeric;
  v_limit integer;
  v_offset integer;
begin
  if not api.caller_has_any_role(array['shipper_admin', 'shipper_member']) then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  begin
    v_pickup := extensions.ST_SetSRID(
      extensions.ST_MakePoint(
        (v_filters #>> '{pickup,lng}')::double precision,
        (v_filters #>> '{pickup,lat}')::double precision
      ),
      4326
    )::extensions.geography;
    v_dropoff := extensions.ST_SetSRID(
      extensions.ST_MakePoint(
        (v_filters #>> '{dropoff,lng}')::double precision,
        (v_filters #>> '{dropoff,lat}')::double precision
      ),
      4326
    )::extensions.geography;
    v_radius := coalesce(nullif(v_filters ->> 'radius_m', '')::numeric, 30000);
    v_limit := coalesce(nullif(v_filters ->> 'limit', '')::integer, 20);
    v_offset := coalesce(nullif(v_filters ->> 'offset', '')::integer, 0);
  exception
    when invalid_text_representation then
      raise exception 'route_invalid' using errcode = 'P0001';
  end;

  if v_pickup is null or v_dropoff is null or v_radius <= 0 or v_radius > 200000 then
    raise exception 'radius_invalid' using errcode = 'P0001';
  end if;
  if v_limit < 1 or v_limit > 50 then
    raise exception 'limit_invalid' using errcode = 'P0001';
  end if;
  if v_offset < 0 then
    raise exception 'offset_invalid' using errcode = 'P0001';
  end if;

  select province.code
    into v_b_province
  from geo.provinces as province
  order by extensions.ST_Distance(province.center, v_dropoff)
  limit 1;

  return query
  select
    found.id,
    found.pickup_province,
    found.dropoff_province,
    found.pickup_snapped,
    found.dropoff_snapped,
    found.distance_km,
    found.match_reasons,
    found.vehicle_type,
    found.weight_kg,
    found.mode,
    found.created_at
  from (
    select
      offer_row.id,
      offer_row.available_province as pickup_province,
      offer_row.heading_province as dropoff_province,
      api.snap_point(offer_row.available_point) as pickup_snapped,
      null::extensions.geography as dropoff_snapped,
      round((extensions.ST_Distance(offer_row.available_point, v_pickup) / 1000.0)::numeric, 1) as distance_km,
      extensions.ST_Distance(offer_row.available_point, v_pickup) as distance_m,
      array_remove(array[
        'pickup_within_radius',
        case
          when offer_row.heading_province is not null and offer_row.heading_province = v_b_province
            then 'heading_match'
        end,
        case when v_filters ? 'vehicle_type' then 'vehicle_type' end,
        case when v_filters ? 'weight_kg' then 'weight' end,
        case when coalesce((v_filters ->> 'requires_temp')::boolean, false) then 'temperature' end
      ]::text[], null) as match_reasons,
      vehicle.vehicle_type,
      vehicle.capacity_kg as weight_kg,
      null::text as mode,
      offer_row.created_at
    from capacity.offers as offer_row
    join party.vehicles as vehicle on vehicle.id = offer_row.vehicle_id
    where offer_row.status = 'open'
      and extensions.ST_DWithin(offer_row.available_point, v_pickup, v_radius)
      and (
        not (v_filters ? 'vehicle_type')
        or vehicle.vehicle_type = v_filters ->> 'vehicle_type'
      )
      and (
        not (v_filters ? 'weight_kg')
        or vehicle.capacity_kg >= (v_filters ->> 'weight_kg')::integer
      )
      and (
        not coalesce((v_filters ->> 'requires_temp')::boolean, false)
        or (
          vehicle.temp_min_c <= (v_filters ->> 'temp_min_c')::numeric
          and vehicle.temp_max_c >= (v_filters ->> 'temp_max_c')::numeric
        )
      )
  ) as found
  order by cardinality(found.match_reasons) desc, found.distance_m asc, found.created_at desc
  limit v_limit
  offset v_offset;
end;
$$;

create or replace function api.map_listing_clusters(
  p_bbox jsonb,
  p_zoom numeric,
  p_filters jsonb
)
returns table (
  province text,
  count integer
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_filters jsonb := coalesce(p_filters, '{}'::jsonb);
  v_west numeric;
  v_south numeric;
  v_east numeric;
  v_north numeric;
begin
  if auth.uid() is null then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if p_zoom is null or p_zoom < 0 or p_zoom > 22 then
    raise exception 'zoom_invalid' using errcode = 'P0001';
  end if;

  begin
    v_west := (p_bbox ->> 'west')::numeric;
    v_south := (p_bbox ->> 'south')::numeric;
    v_east := (p_bbox ->> 'east')::numeric;
    v_north := (p_bbox ->> 'north')::numeric;
  exception
    when invalid_text_representation then
      raise exception 'bbox_invalid' using errcode = 'P0001';
  end;

  if v_west is null or v_south is null or v_east is null or v_north is null
     or v_east <= v_west or v_north <= v_south then
    raise exception 'bbox_invalid' using errcode = 'P0001';
  end if;
  -- Lãnh thổ Việt Nam mở rộng, gồm Hoàng Sa và Trường Sa: khoảng 17° kinh, 18° vĩ.
  if (v_east - v_west) > 17 or (v_north - v_south) > 18 then
    raise exception 'bbox_too_large' using errcode = 'P0001';
  end if;

  return query
  select listing_row.pickup_province, count(*)::integer
  from listing.listings as listing_row
  where listing_row.status = 'open'
    and listing_row.expires_at > now()
    and extensions.ST_Intersects(
      listing_row.pickup_point,
      extensions.ST_SetSRID(
        extensions.ST_MakeEnvelope(v_west::double precision, v_south::double precision, v_east::double precision, v_north::double precision),
        4326
      )::extensions.geography
    )
    and (
      not (v_filters ? 'vehicle_type')
      or listing_row.vehicle_type = v_filters ->> 'vehicle_type'
    )
  group by listing_row.pickup_province
  order by listing_row.pickup_province;
end;
$$;

revoke all on function api.search_listings(jsonb) from public, anon;
revoke all on function api.search_offers(jsonb) from public, anon;
revoke all on function api.map_listing_clusters(jsonb, numeric, jsonb) from public, anon;
grant execute on function api.search_listings(jsonb) to authenticated;
grant execute on function api.search_offers(jsonb) to authenticated;
grant execute on function api.map_listing_clusters(jsonb, numeric, jsonb) to authenticated;
