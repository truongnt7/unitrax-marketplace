-- Báo giá. Client chỉ đọc: nhà xe thấy giá của mình, chủ hàng thấy giá trên đơn của mình.

grant usage on schema quote to authenticated, service_role;

create table quote.quotes (
  id uuid primary key default gen_random_uuid(),
  listing_id uuid not null references listing.listings (id),
  carrier_org_id uuid not null references party.organizations (id),
  vehicle_id uuid references party.vehicles (id),
  price_vnd bigint not null,
  suggested_price_vnd bigint,
  valid_until timestamptz not null,
  note text,
  status text not null default 'submitted',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint quotes_price_positive check (price_vnd > 0),
  constraint quotes_suggested_nonnegative check (
    suggested_price_vnd is null or suggested_price_vnd >= 0
  ),
  constraint quotes_status_known check (
    status in ('submitted', 'accepted', 'rejected', 'withdrawn', 'expired')
  )
);

create index quotes_listing_id_idx on quote.quotes (listing_id);
create index quotes_carrier_org_id_idx on quote.quotes (carrier_org_id);
create index quotes_vehicle_id_idx on quote.quotes (vehicle_id);
create unique index quotes_one_submitted_per_carrier_idx
  on quote.quotes (listing_id, carrier_org_id)
  where status = 'submitted';
create index quotes_submitted_valid_until_idx
  on quote.quotes (valid_until)
  where status = 'submitted';

create trigger quotes_touch_updated_at
  before update on quote.quotes
  for each row execute function party.touch_updated_at();

alter table quote.quotes enable row level security;

revoke all on quote.quotes from public, anon, authenticated;
grant select on quote.quotes to authenticated;

create policy "parties read quotes"
  on quote.quotes
  for select
  to authenticated
  using (
    (select party.is_ops())
    or carrier_org_id in (
      select org_id from unnest((select party.current_org_ids())) as org_id
    )
    or exists (
      select 1
      from listing.listings as listing_row
      where listing_row.id = listing_id
        and listing_row.shipper_org_id in (
          select org_id from unnest((select party.current_org_ids())) as org_id
        )
    )
  );

create or replace function api.submit_quote(
  p_listing_id uuid,
  p_price_vnd bigint,
  p_vehicle_id uuid,
  p_valid_until timestamptz,
  p_note text,
  p_carrier_org_id uuid default null
)
returns quote.quotes
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_org uuid;
  v_orgs uuid[];
  v_listing listing.listings;
  v_vehicle party.vehicles;
  v_row quote.quotes;
begin
  if p_carrier_org_id is not null then
    if not party.has_role(p_carrier_org_id, array['carrier_admin', 'dispatcher']) then
      raise exception 'forbidden' using errcode = '42501';
    end if;
    v_org := p_carrier_org_id;
  else
    select coalesce(array_agg(org_id), '{}'::uuid[])
      into v_orgs
    from unnest((select party.current_org_ids())) as org_id
    where party.has_role(org_id, array['carrier_admin', 'dispatcher']);

    if cardinality(v_orgs) = 0 then
      raise exception 'forbidden' using errcode = '42501';
    elsif cardinality(v_orgs) > 1 then
      raise exception 'org_required' using errcode = 'P0001';
    end if;
    v_org := v_orgs[1];
  end if;

  if p_price_vnd is null or p_price_vnd <= 0 then
    raise exception 'price_invalid' using errcode = 'P0001';
  end if;

  perform 1
  from listing.listings
  where id = p_listing_id
  for update;

  select * into v_listing
  from listing.listings
  where id = p_listing_id;

  if not found then
    raise exception 'listing_not_found' using errcode = 'P0002';
  end if;
  if v_org = v_listing.shipper_org_id then
    raise exception 'self_quote_forbidden' using errcode = 'P0001';
  end if;
  if v_listing.status <> 'open' then
    raise exception 'invalid_transition: % -> quoted', v_listing.status
      using errcode = 'P0001';
  end if;
  if p_valid_until is null
     or p_valid_until <= now()
     or p_valid_until > v_listing.expires_at then
    raise exception 'valid_until_invalid' using errcode = 'P0001';
  end if;

  if p_vehicle_id is not null then
    select * into v_vehicle
    from party.vehicles
    where id = p_vehicle_id
    for share;

    if not found then
      raise exception 'vehicle_not_found' using errcode = 'P0002';
    end if;
    if v_vehicle.organization_id <> v_org then
      raise exception 'forbidden' using errcode = '42501';
    end if;
    if v_vehicle.docs_valid_until is not null
       and v_vehicle.docs_valid_until < current_date then
      raise exception 'vehicle_docs_expired' using errcode = 'P0001';
    end if;
  end if;

  perform 1
  from quote.quotes
  where listing_id = p_listing_id
    and carrier_org_id = v_org
    and status = 'submitted'
  order by id
  for update;

  update quote.quotes
     set status = 'withdrawn',
         updated_at = now()
   where listing_id = p_listing_id
     and carrier_org_id = v_org
     and status = 'submitted';

  insert into quote.quotes (
    listing_id,
    carrier_org_id,
    vehicle_id,
    price_vnd,
    valid_until,
    note,
    status
  )
  values (
    p_listing_id,
    v_org,
    p_vehicle_id,
    p_price_vnd,
    p_valid_until,
    nullif(btrim(p_note), ''),
    'submitted'
  )
  returning * into v_row;

  insert into outbox.events (aggregate, aggregate_id, type, payload)
  values (
    'quote',
    v_row.id,
    'quote.submitted',
    jsonb_build_object(
      'quote_id', v_row.id,
      'listing_id', v_row.listing_id,
      'carrier_org_id', v_row.carrier_org_id
    )
  );

  return v_row;
end;
$$;

create or replace function api.withdraw_quote(p_quote_id uuid)
returns quote.quotes
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_listing_id uuid;
  v_row quote.quotes;
begin
  select listing_id into v_listing_id
  from quote.quotes
  where id = p_quote_id;

  if not found then
    raise exception 'quote_not_found' using errcode = 'P0002';
  end if;

  perform 1
  from listing.listings
  where id = v_listing_id
  for update;

  select * into v_row
  from quote.quotes
  where id = p_quote_id
  for update;

  if not party.has_role(v_row.carrier_org_id, array['carrier_admin', 'dispatcher']) then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if v_row.status <> 'submitted' then
    raise exception 'invalid_transition: % -> withdrawn', v_row.status
      using errcode = 'P0001';
  end if;

  update quote.quotes
     set status = 'withdrawn',
         updated_at = now()
   where id = p_quote_id
  returning * into v_row;

  return v_row;
end;
$$;

create or replace function quote.expire_submitted()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_listing_id uuid;
begin
  for v_listing_id in
    select distinct listing_id
    from quote.quotes
    where status = 'submitted'
      and valid_until <= now()
    order by listing_id
  loop
    perform 1
    from listing.listings
    where id = v_listing_id
    for update;

    perform 1
    from quote.quotes
    where listing_id = v_listing_id
      and status = 'submitted'
      and valid_until <= now()
    order by id
    for update;

    update quote.quotes
       set status = 'expired',
           updated_at = now()
     where listing_id = v_listing_id
       and status = 'submitted'
       and valid_until <= now();
  end loop;
end;
$$;

revoke all on function api.submit_quote(uuid, bigint, uuid, timestamptz, text, uuid) from public, anon;
revoke all on function api.withdraw_quote(uuid) from public, anon;
revoke all on function quote.expire_submitted() from public, anon, authenticated;
grant execute on function api.submit_quote(uuid, bigint, uuid, timestamptz, text, uuid) to authenticated;
grant execute on function api.withdraw_quote(uuid) to authenticated;
