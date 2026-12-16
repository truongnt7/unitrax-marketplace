begin;
select plan(12);

insert into auth.users (id, aud, role, email)
values
  ('00000000-0000-0000-0000-0000000000a0', 'authenticated', 'authenticated', 'listing-a@example.test'),
  ('00000000-0000-0000-0000-0000000000b0', 'authenticated', 'authenticated', 'listing-b@example.test');

insert into party.organizations (id, tax_code, name, roles)
values
  ('00000000-0000-0000-0000-0000000000a1', '0100000101', 'Chủ hàng A', array['shipper']),
  ('00000000-0000-0000-0000-0000000000b1', '0100000102', 'Nhà xe B', array['carrier']);

insert into party.memberships (user_id, organization_id, role)
values
  ('00000000-0000-0000-0000-0000000000a0', '00000000-0000-0000-0000-0000000000a1', 'shipper_admin'),
  ('00000000-0000-0000-0000-0000000000b0', '00000000-0000-0000-0000-0000000000b1', 'carrier_admin');

set local role authenticated;
select set_config('request.jwt.claims', json_build_object(
  'sub', '00000000-0000-0000-0000-0000000000a0',
  'role', 'authenticated',
  'org_ids', json_build_array('00000000-0000-0000-0000-0000000000a1'),
  'org_roles', json_build_object(
    '00000000-0000-0000-0000-0000000000a1', json_build_array('shipper_admin')
  )
)::text, true);

select throws_ok(
  $$ select api.create_listing(jsonb_build_object(
       'shipper_org_id', '00000000-0000-0000-0000-0000000000a1',
       'pickup_window', tstzrange(now() + interval '1 day', now() + interval '2 days', '[)')::text,
       'cargo_type', 'hàng khô',
       'weight_kg', 0,
       'vehicle_type', 'box',
       'mode', 'ftl',
       'stops', jsonb_build_array(
         jsonb_build_object('lng', 105.8417, 'lat', 21.0245, 'province', '01', 'commune', 'Phường Hoàn Kiếm'),
         jsonb_build_object('lng', 106.7023, 'lat', 10.7791, 'province', '79', 'commune', 'Phường Bến Nghé')
       )
     )) $$,
  'P0001',
  null,
  'weight_kg phải lớn hơn 0'
);

select throws_ok(
  $$ select api.create_listing(jsonb_build_object(
       'shipper_org_id', '00000000-0000-0000-0000-0000000000a1',
       'pickup_window', tstzrange(now() - interval '2 days', now() - interval '1 day', '[)')::text,
       'cargo_type', 'hàng khô',
       'weight_kg', 1000,
       'vehicle_type', 'box',
       'mode', 'ftl',
       'stops', jsonb_build_array(
         jsonb_build_object('lng', 105.8417, 'lat', 21.0245, 'province', '01', 'commune', 'Phường Hoàn Kiếm'),
         jsonb_build_object('lng', 106.7023, 'lat', 10.7791, 'province', '79', 'commune', 'Phường Bến Nghé')
       )
     )) $$,
  'P0001',
  null,
  'Cửa sổ lấy hàng đã qua bị từ chối'
);

select throws_ok(
  $$ select api.create_listing(jsonb_build_object(
       'shipper_org_id', '00000000-0000-0000-0000-0000000000a1',
       'pickup_window', tstzrange(now() + interval '1 day', now() + interval '2 days', '[)')::text,
       'cargo_type', 'hàng lạnh',
       'weight_kg', 1000,
       'requires_temp', true,
       'temp_min_c', 5,
       'temp_max_c', -5,
       'vehicle_type', 'reefer',
       'mode', 'ftl',
       'stops', jsonb_build_array(
         jsonb_build_object('lng', 105.8417, 'lat', 21.0245, 'province', 'Hà Nội', 'commune', 'Phường Hoàn Kiếm'),
         jsonb_build_object('lng', 106.7023, 'lat', 10.7791, 'province', '79', 'commune', 'Phường Bến Nghé')
       )
     )) $$,
  'P0001',
  null,
  'Nhiệt độ min lớn hơn max bị từ chối'
);

select is(
  (api.create_listing(jsonb_build_object(
     'shipper_org_id', '00000000-0000-0000-0000-0000000000a1',
     'pickup_window', tstzrange(now() + interval '1 day', now() + interval '2 days', '[)')::text,
     'cargo_type', 'hàng khô',
     'weight_kg', 1200,
     'vehicle_type', 'box',
     'mode', 'ftl',
     'stops', jsonb_build_array(
       jsonb_build_object('lng', 105.8417, 'lat', 21.0245, 'province', '01', 'commune', 'Phường Hoàn Kiếm'),
       jsonb_build_object('lng', 106.7023, 'lat', 10.7791, 'province', '79', 'commune', 'Phường Bến Nghé')
     )
   ))).pickup_province,
  '01',
  'create_listing gán tỉnh điểm lấy từ stop seq 1'
);

select is(
  (select dropoff_province from listing.listings where shipper_org_id = '00000000-0000-0000-0000-0000000000a1'),
  '79',
  'create_listing gán tỉnh điểm giao từ stop cuối'
);

select is(
  (select status from api.publish_listing(
     (select id from listing.listings where shipper_org_id = '00000000-0000-0000-0000-0000000000a1')
   )),
  'open',
  'Chủ hàng mở đơn draft'
);

reset role;
select is(
  (select count(*)::int from outbox.events where type = 'listing.published'),
  1,
  'Mở đơn ghi sự kiện listing.published'
);
set local role authenticated;
select set_config('request.jwt.claims', json_build_object(
  'sub', '00000000-0000-0000-0000-0000000000a0',
  'role', 'authenticated',
  'org_ids', json_build_array('00000000-0000-0000-0000-0000000000a1'),
  'org_roles', json_build_object(
    '00000000-0000-0000-0000-0000000000a1', json_build_array('shipper_admin')
  )
)::text, true);

select is(
  (select commune from listing.listing_stops where seq = 1),
  'Phường Hoàn Kiếm',
  'Chủ hàng đọc được xã của điểm dừng mình'
);

select throws_ok(
  $$ select api.publish_listing(
       (select id from listing.listings where shipper_org_id = '00000000-0000-0000-0000-0000000000a1')
     ) $$,
  'P0001',
  null,
  'Mở đơn đã open bị từ chối'
);

select throws_ok(
  $$ select api.publish_listing('00000000-0000-0000-0000-000000000099') $$,
  'P0002',
  null,
  'Đơn không tồn tại'
);

select set_config('request.jwt.claims', json_build_object(
  'sub', '00000000-0000-0000-0000-0000000000b0',
  'role', 'authenticated',
  'org_ids', json_build_array('00000000-0000-0000-0000-0000000000b1'),
  'org_roles', json_build_object(
    '00000000-0000-0000-0000-0000000000b1', json_build_array('carrier_admin')
  )
)::text, true);

select is_empty(
  $$ select 1 from listing.listing_stops $$,
  'Nhà xe không đọc được xã của điểm dừng khi chưa có booking'
);

select throws_ok(
  $$ select api.create_listing(jsonb_build_object(
       'shipper_org_id', '00000000-0000-0000-0000-0000000000a1',
       'pickup_window', tstzrange(now() + interval '1 day', now() + interval '2 days', '[)')::text,
       'cargo_type', 'hàng khô',
       'weight_kg', 1000,
       'vehicle_type', 'box',
       'mode', 'ftl',
       'stops', jsonb_build_array(
         jsonb_build_object('lng', 105.8417, 'lat', 21.0245, 'province', '01', 'commune', 'Phường Hoàn Kiếm'),
         jsonb_build_object('lng', 106.7023, 'lat', 10.7791, 'province', '79', 'commune', 'Phường Bến Nghé')
       )
     )) $$,
  '42501',
  null,
  'Nhà xe không tạo đơn cho chủ hàng'
);

select * from finish();
rollback;
