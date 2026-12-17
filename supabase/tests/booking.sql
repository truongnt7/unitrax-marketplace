begin;
select plan(46);

create temp table hold (
  key text primary key,
  id uuid not null
);
create temp table otp_seen (
  side text not null,
  booking_id uuid not null,
  code text not null
);
create temp table race_result (
  slot text,
  ok boolean,
  sqlstate text,
  message text
);
grant all on hold, otp_seen, race_result to public;

insert into auth.users (id, aud, role, email)
values
  ('00000000-0000-0000-0000-00000000f0a0', 'authenticated', 'authenticated', 'book-shipper@example.test'),
  ('00000000-0000-0000-0000-00000000f0a2', 'authenticated', 'authenticated', 'book-member@example.test'),
  ('00000000-0000-0000-0000-00000000f0b0', 'authenticated', 'authenticated', 'book-carrier-b@example.test'),
  ('00000000-0000-0000-0000-00000000f0c0', 'authenticated', 'authenticated', 'book-carrier-c@example.test'),
  ('00000000-0000-0000-0000-00000000f0d0', 'authenticated', 'authenticated', 'book-outsider@example.test');

insert into party.organizations (id, tax_code, name, roles)
values
  ('00000000-0000-0000-0000-00000000f0a1', '0100000401', 'Chủ hàng đặt chỗ', array['shipper']),
  ('00000000-0000-0000-0000-00000000f0b1', '0100000402', 'Nhà xe Bình', array['carrier']),
  ('00000000-0000-0000-0000-00000000f0c1', '0100000403', 'Nhà xe Châu', array['carrier']),
  ('00000000-0000-0000-0000-00000000f0d1', '0100000404', 'Người ngoài', array['carrier']);

insert into party.memberships (user_id, organization_id, role)
values
  ('00000000-0000-0000-0000-00000000f0a0', '00000000-0000-0000-0000-00000000f0a1', 'shipper_admin'),
  ('00000000-0000-0000-0000-00000000f0a2', '00000000-0000-0000-0000-00000000f0a1', 'shipper_member'),
  ('00000000-0000-0000-0000-00000000f0b0', '00000000-0000-0000-0000-00000000f0b1', 'carrier_admin'),
  ('00000000-0000-0000-0000-00000000f0c0', '00000000-0000-0000-0000-00000000f0c1', 'carrier_admin'),
  ('00000000-0000-0000-0000-00000000f0d0', '00000000-0000-0000-0000-00000000f0d1', 'carrier_admin');

insert into party.organization_contacts (organization_id, contact_name, phone, email)
values
  ('00000000-0000-0000-0000-00000000f0a1', 'Lan', '0900000001', 'lan@example.test'),
  ('00000000-0000-0000-0000-00000000f0b1', 'Bình', '0900000002', 'binh@example.test');

select set_config('test.shipper_claims', json_build_object(
  'sub', '00000000-0000-0000-0000-00000000f0a0',
  'role', 'authenticated',
  'org_ids', json_build_array('00000000-0000-0000-0000-00000000f0a1'),
  'org_roles', json_build_object(
    '00000000-0000-0000-0000-00000000f0a1', json_build_array('shipper_admin')
  )
)::text, true);
select set_config('test.member_claims', json_build_object(
  'sub', '00000000-0000-0000-0000-00000000f0a2',
  'role', 'authenticated',
  'org_ids', json_build_array('00000000-0000-0000-0000-00000000f0a1'),
  'org_roles', json_build_object(
    '00000000-0000-0000-0000-00000000f0a1', json_build_array('shipper_member')
  )
)::text, true);
select set_config('test.carrier_b_claims', json_build_object(
  'sub', '00000000-0000-0000-0000-00000000f0b0',
  'role', 'authenticated',
  'org_ids', json_build_array('00000000-0000-0000-0000-00000000f0b1'),
  'org_roles', json_build_object(
    '00000000-0000-0000-0000-00000000f0b1', json_build_array('carrier_admin')
  )
)::text, true);
select set_config('test.carrier_c_claims', json_build_object(
  'sub', '00000000-0000-0000-0000-00000000f0c0',
  'role', 'authenticated',
  'org_ids', json_build_array('00000000-0000-0000-0000-00000000f0c1'),
  'org_roles', json_build_object(
    '00000000-0000-0000-0000-00000000f0c1', json_build_array('carrier_admin')
  )
)::text, true);
select set_config('test.outsider_claims', json_build_object(
  'sub', '00000000-0000-0000-0000-00000000f0d0',
  'role', 'authenticated',
  'org_ids', json_build_array('00000000-0000-0000-0000-00000000f0d1'),
  'org_roles', json_build_object(
    '00000000-0000-0000-0000-00000000f0d1', json_build_array('carrier_admin')
  )
)::text, true);

do $do$
declare
  v_listing listing.listings;
  v_i integer;
begin
  execute 'set local role authenticated';
  perform set_config('request.jwt.claims', current_setting('test.shipper_claims'), true);
  for v_i in 1..5 loop
    v_listing := api.create_listing(jsonb_build_object(
      'shipper_org_id', '00000000-0000-0000-0000-00000000f0a1',
      'pickup_window', tstzrange(now() + interval '2 days', now() + interval '4 days', '[)')::text,
      'cargo_type', 'hàng khô',
      'weight_kg', 1000 + v_i,
      'vehicle_type', 'box',
      'mode', 'ftl',
      'stops', jsonb_build_array(
        jsonb_build_object(
          'lng', 105.8417, 'lat', 21.0245, 'province', '01',
          'commune', 'Phường Hoàn Kiếm',
          'address_detail', 'Số ' || v_i || ' Hàng Bông'
        ),
        jsonb_build_object(
          'lng', 106.7023, 'lat', 10.7791, 'province', '79',
          'commune', 'Phường Bến Nghé',
          'address_detail', 'Số ' || v_i || ' Nguyễn Huệ'
        )
      )
    ));
    perform api.publish_listing(v_listing.id);
    insert into hold(key, id) values ('l' || v_i, v_listing.id);
  end loop;
  reset role;
end
$do$;

do $do$
declare
  v_quote quote.quotes;
  v_i integer;
begin
  execute 'set local role authenticated';
  perform set_config('request.jwt.claims', current_setting('test.carrier_b_claims'), true);
  for v_i in 1..5 loop
    v_quote := api.submit_quote(
      (select id from hold where key = 'l' || v_i),
      4000000 + v_i,
      null,
      now() + interval '1 day',
      null
    );
    insert into hold(key, id) values ('qb' || v_i, v_quote.id);
  end loop;
  perform set_config('request.jwt.claims', current_setting('test.carrier_c_claims'), true);
  v_quote := api.submit_quote(
    (select id from hold where key = 'l1'),
    4500000,
    null,
    now() + interval '1 day',
    null
  );
  insert into hold(key, id) values ('qc1', v_quote.id);
  reset role;
end
$do$;

set local role authenticated;
select set_config('request.jwt.claims', current_setting('test.member_claims'), true);

select throws_ok(
  $$ select api.accept_quote((select id from hold where key = 'qb1')) $$,
  '42501',
  null,
  'shipper_member không chấp nhận báo giá'
);

reset role;
insert into quote.quotes (
  id, listing_id, carrier_org_id, price_vnd, valid_until, status
)
values (
  '00000000-0000-0000-0000-00000000f0e1',
  (select id from hold where key = 'l1'),
  '00000000-0000-0000-0000-00000000f0a1',
  1000,
  now() + interval '1 day',
  'submitted'
);

set local role authenticated;
select set_config('request.jwt.claims', current_setting('test.shipper_claims'), true);

select throws_ok(
  $$ select api.accept_quote('00000000-0000-0000-0000-00000000f0e1') $$,
  'P0001',
  'self_quote_forbidden',
  'Không chấp nhận báo giá của chính mình'
);

select is(
  (api.accept_quote((select id from hold where key = 'qb1'))).status,
  'pending_confirm',
  'Chấp nhận báo giá tạo booking pending_confirm'
);

insert into hold(key, id)
select 'b1', id
from booking.bookings
where quote_id = (select id from hold where key = 'qb1');

select is(
  (select payer_org_id from booking.bookings where id = (select id from hold where key = 'b1')),
  '00000000-0000-0000-0000-00000000f0a1'::uuid,
  'payer_org_id mặc định là chủ hàng'
);

select is(
  (select status from quote.quotes where id = (select id from hold where key = 'qc1')),
  'rejected',
  'Báo giá còn lại chuyển rejected'
);

select is(
  (select contract_snapshot ->> 'terms_version' from booking.bookings where id = (select id from hold where key = 'b1')),
  '1',
  'terms_version là 1'
);

select is(
  (select contract_snapshot ->> 'snapshot_version' from booking.bookings where id = (select id from hold where key = 'b1')),
  '1',
  'snapshot_version là 1'
);

select is(
  (select contract_snapshot -> 'shipper' ->> 'tax_code' from booking.bookings where id = (select id from hold where key = 'b1')),
  '0100000401',
  'Snapshot có mã số thuế chủ hàng'
);

select is(
  (select contract_snapshot -> 'carrier' ->> 'name' from booking.bookings where id = (select id from hold where key = 'b1')),
  'Nhà xe Bình',
  'Snapshot có tên nhà xe'
);

select is(
  (select contract_sha256 from booking.bookings where id = (select id from hold where key = 'b1')),
  (
    select encode(extensions.digest(convert_to(contract_snapshot::text, 'UTF8'), 'sha256'), 'hex')
    from booking.bookings
    where id = (select id from hold where key = 'b1')
  ),
  'contract_sha256 là sha256 của contract_snapshot::text'
);

select throws_ok(
  $$ select api.accept_quote((select id from hold where key = 'qb1')) $$,
  'P0001',
  null,
  'Chấp nhận hai lần trả P0001'
);

select throws_ok(
  $$ select api.accept_quote((select id from hold where key = 'qc1')) $$,
  'P0001',
  null,
  'Chấp nhận báo giá khác khi đơn đã booked trả P0001'
);

select throws_ok(
  $$ select booking.issue_otp((select id from hold where key = 'b1'), 'shipper') $$,
  '42501',
  null,
  'authenticated không gọi issue_otp'
);

reset role;

select ok(
  not exists (
    select 1
    from outbox.events
    where type = 'booking.otp_requested'
      and (
        payload - 'booking_id' - 'side' <> '{}'::jsonb
        or not (payload ? 'booking_id')
        or not (payload ? 'side')
      )
  ),
  'booking.otp_requested chỉ có booking_id và side'
);

do $do$
declare
  v_booking uuid := (select id from hold where key = 'b1');
  v_code text;
  v_bad text;
  v_i integer;
  v_state text;
begin
  execute 'set local role service_role';
  v_code := booking.issue_otp(v_booking, 'shipper');
  insert into otp_seen(side, booking_id, code) values ('shipper', v_booking, v_code);
  v_code := booking.issue_otp(v_booking, 'carrier');
  insert into otp_seen(side, booking_id, code) values ('carrier', v_booking, v_code);
  reset role;
end
$do$;

do $do$
declare
  v_booking uuid := (select id from hold where key = 'b1');
  v_code text;
  v_bad text;
  v_i integer;
  v_result text;
  v_left integer;
  v_payload jsonb;
begin
  select code into v_code
  from otp_seen
  where booking_id = v_booking
    and side = 'shipper';
  v_bad := case when v_code = '000000' then '000001' else '000000' end;
  execute 'set local role authenticated';
  perform set_config('request.jwt.claims', current_setting('test.shipper_claims'), true);
  for v_i in 1..4 loop
    v_payload := api.confirm_booking(v_booking, v_bad);
    v_result := v_payload ->> 'result';
    v_left := (v_payload ->> 'attempts_left')::integer;
    if v_result <> 'otp_invalid' or v_left <> 5 - v_i then
      raise exception 'attempt % result % left %', v_i, v_result, v_left;
    end if;
  end loop;
  v_payload := api.confirm_booking(v_booking, v_bad);
  v_result := v_payload ->> 'result';
  v_left := (v_payload ->> 'attempts_left')::integer;
  if v_result <> 'otp_locked' or v_left <> 0 then
    raise exception 'fifth result % left %', v_result, v_left;
  end if;
  v_payload := api.confirm_booking(v_booking, v_bad);
  v_result := v_payload ->> 'result';
  v_left := (v_payload ->> 'attempts_left')::integer;
  if v_result <> 'otp_locked' or v_left <> 0 then
    raise exception 'locked call result % left %', v_result, v_left;
  end if;
  reset role;
end
$do$;

select is(
  (
    select attempts
    from booking.confirmation_codes
    where booking_id = (select id from hold where key = 'b1')
      and side = 'shipper'
  ),
  5,
  'Sai mã 5 lần thì khóa và số lần được giữ sau khi hàm trả về'
);

select ok(
  (
    select extensions.crypt(seen.code, code.code_hash) = code.code_hash
    from otp_seen as seen
    join booking.confirmation_codes as code
      on code.booking_id = seen.booking_id
     and code.side = seen.side
    where seen.side = 'shipper'
  ),
  'Mã kiểm bằng crypt(input, code_hash)'
);

select ok(
  not exists (
    select 1
    from otp_seen as seen
    join booking.confirmation_codes as code
      on code.booking_id = seen.booking_id
     and (
       code.code_hash = seen.code
       or position(seen.code in coalesce(code.code_hash, '')) > 0
     )
  ),
  'Không có cột hash chứa mã dạng chữ'
);

select ok(
  not exists (
    select 1
    from otp_seen as seen
    join outbox.events as event
      on position(seen.code in event.payload::text) > 0
      or position(seen.code in event.type) > 0
    union all
    select 1
    from otp_seen as seen
    join booking.bookings as booked
      on booked.id = seen.booking_id
     and (
       position(seen.code in booked.contract_snapshot::text) > 0
       or position(seen.code in coalesce(booked.contract_sha256, '')) > 0
       or position(seen.code in coalesce(booked.contract_path, '')) > 0
     )
  ),
  'Payload và booking không chứa mã dạng chữ'
);

set local role authenticated;
select set_config('request.jwt.claims', current_setting('test.shipper_claims'), true);

select throws_ok(
  $$ select api.get_counterparty_contact((select id from hold where key = 'b1')) $$,
  'P0001',
  'contact_hidden',
  'Chưa confirmed thì không trả liên hệ'
);

select api.accept_quote((select id from hold where key = 'qb2'));
insert into hold(key, id)
select 'b2', id from booking.bookings where quote_id = (select id from hold where key = 'qb2');

reset role;
do $do$
declare
  v_code text;
begin
  execute 'set local role service_role';
  v_code := booking.issue_otp((select id from hold where key = 'b2'), 'shipper');
  insert into otp_seen(side, booking_id, code)
  values ('shipper', (select id from hold where key = 'b2'), v_code);
  reset role;
  update booking.confirmation_codes
     set expires_at = now() - interval '1 minute'
   where booking_id = (select id from hold where key = 'b2')
     and side = 'shipper';
end
$do$;

set local role authenticated;
select set_config('request.jwt.claims', current_setting('test.shipper_claims'), true);

select throws_ok(
  format(
    'select api.confirm_booking(%L, %L)',
    (select id from hold where key = 'b2'),
    (select code from otp_seen where booking_id = (select id from hold where key = 'b2') and side = 'shipper')
  ),
  'P0001',
  'otp_expired',
  'OTP hết hạn bị từ chối'
);

select api.accept_quote((select id from hold where key = 'qb3'));
insert into hold(key, id)
select 'b3', id from booking.bookings where quote_id = (select id from hold where key = 'qb3');

reset role;
do $do$
declare
  v_code text;
  v_booking uuid := (select id from hold where key = 'b3');
begin
  execute 'set local role service_role';
  v_code := booking.issue_otp(v_booking, 'shipper');
  insert into otp_seen(side, booking_id, code) values ('shipper', v_booking, v_code);
  v_code := booking.issue_otp(v_booking, 'carrier');
  insert into otp_seen(side, booking_id, code) values ('carrier', v_booking, v_code);
  reset role;
end
$do$;

set local role authenticated;
select set_config('request.jwt.claims', current_setting('test.shipper_claims'), true);
select api.confirm_booking(
  (select id from hold where key = 'b3'),
  (select code from otp_seen where booking_id = (select id from hold where key = 'b3') and side = 'shipper')
);

select throws_ok(
  $$ select api.get_counterparty_contact((select id from hold where key = 'b3')) $$,
  'P0001',
  'contact_hidden',
  'Mới một bên xác nhận thì liên hệ vẫn ẩn'
);

select set_config('request.jwt.claims', current_setting('test.carrier_b_claims'), true);
select is(
  (
    api.confirm_booking(
      (select id from hold where key = 'b3'),
      (select code from otp_seen where booking_id = (select id from hold where key = 'b3') and side = 'carrier')
    ) -> 'booking' ->> 'status'
  ),
  'confirmed',
  'Đủ hai bên thì booking confirmed'
);

select is_empty(
  $$ select 1 from party.organization_contacts
     where organization_id = '00000000-0000-0000-0000-00000000f0a1' $$,
  'Nhà xe không đọc thẳng liên hệ chủ hàng'
);

select is_empty(
  $$ select 1 from listing.listing_stops where address_detail = 'Số 3 Hàng Bông' $$,
  'Nhà xe không đọc address_detail trên bảng điểm dừng'
);

select is(
  (api.get_counterparty_contact((select id from hold where key = 'b3')) -> 'contacts' -> 0 ->> 'phone'),
  '0900000001',
  'Đã confirmed thì nhà xe thấy số chủ hàng'
);

select is(
  (api.get_counterparty_contact((select id from hold where key = 'b3')) -> 'stops' -> 0 ->> 'address_detail'),
  'Số 3 Hàng Bông',
  'Đã confirmed thì trả address_detail của điểm dừng'
);

select set_config('request.jwt.claims', current_setting('test.outsider_claims'), true);
select throws_ok(
  $$ select api.get_counterparty_contact((select id from hold where key = 'b3')) $$,
  '42501',
  null,
  'Người ngoài cuộc không lấy liên hệ'
);

reset role;
select is(
  (
    select count(*)::int
    from outbox.events
    where type = 'booking.confirmed'
      and aggregate_id = (select id from hold where key = 'b3')
  ),
  1,
  'Xác nhận lần lượt chỉ một booking.confirmed'
);

set local role authenticated;
select set_config('request.jwt.claims', current_setting('test.shipper_claims'), true);
select throws_ok(
  $$ select api.cancel_booking((select id from hold where key = 'b3')) $$,
  'P0001',
  null,
  'Đã confirmed thì không hủy'
);

select api.accept_quote((select id from hold where key = 'qb4'));
insert into hold(key, id)
select 'b4', id from booking.bookings where quote_id = (select id from hold where key = 'qb4');

reset role;
do $do$
declare
  v_code text;
  v_booking uuid := (select id from hold where key = 'b4');
begin
  execute 'set local role service_role';
  v_code := booking.issue_otp(v_booking, 'shipper');
  insert into otp_seen(side, booking_id, code) values ('shipper', v_booking, v_code);
  reset role;
end
$do$;

set local role authenticated;
select set_config('request.jwt.claims', current_setting('test.shipper_claims'), true);
select is(
  (
    api.confirm_booking(
      (select id from hold where key = 'b4'),
      case
        when (select code from otp_seen where booking_id = (select id from hold where key = 'b4') and side = 'shipper') = '111111'
          then '111112'
        else '111111'
      end
    ) ->> 'result'
  ),
  'otp_invalid',
  'Một lần OTP sai để kiểm tra gửi lại'
);

select api.resend_booking_otp((select id from hold where key = 'b4'));
select api.resend_booking_otp((select id from hold where key = 'b4'));
select api.resend_booking_otp((select id from hold where key = 'b4'));

select throws_ok(
  $$ select api.resend_booking_otp((select id from hold where key = 'b4')) $$,
  'P0001',
  'otp_resend_limit',
  'Gửi lại OTP quá 3 lần thì otp_resend_limit'
);

reset role;
select is(
  (
    select attempts
    from booking.confirmation_codes
    where booking_id = (select id from hold where key = 'b4')
      and side = 'shipper'
  ),
  0,
  'Gửi lại OTP đặt attempts về 0'
);

set local role authenticated;
select set_config('request.jwt.claims', current_setting('test.shipper_claims'), true);
select api.accept_quote((select id from hold where key = 'qb5'));
insert into hold(key, id)
select 'b5', id from booking.bookings where quote_id = (select id from hold where key = 'qb5');
select set_config('request.jwt.claims', current_setting('test.carrier_b_claims'), true);
select is(
  (api.cancel_booking((select id from hold where key = 'b5'))).status,
  'cancelled',
  'Nhà xe hủy booking pending_confirm'
);

reset role;
select is(
  (select status from listing.listings where id = (select id from hold where key = 'l5')),
  'open',
  'Hủy thì đơn booked trở lại open'
);
select is(
  (select status from quote.quotes where id = (select id from hold where key = 'qb5')),
  'withdrawn',
  'Hủy thì báo giá accepted chuyển withdrawn'
);
select is(
  (
    select count(*)::int
    from outbox.events
    where type = 'listing.reopened'
      and aggregate_id = (select id from hold where key = 'l5')
  ),
  1,
  'Hủy ghi listing.reopened'
);

insert into listing.listings (
  id, shipper_org_id, pickup_point, pickup_province, dropoff_point, dropoff_province,
  pickup_window, cargo_type, weight_kg, vehicle_type, mode, status, expires_at
)
values (
  '00000000-0000-0000-0000-00000000f201',
  '00000000-0000-0000-0000-00000000f0a1',
  extensions.ST_SetSRID(extensions.ST_MakePoint(105.84, 21.02), 4326)::extensions.geography,
  '01',
  extensions.ST_SetSRID(extensions.ST_MakePoint(106.70, 10.77), 4326)::extensions.geography,
  '79',
  tstzrange(now() + interval '2 days', now() + interval '4 days', '[)'),
  'hàng khô',
  700,
  'box',
  'ftl',
  'booked',
  now() - interval '1 hour'
);
insert into quote.quotes (
  id, listing_id, carrier_org_id, price_vnd, valid_until, status
)
values (
  '00000000-0000-0000-0000-00000000f202',
  '00000000-0000-0000-0000-00000000f201',
  '00000000-0000-0000-0000-00000000f0b1',
  2800000,
  now() + interval '1 day',
  'accepted'
);
insert into booking.bookings (
  id, listing_id, quote_id, shipper_org_id, carrier_org_id, payer_org_id,
  price_vnd, status, contract_snapshot, contract_sha256
)
values (
  '00000000-0000-0000-0000-00000000f203',
  '00000000-0000-0000-0000-00000000f201',
  '00000000-0000-0000-0000-00000000f202',
  '00000000-0000-0000-0000-00000000f0a1',
  '00000000-0000-0000-0000-00000000f0b1',
  '00000000-0000-0000-0000-00000000f0a1',
  2800000,
  'pending_confirm',
  '{"snapshot_version":1}'::jsonb,
  repeat('ab', 32)
);

set local role authenticated;
select set_config('request.jwt.claims', current_setting('test.shipper_claims'), true);
select api.cancel_booking('00000000-0000-0000-0000-00000000f203');
reset role;

select is(
  (select status from listing.listings where id = '00000000-0000-0000-0000-00000000f201'),
  'expired',
  'Hủy booking của đơn đã quá hạn thì đơn thành expired'
);

insert into listing.listings (
  id, shipper_org_id, pickup_point, pickup_province, dropoff_point, dropoff_province,
  pickup_window, cargo_type, weight_kg, vehicle_type, mode, status, expires_at
)
values (
  '00000000-0000-0000-0000-00000000f101',
  '00000000-0000-0000-0000-00000000f0a1',
  extensions.ST_SetSRID(extensions.ST_MakePoint(105.84, 21.02), 4326)::extensions.geography,
  '01',
  extensions.ST_SetSRID(extensions.ST_MakePoint(106.70, 10.77), 4326)::extensions.geography,
  '79',
  tstzrange(now() + interval '2 days', now() + interval '4 days', '[)'),
  'hàng khô',
  800,
  'box',
  'ftl',
  'booked',
  now() + interval '4 days'
);

insert into quote.quotes (
  id, listing_id, carrier_org_id, price_vnd, valid_until, status
)
values (
  '00000000-0000-0000-0000-00000000f102',
  '00000000-0000-0000-0000-00000000f101',
  '00000000-0000-0000-0000-00000000f0b1',
  3000000,
  now() - interval '1 hour',
  'accepted'
);

insert into booking.bookings (
  id, listing_id, quote_id, shipper_org_id, carrier_org_id, payer_org_id,
  price_vnd, status, contract_snapshot, contract_sha256, created_at
)
values (
  '00000000-0000-0000-0000-00000000f103',
  '00000000-0000-0000-0000-00000000f101',
  '00000000-0000-0000-0000-00000000f102',
  '00000000-0000-0000-0000-00000000f0a1',
  '00000000-0000-0000-0000-00000000f0b1',
  '00000000-0000-0000-0000-00000000f0a1',
  3000000,
  'pending_confirm',
  '{"snapshot_version":1}'::jsonb,
  repeat('ab', 32),
  now() - interval '25 hours'
);

insert into listing.listings (
  id, shipper_org_id, pickup_point, pickup_province, dropoff_point, dropoff_province,
  pickup_window, cargo_type, weight_kg, vehicle_type, mode, status, expires_at
)
values (
  '00000000-0000-0000-0000-00000000f111',
  '00000000-0000-0000-0000-00000000f0a1',
  extensions.ST_SetSRID(extensions.ST_MakePoint(105.84, 21.02), 4326)::extensions.geography,
  '01',
  extensions.ST_SetSRID(extensions.ST_MakePoint(106.70, 10.77), 4326)::extensions.geography,
  '79',
  tstzrange(now() + interval '2 days', now() + interval '4 days', '[)'),
  'hàng khô',
  900,
  'box',
  'ftl',
  'open',
  now() + interval '4 days'
);

insert into quote.quotes (
  id, listing_id, carrier_org_id, price_vnd, valid_until, status
)
values
  (
    '00000000-0000-0000-0000-00000000f112',
    '00000000-0000-0000-0000-00000000f111',
    '00000000-0000-0000-0000-00000000f0b1',
    3100000,
    now() - interval '1 hour',
    'submitted'
  ),
  (
    '00000000-0000-0000-0000-00000000f113',
    '00000000-0000-0000-0000-00000000f111',
    '00000000-0000-0000-0000-00000000f0c1',
    3200000,
    now() + interval '1 day',
    'submitted'
  );

select booking.run_hourly();

select is(
  (select status from quote.quotes where id = '00000000-0000-0000-0000-00000000f112'),
  'expired',
  'Job giờ làm báo giá submitted quá hạn thành expired'
);
select is(
  (select status from quote.quotes where id = '00000000-0000-0000-0000-00000000f113'),
  'submitted',
  'Báo giá còn hạn không bị job đụng'
);
select is(
  (select status from booking.bookings where id = '00000000-0000-0000-0000-00000000f103'),
  'cancelled',
  'Job giờ hủy pending_confirm quá 24 giờ'
);
select is(
  (select status from listing.listings where id = '00000000-0000-0000-0000-00000000f101'),
  'open',
  'Job giờ đưa đơn booked về open'
);

-- Hai phiên đồng thời. dblink chỉ có trong file test.
create extension if not exists dblink;

select set_config(
  'test.conn',
  format(
    'host=%s dbname=postgres user=postgres password=postgres',
    host(inet_server_addr())
  ),
  true
);

select dblink_exec(
  current_setting('test.conn'),
  $clean$
    delete from outbox.events
    where aggregate_id in (
      select id from booking.bookings
      where listing_id in (
        '00000000-0000-0000-0000-00000000aa11',
        '00000000-0000-0000-0000-00000000aa12',
        '00000000-0000-0000-0000-00000000aa13'
      )
      union
      select id from quote.quotes
      where listing_id in (
        '00000000-0000-0000-0000-00000000aa11',
        '00000000-0000-0000-0000-00000000aa12',
        '00000000-0000-0000-0000-00000000aa13'
      )
      union
      select id from listing.listings
      where id in (
        '00000000-0000-0000-0000-00000000aa11',
        '00000000-0000-0000-0000-00000000aa12',
        '00000000-0000-0000-0000-00000000aa13'
      )
    )
    or payload->>'listing_id' in (
      '00000000-0000-0000-0000-00000000aa11',
      '00000000-0000-0000-0000-00000000aa12',
      '00000000-0000-0000-0000-00000000aa13'
    );
    delete from booking.confirmation_codes
    where booking_id in (
      select id from booking.bookings
      where listing_id in (
        '00000000-0000-0000-0000-00000000aa11',
        '00000000-0000-0000-0000-00000000aa12',
        '00000000-0000-0000-0000-00000000aa13'
      )
    );
    delete from booking.bookings
    where listing_id in (
      '00000000-0000-0000-0000-00000000aa11',
      '00000000-0000-0000-0000-00000000aa12',
      '00000000-0000-0000-0000-00000000aa13'
    );
    delete from quote.quotes
    where id in (
      '00000000-0000-0000-0000-00000000aa21',
      '00000000-0000-0000-0000-00000000aa22',
      '00000000-0000-0000-0000-00000000aa23',
      '00000000-0000-0000-0000-00000000aa24'
    );
    delete from listing.listing_stops
    where listing_id in (
      '00000000-0000-0000-0000-00000000aa11',
      '00000000-0000-0000-0000-00000000aa12',
      '00000000-0000-0000-0000-00000000aa13'
    );
    delete from listing.listings
    where id in (
      '00000000-0000-0000-0000-00000000aa11',
      '00000000-0000-0000-0000-00000000aa12',
      '00000000-0000-0000-0000-00000000aa13'
    );
    delete from party.memberships
    where user_id in (
      '00000000-0000-0000-0000-00000000aa01',
      '00000000-0000-0000-0000-00000000aa02',
      '00000000-0000-0000-0000-00000000aa03',
      '00000000-0000-0000-0000-00000000aa04'
    );
    delete from party.organizations
    where id in (
      '00000000-0000-0000-0000-00000000aa05',
      '00000000-0000-0000-0000-00000000aa06',
      '00000000-0000-0000-0000-00000000aa07'
    );
    delete from auth.users
    where id in (
      '00000000-0000-0000-0000-00000000aa01',
      '00000000-0000-0000-0000-00000000aa02',
      '00000000-0000-0000-0000-00000000aa03',
      '00000000-0000-0000-0000-00000000aa04'
    );
    delete from pgmq.q_outbox;
  $clean$
);

select dblink_exec(
  current_setting('test.conn'),
  $setup$
    insert into auth.users (id, aud, role, email)
    values
      ('00000000-0000-0000-0000-00000000aa01', 'authenticated', 'authenticated', 'race-shipper-1@example.test'),
      ('00000000-0000-0000-0000-00000000aa02', 'authenticated', 'authenticated', 'race-shipper-2@example.test'),
      ('00000000-0000-0000-0000-00000000aa03', 'authenticated', 'authenticated', 'race-carrier-b@example.test'),
      ('00000000-0000-0000-0000-00000000aa04', 'authenticated', 'authenticated', 'race-carrier-c@example.test');
    insert into party.organizations (id, tax_code, name, roles)
    values
      ('00000000-0000-0000-0000-00000000aa05', '0199000001', 'Chủ hàng đua', array['shipper']),
      ('00000000-0000-0000-0000-00000000aa06', '0199000002', 'Nhà xe đua B', array['carrier']),
      ('00000000-0000-0000-0000-00000000aa07', '0199000003', 'Nhà xe đua C', array['carrier']);
    insert into party.memberships (user_id, organization_id, role)
    values
      ('00000000-0000-0000-0000-00000000aa01', '00000000-0000-0000-0000-00000000aa05', 'shipper_admin'),
      ('00000000-0000-0000-0000-00000000aa02', '00000000-0000-0000-0000-00000000aa05', 'shipper_admin'),
      ('00000000-0000-0000-0000-00000000aa03', '00000000-0000-0000-0000-00000000aa06', 'carrier_admin'),
      ('00000000-0000-0000-0000-00000000aa04', '00000000-0000-0000-0000-00000000aa07', 'carrier_admin');
    insert into listing.listings (
      id, shipper_org_id, pickup_point, pickup_province, dropoff_point, dropoff_province,
      pickup_window, cargo_type, weight_kg, vehicle_type, mode, status, expires_at
    )
    values
      (
        '00000000-0000-0000-0000-00000000aa11',
        '00000000-0000-0000-0000-00000000aa05',
        extensions.ST_SetSRID(extensions.ST_MakePoint(105.84, 21.02), 4326)::extensions.geography,
        '01',
        extensions.ST_SetSRID(extensions.ST_MakePoint(106.70, 10.77), 4326)::extensions.geography,
        '79',
        tstzrange(now() + interval '2 days', now() + interval '4 days', '[)'),
        'hàng khô', 1000, 'box', 'ftl', 'open', now() + interval '4 days'
      ),
      (
        '00000000-0000-0000-0000-00000000aa12',
        '00000000-0000-0000-0000-00000000aa05',
        extensions.ST_SetSRID(extensions.ST_MakePoint(105.84, 21.02), 4326)::extensions.geography,
        '01',
        extensions.ST_SetSRID(extensions.ST_MakePoint(106.70, 10.77), 4326)::extensions.geography,
        '79',
        tstzrange(now() + interval '2 days', now() + interval '4 days', '[)'),
        'hàng khô', 1100, 'box', 'ftl', 'booked', now() + interval '4 days'
      ),
      (
        '00000000-0000-0000-0000-00000000aa13',
        '00000000-0000-0000-0000-00000000aa05',
        extensions.ST_SetSRID(extensions.ST_MakePoint(105.84, 21.02), 4326)::extensions.geography,
        '01',
        extensions.ST_SetSRID(extensions.ST_MakePoint(106.70, 10.77), 4326)::extensions.geography,
        '79',
        tstzrange(now() + interval '2 days', now() + interval '4 days', '[)'),
        'hàng khô', 1200, 'box', 'ftl', 'booked', now() + interval '4 days'
      );
    insert into quote.quotes (
      id, listing_id, carrier_org_id, price_vnd, valid_until, status
    )
    values
      (
        '00000000-0000-0000-0000-00000000aa21',
        '00000000-0000-0000-0000-00000000aa11',
        '00000000-0000-0000-0000-00000000aa06',
        4100000, now() + interval '1 day', 'submitted'
      ),
      (
        '00000000-0000-0000-0000-00000000aa22',
        '00000000-0000-0000-0000-00000000aa11',
        '00000000-0000-0000-0000-00000000aa07',
        4200000, now() + interval '1 day', 'submitted'
      ),
      (
        '00000000-0000-0000-0000-00000000aa23',
        '00000000-0000-0000-0000-00000000aa12',
        '00000000-0000-0000-0000-00000000aa06',
        4300000, now() + interval '1 day', 'accepted'
      ),
      (
        '00000000-0000-0000-0000-00000000aa24',
        '00000000-0000-0000-0000-00000000aa13',
        '00000000-0000-0000-0000-00000000aa06',
        4400000, now() + interval '1 day', 'accepted'
      );
    insert into booking.bookings (
      id, listing_id, quote_id, shipper_org_id, carrier_org_id, payer_org_id,
      price_vnd, status, contract_snapshot, contract_sha256
    )
    values (
      '00000000-0000-0000-0000-00000000aa40',
      '00000000-0000-0000-0000-00000000aa12',
      '00000000-0000-0000-0000-00000000aa23',
      '00000000-0000-0000-0000-00000000aa05',
      '00000000-0000-0000-0000-00000000aa06',
      '00000000-0000-0000-0000-00000000aa05',
      4300000,
      'pending_confirm',
      '{"snapshot_version":1}'::jsonb,
      repeat('cd', 32)
    );
    insert into booking.bookings (
      id, listing_id, quote_id, shipper_org_id, carrier_org_id, payer_org_id,
      price_vnd, status, contract_snapshot, contract_sha256
    )
    values (
      '00000000-0000-0000-0000-00000000aa50',
      '00000000-0000-0000-0000-00000000aa13',
      '00000000-0000-0000-0000-00000000aa24',
      '00000000-0000-0000-0000-00000000aa05',
      '00000000-0000-0000-0000-00000000aa06',
      '00000000-0000-0000-0000-00000000aa05',
      4400000,
      'pending_confirm',
      '{"snapshot_version":1}'::jsonb,
      repeat('ef', 32)
    );
    insert into booking.confirmation_codes (booking_id, side)
    values
      ('00000000-0000-0000-0000-00000000aa40', 'shipper'),
      ('00000000-0000-0000-0000-00000000aa40', 'carrier'),
      ('00000000-0000-0000-0000-00000000aa50', 'shipper'),
      ('00000000-0000-0000-0000-00000000aa50', 'carrier');
  $setup$
);

insert into otp_seen(side, booking_id, code)
select 'shipper', '00000000-0000-0000-0000-00000000aa40'::uuid, code
from dblink(
  current_setting('test.conn'),
  $$select booking.issue_otp('00000000-0000-0000-0000-00000000aa40'::uuid, 'shipper')$$
) as t(code text);

insert into otp_seen(side, booking_id, code)
select 'carrier', '00000000-0000-0000-0000-00000000aa40'::uuid, code
from dblink(
  current_setting('test.conn'),
  $$select booking.issue_otp('00000000-0000-0000-0000-00000000aa40'::uuid, 'carrier')$$
) as t(code text);

insert into otp_seen(side, booking_id, code)
select 'shipper', '00000000-0000-0000-0000-00000000aa50'::uuid, code
from dblink(
  current_setting('test.conn'),
  $$select booking.issue_otp('00000000-0000-0000-0000-00000000aa50'::uuid, 'shipper')$$
) as t(code text);

select dblink_connect('race_a', current_setting('test.conn'));
select dblink_connect('race_b', current_setting('test.conn'));

select dblink_send_query(
  'race_a',
  format(
    $q$
      with cfg as (
        select set_config('request.jwt.claims', %L, true) as ready
      )
      select api.accept_quote('00000000-0000-0000-0000-00000000aa21'::uuid)::text
      from cfg
    $q$,
    json_build_object(
      'sub', '00000000-0000-0000-0000-00000000aa01',
      'role', 'authenticated',
      'org_ids', json_build_array('00000000-0000-0000-0000-00000000aa05'),
      'org_roles', json_build_object(
        '00000000-0000-0000-0000-00000000aa05', json_build_array('shipper_admin')
      )
    )::text
  )
);

select dblink_send_query(
  'race_b',
  format(
    $q$
      with cfg as (
        select set_config('request.jwt.claims', %L, true) as ready
      )
      select api.accept_quote('00000000-0000-0000-0000-00000000aa22'::uuid)::text
      from cfg
    $q$,
    json_build_object(
      'sub', '00000000-0000-0000-0000-00000000aa02',
      'role', 'authenticated',
      'org_ids', json_build_array('00000000-0000-0000-0000-00000000aa05'),
      'org_roles', json_build_object(
        '00000000-0000-0000-0000-00000000aa05', json_build_array('shipper_admin')
      )
    )::text
  )
);

do $do$
declare
  v_row text;
  v_state text;
  v_msg text;
begin
  begin
    select x into v_row from dblink_get_result('race_a') as t(x text);
    insert into race_result values ('accept_a', true, null, null);
  exception when others then
    get stacked diagnostics v_state = returned_sqlstate, v_msg = message_text;
    insert into race_result values ('accept_a', false, v_state, v_msg);
  end;
  begin
    select x into v_row from dblink_get_result('race_b') as t(x text);
    insert into race_result values ('accept_b', true, null, null);
  exception when others then
    get stacked diagnostics v_state = returned_sqlstate, v_msg = message_text;
    insert into race_result values ('accept_b', false, v_state, v_msg);
  end;
end
$do$;

select dblink_disconnect('race_a');
select dblink_disconnect('race_b');

select is(
  (select count(*)::int from race_result where slot like 'accept_%' and ok),
  1,
  'Hai chủ hàng chấp nhận cùng lúc chỉ một lần thành công'
);
select is(
  (select count(*)::int from booking.bookings where listing_id = '00000000-0000-0000-0000-00000000aa11'),
  1,
  'Đơn đua chỉ có một booking'
);
select is(
  (select sqlstate from race_result where slot like 'accept_%' and not ok),
  'P0001',
  'Phiên chấp nhận thua trả P0001'
);

select dblink_connect('race_c', current_setting('test.conn'));
select dblink_connect('race_d', current_setting('test.conn'));

select dblink_send_query(
  'race_c',
  format(
    $q$
      with cfg as (
        select set_config('request.jwt.claims', %L, true) as ready
      )
      select api.confirm_booking(
        '00000000-0000-0000-0000-00000000aa40'::uuid,
        %L
      )::text
      from cfg
    $q$,
    json_build_object(
      'sub', '00000000-0000-0000-0000-00000000aa01',
      'role', 'authenticated',
      'org_ids', json_build_array('00000000-0000-0000-0000-00000000aa05'),
      'org_roles', json_build_object(
        '00000000-0000-0000-0000-00000000aa05', json_build_array('shipper_admin')
      )
    )::text,
    (select code from otp_seen where booking_id = '00000000-0000-0000-0000-00000000aa40' and side = 'shipper')
  )
);

select dblink_send_query(
  'race_d',
  format(
    $q$
      with cfg as (
        select set_config('request.jwt.claims', %L, true) as ready
      )
      select api.confirm_booking(
        '00000000-0000-0000-0000-00000000aa40'::uuid,
        %L
      )::text
      from cfg
    $q$,
    json_build_object(
      'sub', '00000000-0000-0000-0000-00000000aa03',
      'role', 'authenticated',
      'org_ids', json_build_array('00000000-0000-0000-0000-00000000aa06'),
      'org_roles', json_build_object(
        '00000000-0000-0000-0000-00000000aa06', json_build_array('carrier_admin')
      )
    )::text,
    (select code from otp_seen where booking_id = '00000000-0000-0000-0000-00000000aa40' and side = 'carrier')
  )
);

do $do$
declare
  v_row text;
  v_state text;
  v_msg text;
begin
  begin
    select x into v_row from dblink_get_result('race_c') as t(x text);
    insert into race_result values ('confirm_c', true, null, null);
  exception when others then
    get stacked diagnostics v_state = returned_sqlstate, v_msg = message_text;
    insert into race_result values ('confirm_c', false, v_state, v_msg);
  end;
  begin
    select x into v_row from dblink_get_result('race_d') as t(x text);
    insert into race_result values ('confirm_d', true, null, null);
  exception when others then
    get stacked diagnostics v_state = returned_sqlstate, v_msg = message_text;
    insert into race_result values ('confirm_d', false, v_state, v_msg);
  end;
end
$do$;

select dblink_disconnect('race_c');
select dblink_disconnect('race_d');

select is(
  (select count(*)::int from race_result where slot like 'confirm_%' and ok),
  2,
  'Hai bên xác nhận đồng thời đều xong'
);
select is(
  (
    select count(*)::int
    from outbox.events
    where type = 'booking.confirmed'
      and aggregate_id = '00000000-0000-0000-0000-00000000aa40'
  ),
  1,
  'Hai bên xác nhận đồng thời chỉ một booking.confirmed'
);

select dblink_exec(current_setting('test.conn'), $clean$
  delete from outbox.events
  where aggregate_id in (
    select id from booking.bookings
    where listing_id in (
      '00000000-0000-0000-0000-00000000aa11',
      '00000000-0000-0000-0000-00000000aa12',
      '00000000-0000-0000-0000-00000000aa13'
    )
    union
    select id from quote.quotes
    where listing_id in (
      '00000000-0000-0000-0000-00000000aa11',
      '00000000-0000-0000-0000-00000000aa12',
      '00000000-0000-0000-0000-00000000aa13'
    )
    union
    select id from listing.listings
    where id in (
      '00000000-0000-0000-0000-00000000aa11',
      '00000000-0000-0000-0000-00000000aa12',
      '00000000-0000-0000-0000-00000000aa13'
    )
  )
  or payload->>'listing_id' in (
    '00000000-0000-0000-0000-00000000aa11',
    '00000000-0000-0000-0000-00000000aa12',
    '00000000-0000-0000-0000-00000000aa13'
  );
  delete from booking.confirmation_codes
  where booking_id in (
    select id from booking.bookings
    where listing_id in (
      '00000000-0000-0000-0000-00000000aa11',
      '00000000-0000-0000-0000-00000000aa12',
      '00000000-0000-0000-0000-00000000aa13'
    )
  );
  delete from booking.bookings
  where listing_id in (
    '00000000-0000-0000-0000-00000000aa11',
    '00000000-0000-0000-0000-00000000aa12',
    '00000000-0000-0000-0000-00000000aa13'
  );
  delete from quote.quotes
  where listing_id in (
    '00000000-0000-0000-0000-00000000aa11',
    '00000000-0000-0000-0000-00000000aa12',
    '00000000-0000-0000-0000-00000000aa13'
  );
  delete from listing.listing_stops
  where listing_id in (
    '00000000-0000-0000-0000-00000000aa11',
    '00000000-0000-0000-0000-00000000aa12',
    '00000000-0000-0000-0000-00000000aa13'
  );
  delete from listing.listings
  where id in (
    '00000000-0000-0000-0000-00000000aa11',
    '00000000-0000-0000-0000-00000000aa12',
    '00000000-0000-0000-0000-00000000aa13'
  );
  delete from party.memberships
  where user_id in (
    '00000000-0000-0000-0000-00000000aa01',
    '00000000-0000-0000-0000-00000000aa02',
    '00000000-0000-0000-0000-00000000aa03',
    '00000000-0000-0000-0000-00000000aa04'
  );
  delete from party.organizations
  where id in (
    '00000000-0000-0000-0000-00000000aa05',
    '00000000-0000-0000-0000-00000000aa06',
    '00000000-0000-0000-0000-00000000aa07'
  );
  delete from auth.users
  where id in (
    '00000000-0000-0000-0000-00000000aa01',
    '00000000-0000-0000-0000-00000000aa02',
    '00000000-0000-0000-0000-00000000aa03',
    '00000000-0000-0000-0000-00000000aa04'
  );
  delete from pgmq.q_outbox;
$clean$);

select * from finish();
rollback;
