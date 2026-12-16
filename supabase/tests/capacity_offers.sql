begin;
select plan(6);

insert into auth.users (id, aud, role, email)
values
  ('00000000-0000-0000-0000-0000000000a0', 'authenticated', 'authenticated', 'offer-a@example.test'),
  ('00000000-0000-0000-0000-0000000000b0', 'authenticated', 'authenticated', 'offer-b@example.test');

insert into party.organizations (id, tax_code, name, roles)
values
  ('00000000-0000-0000-0000-0000000000a1', '0100000301', 'Chủ hàng A', array['shipper']),
  ('00000000-0000-0000-0000-0000000000b1', '0100000302', 'Nhà xe B', array['carrier']);

insert into party.memberships (user_id, organization_id, role)
values
  ('00000000-0000-0000-0000-0000000000a0', '00000000-0000-0000-0000-0000000000a1', 'shipper_admin'),
  ('00000000-0000-0000-0000-0000000000b0', '00000000-0000-0000-0000-0000000000b1', 'dispatcher');

insert into party.vehicles (id, organization_id, plate_no, vehicle_type, capacity_kg, docs_valid_until)
values
  ('00000000-0000-0000-0000-0000000000b2', '00000000-0000-0000-0000-0000000000b1', '51B-20001', 'box', 8000, current_date + 10),
  ('00000000-0000-0000-0000-0000000000b3', '00000000-0000-0000-0000-0000000000b1', '51B-20002', 'box', 8000, current_date - 1);

set local role authenticated;
select set_config('request.jwt.claims', json_build_object(
  'sub', '00000000-0000-0000-0000-0000000000b0',
  'role', 'authenticated',
  'org_ids', json_build_array('00000000-0000-0000-0000-0000000000b1'),
  'org_roles', json_build_object(
    '00000000-0000-0000-0000-0000000000b1', json_build_array('dispatcher')
  )
)::text, true);

select is(
  (api.create_offer(jsonb_build_object(
     'carrier_org_id', '00000000-0000-0000-0000-0000000000b1',
     'vehicle_id', '00000000-0000-0000-0000-0000000000b2',
     'lng', 105.8417,
     'lat', 21.0245,
     'available_province', 'Hà Nội',
     'heading_province', '79'
   ))).status,
  'open',
  'Dispatcher đăng được xe trống'
);

reset role;
select is(
  (select count(*)::int from outbox.events where type = 'offer.published'),
  1,
  'Đăng xe trống ghi sự kiện offer.published'
);
set local role authenticated;
select set_config('request.jwt.claims', json_build_object(
  'sub', '00000000-0000-0000-0000-0000000000b0',
  'role', 'authenticated',
  'org_ids', json_build_array('00000000-0000-0000-0000-0000000000b1'),
  'org_roles', json_build_object(
    '00000000-0000-0000-0000-0000000000b1', json_build_array('dispatcher')
  )
)::text, true);

select throws_ok(
  $$ select api.create_offer(jsonb_build_object(
       'carrier_org_id', '00000000-0000-0000-0000-0000000000b1',
       'vehicle_id', '00000000-0000-0000-0000-0000000000b3',
       'lng', 105.8417,
       'lat', 21.0245,
       'available_province', '01',
       'status', 'open'
     )) $$,
  'P0001',
  'vehicle_docs_expired',
  'Xe hết hạn giấy tờ bị từ chối'
);

select throws_ok(
  $$ select api.create_offer(jsonb_build_object(
       'carrier_org_id', '00000000-0000-0000-0000-0000000000b1',
       'vehicle_id', '00000000-0000-0000-0000-0000000000b2',
       'lng', 105.8417,
       'lat', 21.0245,
       'available_province', '01',
       'status', 'matched'
     )) $$,
  'P0001',
  null,
  'Không tạo offer ở trạng thái khác open'
);

select set_config('request.jwt.claims', json_build_object(
  'sub', '00000000-0000-0000-0000-0000000000a0',
  'role', 'authenticated',
  'org_ids', json_build_array('00000000-0000-0000-0000-0000000000a1'),
  'org_roles', json_build_object(
    '00000000-0000-0000-0000-0000000000a1', json_build_array('shipper_admin')
  )
)::text, true);

select throws_ok(
  $$ select api.create_offer(jsonb_build_object(
       'carrier_org_id', '00000000-0000-0000-0000-0000000000b1',
       'vehicle_id', '00000000-0000-0000-0000-0000000000b2',
       'lng', 105.8417,
       'lat', 21.0245,
       'available_province', '01'
     )) $$,
  '42501',
  null,
  'Chủ hàng không đăng xe trống'
);

select is_empty(
  $$ select 1 from capacity.offers $$,
  'Chủ hàng không đọc thẳng xe trống của nhà xe'
);

select * from finish();
rollback;
