-- Đặt chỗ, OTP bcrypt, và ảnh chụp hợp đồng. Mã OTP không vào bảng và không vào outbox.

create extension if not exists pgcrypto with schema extensions;

grant usage on schema booking to authenticated, service_role;

alter table listing.listing_stops
  add column address_detail text;

create table booking.bookings (
  id uuid primary key default gen_random_uuid(),
  listing_id uuid not null references listing.listings (id),
  quote_id uuid not null unique references quote.quotes (id),
  shipper_org_id uuid not null references party.organizations (id),
  carrier_org_id uuid not null references party.organizations (id),
  payer_org_id uuid not null references party.organizations (id),
  price_vnd bigint not null,
  status text not null default 'pending_confirm',
  contract_path text,
  contract_snapshot jsonb not null,
  contract_sha256 text not null,
  shipper_confirmed_at timestamptz,
  carrier_confirmed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint bookings_price_positive check (price_vnd > 0),
  constraint bookings_status_known check (
    status in (
      'pending_confirm',
      'confirmed',
      'in_progress',
      'delivered',
      'settled',
      'cancelled',
      'disputed'
    )
  ),
  constraint bookings_sha256_hex check (contract_sha256 ~ '^[0-9a-f]{64}$')
);

create index bookings_listing_id_idx on booking.bookings (listing_id);
create index bookings_shipper_org_id_idx on booking.bookings (shipper_org_id);
create index bookings_carrier_org_id_idx on booking.bookings (carrier_org_id);
create index bookings_payer_org_id_idx on booking.bookings (payer_org_id);
create unique index bookings_one_active_per_listing_idx
  on booking.bookings (listing_id)
  where status <> 'cancelled';
create index bookings_pending_created_idx
  on booking.bookings (created_at)
  where status = 'pending_confirm';

create trigger bookings_touch_updated_at
  before update on booking.bookings
  for each row execute function party.touch_updated_at();

create table booking.confirmation_codes (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid not null references booking.bookings (id),
  side text not null,
  code_hash text,
  expires_at timestamptz,
  attempts integer not null default 0,
  resend_count integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (booking_id, side),
  constraint confirmation_codes_side_known check (side in ('shipper', 'carrier')),
  constraint confirmation_codes_attempts_range check (attempts between 0 and 5),
  constraint confirmation_codes_resend_range check (resend_count between 0 and 3),
  constraint confirmation_codes_hash_bcrypt check (
    code_hash is null or code_hash like '$2%'
  )
);

create index confirmation_codes_booking_id_idx
  on booking.confirmation_codes (booking_id);

create trigger confirmation_codes_touch_updated_at
  before update on booking.confirmation_codes
  for each row execute function party.touch_updated_at();

alter table booking.bookings enable row level security;
alter table booking.confirmation_codes enable row level security;

revoke all on booking.bookings from public, anon, authenticated;
revoke all on booking.confirmation_codes from public, anon, authenticated;
grant select on booking.bookings to authenticated;

create policy "parties read bookings"
  on booking.bookings
  for select
  to authenticated
  using (
    (select party.is_ops())
    or shipper_org_id in (
      select org_id from unnest((select party.current_org_ids())) as org_id
    )
    or carrier_org_id in (
      select org_id from unnest((select party.current_org_ids())) as org_id
    )
  );

-- Khóa đã được giữ theo thứ tự đơn → báo giá → booking.
create or replace function booking.release_pending_confirm(p_booking_id uuid)
returns booking.bookings
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_row booking.bookings;
  v_listing_id uuid;
  v_listing_status text;
begin
  update booking.bookings
     set status = 'cancelled',
         updated_at = now()
   where id = p_booking_id
     and status = 'pending_confirm'
  returning * into v_row;

  if not found then
    raise exception 'invalid_transition: % -> cancelled',
      (select status from booking.bookings where id = p_booking_id)
      using errcode = 'P0001';
  end if;

  update quote.quotes
     set status = 'withdrawn',
         updated_at = now()
   where id = v_row.quote_id
     and status = 'accepted';

  update listing.listings
     set status = case
           when expires_at <= now() then 'expired'
           else 'open'
         end,
         updated_at = now()
   where id = v_row.listing_id
     and status = 'booked'
  returning id, status into v_listing_id, v_listing_status;

  if v_listing_status = 'open' then
    insert into outbox.events (aggregate, aggregate_id, type, payload)
    values (
      'listing',
      v_listing_id,
      'listing.reopened',
      jsonb_build_object(
        'listing_id', v_listing_id,
        'booking_id', v_row.id
      )
    );
  end if;

  return v_row;
end;
$$;

create or replace function booking.issue_otp(p_booking_id uuid, p_side text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_listing_id uuid;
  v_quote_id uuid;
  v_booking booking.bookings;
  v_bytes bytea;
  v_code text;
  v_hash text;
begin
  if p_side not in ('shipper', 'carrier') then
    raise exception 'side_invalid' using errcode = 'P0001';
  end if;

  select listing_id, quote_id
    into v_listing_id, v_quote_id
  from booking.bookings
  where id = p_booking_id;

  if not found then
    raise exception 'booking_not_found' using errcode = 'P0002';
  end if;

  perform 1
  from listing.listings
  where id = v_listing_id
  for update;

  perform 1
  from quote.quotes
  where id = v_quote_id
  for update;

  select * into v_booking
  from booking.bookings
  where id = p_booking_id
  for update;

  if v_booking.status <> 'pending_confirm' then
    raise exception 'invalid_transition: % -> otp', v_booking.status
      using errcode = 'P0001';
  end if;

  v_bytes := extensions.gen_random_bytes(4);
  v_code := lpad(
    (
      (
        (get_byte(v_bytes, 0)::bigint << 24)
        + (get_byte(v_bytes, 1)::bigint << 16)
        + (get_byte(v_bytes, 2)::bigint << 8)
        + get_byte(v_bytes, 3)::bigint
      ) % 1000000
    )::text,
    6,
    '0'
  );
  v_hash := extensions.crypt(v_code, extensions.gen_salt('bf'));

  insert into booking.confirmation_codes (
    booking_id,
    side,
    code_hash,
    expires_at,
    attempts
  )
  values (
    p_booking_id,
    p_side,
    v_hash,
    now() + interval '10 minutes',
    0
  )
  on conflict (booking_id, side) do update
    set code_hash = excluded.code_hash,
        expires_at = excluded.expires_at,
        attempts = 0,
        updated_at = now();

  return v_code;
end;
$$;

create or replace function booking.run_hourly()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
  v_listing_id uuid;
  v_quote_id uuid;
  v_status text;
  v_created timestamptz;
begin
  perform quote.expire_submitted();

  for v_id in
    select id
    from booking.bookings
    where status = 'pending_confirm'
      and created_at < now() - interval '24 hours'
    order by listing_id, quote_id, id
  loop
    select listing_id, quote_id
      into v_listing_id, v_quote_id
    from booking.bookings
    where id = v_id;

    perform 1
    from listing.listings
    where id = v_listing_id
    for update;

    perform 1
    from quote.quotes
    where id = v_quote_id
    for update;

    select status, created_at
      into v_status, v_created
    from booking.bookings
    where id = v_id
    for update;

    if v_status = 'pending_confirm'
       and v_created < now() - interval '24 hours' then
      perform booking.release_pending_confirm(v_id);
    end if;
  end loop;
end;
$$;

create or replace function api.accept_quote(p_quote_id uuid)
returns booking.bookings
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_listing_id uuid;
  v_listing listing.listings;
  v_quote quote.quotes;
  v_shipper party.organizations;
  v_carrier party.organizations;
  v_snapshot jsonb;
  v_sha text;
  v_booking booking.bookings;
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

  perform 1
  from quote.quotes
  where listing_id = v_listing_id
    and (id = p_quote_id or status = 'submitted')
  order by id
  for update;

  select * into v_listing
  from listing.listings
  where id = v_listing_id;

  select * into v_quote
  from quote.quotes
  where id = p_quote_id;

  if not party.has_role(v_listing.shipper_org_id, array['shipper_admin']) then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if v_quote.carrier_org_id = v_listing.shipper_org_id then
    raise exception 'self_quote_forbidden' using errcode = 'P0001';
  end if;
  if v_listing.status <> 'open' then
    raise exception 'invalid_transition: % -> booked', v_listing.status
      using errcode = 'P0001';
  end if;
  if v_listing.expires_at <= now() then
    raise exception 'listing_expired' using errcode = 'P0001';
  end if;
  if v_quote.status <> 'submitted' then
    raise exception 'invalid_transition: % -> accepted', v_quote.status
      using errcode = 'P0001';
  end if;
  if v_quote.valid_until <= now() then
    raise exception 'quote_expired' using errcode = 'P0001';
  end if;

  select * into v_shipper
  from party.organizations
  where id = v_listing.shipper_org_id;

  select * into v_carrier
  from party.organizations
  where id = v_quote.carrier_org_id;

  v_snapshot := jsonb_build_object(
    'snapshot_version', 1,
    'terms_version', '1',
    'listing_id', v_listing.id,
    'quote_id', v_quote.id,
    'price_vnd', v_quote.price_vnd,
    'vehicle_id', v_quote.vehicle_id,
    'payer_org_id', v_listing.shipper_org_id,
    'shipper', jsonb_build_object(
      'organization_id', v_shipper.id,
      'name', v_shipper.name,
      'tax_code', v_shipper.tax_code
    ),
    'carrier', jsonb_build_object(
      'organization_id', v_carrier.id,
      'name', v_carrier.name,
      'tax_code', v_carrier.tax_code
    ),
    'pickup_province', v_listing.pickup_province,
    'dropoff_province', v_listing.dropoff_province,
    'pickup_window', v_listing.pickup_window::text,
    'cargo_type', v_listing.cargo_type,
    'weight_kg', v_listing.weight_kg,
    'requires_temp', v_listing.requires_temp,
    'temp_min_c', v_listing.temp_min_c,
    'temp_max_c', v_listing.temp_max_c,
    'vehicle_type', v_listing.vehicle_type,
    'mode', v_listing.mode
  );
  v_sha := encode(
    extensions.digest(convert_to(v_snapshot::text, 'UTF8'), 'sha256'),
    'hex'
  );

  update listing.listings
     set status = 'booked',
         updated_at = now()
   where id = v_listing.id;

  update quote.quotes
     set status = 'accepted',
         updated_at = now()
   where id = v_quote.id;

  update quote.quotes
     set status = 'rejected',
         updated_at = now()
   where listing_id = v_listing.id
     and id <> v_quote.id
     and status = 'submitted';

  insert into booking.bookings (
    listing_id,
    quote_id,
    shipper_org_id,
    carrier_org_id,
    payer_org_id,
    price_vnd,
    status,
    contract_snapshot,
    contract_sha256
  )
  values (
    v_listing.id,
    v_quote.id,
    v_listing.shipper_org_id,
    v_quote.carrier_org_id,
    v_listing.shipper_org_id,
    v_quote.price_vnd,
    'pending_confirm',
    v_snapshot,
    v_sha
  )
  returning * into v_booking;

  insert into booking.confirmation_codes (booking_id, side)
  values
    (v_booking.id, 'shipper'),
    (v_booking.id, 'carrier');

  insert into outbox.events (aggregate, aggregate_id, type, payload)
  values
    (
      'booking',
      v_booking.id,
      'booking.otp_requested',
      jsonb_build_object('booking_id', v_booking.id, 'side', 'shipper')
    ),
    (
      'booking',
      v_booking.id,
      'booking.otp_requested',
      jsonb_build_object('booking_id', v_booking.id, 'side', 'carrier')
    );

  return v_booking;
end;
$$;

create or replace function api.confirm_booking(p_booking_id uuid, p_otp text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_listing_id uuid;
  v_quote_id uuid;
  v_booking booking.bookings;
  v_code booking.confirmation_codes;
  v_side text;
  v_shipper boolean;
  v_carrier boolean;
  v_attempts integer;
  v_result text;
begin
  select listing_id, quote_id
    into v_listing_id, v_quote_id
  from booking.bookings
  where id = p_booking_id;

  if not found then
    raise exception 'booking_not_found' using errcode = 'P0002';
  end if;

  perform 1
  from listing.listings
  where id = v_listing_id
  for update;

  perform 1
  from quote.quotes
  where id = v_quote_id
  for update;

  select * into v_booking
  from booking.bookings
  where id = p_booking_id
  for update;

  v_shipper := party.has_role(v_booking.shipper_org_id, array['shipper_admin']);
  v_carrier := party.has_role(v_booking.carrier_org_id, array['carrier_admin']);
  if v_shipper and v_carrier then
    raise exception 'side_ambiguous' using errcode = 'P0001';
  elsif v_shipper then
    v_side := 'shipper';
  elsif v_carrier then
    v_side := 'carrier';
  else
    raise exception 'forbidden' using errcode = '42501';
  end if;

  if v_booking.status <> 'pending_confirm' then
    raise exception 'invalid_transition: % -> confirmed', v_booking.status
      using errcode = 'P0001';
  end if;
  if v_side = 'shipper' and v_booking.shipper_confirmed_at is not null
     or v_side = 'carrier' and v_booking.carrier_confirmed_at is not null then
    raise exception 'already_confirmed' using errcode = 'P0001';
  end if;

  select * into v_code
  from booking.confirmation_codes
  where booking_id = p_booking_id
    and side = v_side
  for update;

  if not found or v_code.code_hash is null then
    return jsonb_build_object(
      'result', 'otp_invalid',
      'attempts_left', greatest(0, 5 - coalesce(v_code.attempts, 0)),
      'booking', to_jsonb(v_booking)
    );
  end if;
  if v_code.attempts >= 5 then
    return jsonb_build_object(
      'result', 'otp_locked',
      'attempts_left', 0,
      'booking', to_jsonb(v_booking)
    );
  end if;
  if v_code.expires_at is null or v_code.expires_at <= now() then
    raise exception 'otp_expired' using errcode = 'P0001';
  end if;
  if extensions.crypt(p_otp, v_code.code_hash) is distinct from v_code.code_hash then
    update booking.confirmation_codes
       set attempts = attempts + 1,
           updated_at = now()
     where id = v_code.id
    returning attempts into v_attempts;

    v_result := case when v_attempts >= 5 then 'otp_locked' else 'otp_invalid' end;
    return jsonb_build_object(
      'result', v_result,
      'attempts_left', greatest(0, 5 - v_attempts),
      'booking', to_jsonb(v_booking)
    );
  end if;

  update booking.bookings
     set shipper_confirmed_at = case
           when v_side = 'shipper' then now()
           else shipper_confirmed_at
         end,
         carrier_confirmed_at = case
           when v_side = 'carrier' then now()
           else carrier_confirmed_at
         end,
         updated_at = now()
   where id = p_booking_id
  returning * into v_booking;

  if v_booking.shipper_confirmed_at is not null
     and v_booking.carrier_confirmed_at is not null then
    update booking.bookings
       set status = 'confirmed',
           updated_at = now()
     where id = p_booking_id
       and status = 'pending_confirm'
    returning * into v_booking;

    if found then
      insert into outbox.events (aggregate, aggregate_id, type, payload)
      values (
        'booking',
        v_booking.id,
        'booking.confirmed',
        jsonb_build_object(
          'booking_id', v_booking.id,
          'listing_id', v_booking.listing_id,
          'quote_id', v_booking.quote_id
        )
      );
      v_result := 'confirmed';
    else
      v_result := 'ok';
    end if;
  else
    v_result := 'ok';
  end if;

  return jsonb_build_object(
    'result', v_result,
    'attempts_left', greatest(0, 5 - v_code.attempts),
    'booking', to_jsonb(v_booking)
  );
end;
$$;

create or replace function api.resend_booking_otp(p_booking_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_listing_id uuid;
  v_quote_id uuid;
  v_booking booking.bookings;
  v_code booking.confirmation_codes;
  v_side text;
  v_shipper boolean;
  v_carrier boolean;
begin
  select listing_id, quote_id
    into v_listing_id, v_quote_id
  from booking.bookings
  where id = p_booking_id;

  if not found then
    raise exception 'booking_not_found' using errcode = 'P0002';
  end if;

  perform 1
  from listing.listings
  where id = v_listing_id
  for update;

  perform 1
  from quote.quotes
  where id = v_quote_id
  for update;

  select * into v_booking
  from booking.bookings
  where id = p_booking_id
  for update;

  v_shipper := party.has_role(v_booking.shipper_org_id, array['shipper_admin']);
  v_carrier := party.has_role(v_booking.carrier_org_id, array['carrier_admin']);
  if v_shipper and v_carrier then
    raise exception 'side_ambiguous' using errcode = 'P0001';
  elsif v_shipper then
    v_side := 'shipper';
  elsif v_carrier then
    v_side := 'carrier';
  else
    raise exception 'forbidden' using errcode = '42501';
  end if;

  if v_booking.status <> 'pending_confirm' then
    raise exception 'invalid_transition: % -> otp', v_booking.status
      using errcode = 'P0001';
  end if;

  select * into v_code
  from booking.confirmation_codes
  where booking_id = p_booking_id
    and side = v_side
  for update;

  if not found then
    raise exception 'confirmation_not_found' using errcode = 'P0002';
  end if;
  if v_code.resend_count >= 3 then
    raise exception 'otp_resend_limit' using errcode = 'P0001';
  end if;

  update booking.confirmation_codes
     set resend_count = resend_count + 1,
         attempts = 0,
         updated_at = now()
   where id = v_code.id;

  insert into outbox.events (aggregate, aggregate_id, type, payload)
  values (
    'booking',
    p_booking_id,
    'booking.otp_requested',
    jsonb_build_object('booking_id', p_booking_id, 'side', v_side)
  );
end;
$$;

create or replace function api.cancel_booking(p_booking_id uuid)
returns booking.bookings
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_listing_id uuid;
  v_quote_id uuid;
  v_booking booking.bookings;
begin
  select listing_id, quote_id
    into v_listing_id, v_quote_id
  from booking.bookings
  where id = p_booking_id;

  if not found then
    raise exception 'booking_not_found' using errcode = 'P0002';
  end if;

  perform 1
  from listing.listings
  where id = v_listing_id
  for update;

  perform 1
  from quote.quotes
  where id = v_quote_id
  for update;

  select * into v_booking
  from booking.bookings
  where id = p_booking_id
  for update;

  if not (
    party.has_role(v_booking.shipper_org_id, array['shipper_admin'])
    or party.has_role(v_booking.carrier_org_id, array['carrier_admin'])
  ) then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if v_booking.status <> 'pending_confirm' then
    raise exception 'invalid_transition: % -> cancelled', v_booking.status
      using errcode = 'P0001';
  end if;

  return booking.release_pending_confirm(p_booking_id);
end;
$$;

create or replace function api.get_counterparty_contact(p_booking_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_booking booking.bookings;
  v_counterparty uuid;
  v_shipper boolean;
  v_carrier boolean;
  v_contact jsonb;
begin
  select * into v_booking
  from booking.bookings
  where id = p_booking_id;

  if not found then
    raise exception 'booking_not_found' using errcode = 'P0002';
  end if;

  v_shipper := party.has_role(
    v_booking.shipper_org_id,
    array['shipper_admin', 'shipper_member']
  );
  v_carrier := party.has_role(
    v_booking.carrier_org_id,
    array['carrier_admin', 'dispatcher']
  );
  if v_shipper and v_carrier then
    raise exception 'side_ambiguous' using errcode = 'P0001';
  elsif v_shipper then
    v_counterparty := v_booking.carrier_org_id;
  elsif v_carrier then
    v_counterparty := v_booking.shipper_org_id;
  else
    raise exception 'forbidden' using errcode = '42501';
  end if;

  if v_booking.status not in (
    'confirmed', 'in_progress', 'delivered', 'disputed', 'settled'
  ) then
    raise exception 'contact_hidden' using errcode = 'P0001';
  end if;

  select jsonb_build_object(
    'organization_id', org.id,
    'name', org.name,
    'contacts', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'contact_name', contact.contact_name,
          'phone', contact.phone,
          'email', contact.email
        )
        order by contact.created_at, contact.id
      )
      from party.organization_contacts as contact
      where contact.organization_id = org.id
    ), '[]'::jsonb),
    'stops', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'seq', stop.seq,
          'province', stop.province,
          'commune', stop.commune,
          'address_detail', stop.address_detail
        )
        order by stop.seq
      )
      from listing.listing_stops as stop
      where stop.listing_id = v_booking.listing_id
    ), '[]'::jsonb)
  )
    into v_contact
  from party.organizations as org
  where org.id = v_counterparty;

  return v_contact;
end;
$$;

revoke all on function booking.release_pending_confirm(uuid) from public, anon, authenticated;
revoke all on function booking.issue_otp(uuid, text) from public, anon, authenticated;
revoke all on function booking.run_hourly() from public, anon, authenticated;
revoke all on function api.accept_quote(uuid) from public, anon;
revoke all on function api.confirm_booking(uuid, text) from public, anon;
revoke all on function api.resend_booking_otp(uuid) from public, anon;
revoke all on function api.cancel_booking(uuid) from public, anon;
revoke all on function api.get_counterparty_contact(uuid) from public, anon;

grant execute on function booking.issue_otp(uuid, text) to service_role;
grant execute on function api.accept_quote(uuid) to authenticated;
grant execute on function api.confirm_booking(uuid, text) to authenticated;
grant execute on function api.resend_booking_otp(uuid) to authenticated;
grant execute on function api.cancel_booking(uuid) to authenticated;
grant execute on function api.get_counterparty_contact(uuid) to authenticated;

select cron.schedule(
  'marketplace-hourly',
  '0 * * * *',
  'select booking.run_hourly()'
);

-- Lưu address_detail trên điểm dừng. Cột này không trả ở tìm kiếm.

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
  v_detail text;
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
    v_detail := nullif(btrim(v_item ->> 'address_detail'), '');
    v_point := extensions.ST_SetSRID(extensions.ST_MakePoint(v_lng, v_lat), 4326)::extensions.geography;
    insert into listing.listing_stops (listing_id, seq, point, province, commune, address_detail)
    values (v_row.id, v_seq, v_point, v_province, v_commune, v_detail);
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

