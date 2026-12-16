begin;
select plan(20);

insert into auth.users (id, aud, role, email)
values
  ('00000000-0000-0000-0000-0000000000a0', 'authenticated', 'authenticated', 'search-a@example.test'),
  ('00000000-0000-0000-0000-0000000000b0', 'authenticated', 'authenticated', 'search-b@example.test'),
  ('00000000-0000-0000-0000-0000000000c0', 'authenticated', 'authenticated', 'search-c@example.test');

insert into party.organizations (id, tax_code, name, roles)
values
  ('00000000-0000-0000-0000-0000000000a1', '0100000401', 'Chủ hàng A', array['shipper']),
  ('00000000-0000-0000-0000-0000000000b1', '0100000402', 'Nhà xe B', array['carrier']);

insert into party.organization_contacts (organization_id, contact_name, phone, email)
values ('00000000-0000-0000-0000-0000000000a1', 'Nguyễn A', '0901111222', 'a@example.test');

insert into party.memberships (user_id, organization_id, role)
values
  ('00000000-0000-0000-0000-0000000000a0', '00000000-0000-0000-0000-0000000000a1', 'shipper_admin'),
  ('00000000-0000-0000-0000-0000000000b0', '00000000-0000-0000-0000-0000000000b1', 'carrier_admin'),
  ('00000000-0000-0000-0000-0000000000c0', '00000000-0000-0000-0000-0000000000a1', 'finance');

insert into party.vehicles (id, organization_id, plate_no, vehicle_type, capacity_kg, docs_valid_until)
values (
  '00000000-0000-0000-0000-0000000000b2',
  '00000000-0000-0000-0000-0000000000b1',
  '51C-30001',
  'box',
  10000,
  current_date + 30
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

select lives_ok(
  $$ select api.create_listing(jsonb_build_object(
    'shipper_org_id', '00000000-0000-0000-0000-0000000000a1',
    'pickup_window', tstzrange(now() + interval '1 day', now() + interval '3 days', '[)')::text,
    'cargo_type', 'hàng khô',
    'weight_kg', 1500,
    'vehicle_type', 'box',
    'mode', 'ftl',
    'stops', jsonb_build_array(
      jsonb_build_object('lng', 105.8417, 'lat', 21.0245, 'province', '01', 'commune', 'Phường Hoàn Kiếm'),
      jsonb_build_object('lng', 106.7023, 'lat', 10.7791, 'province', '79', 'commune', 'Phường Bến Nghé')
    )
  )) $$,
  'Tạo đơn gần Hà Nội - TP.HCM'
);

select lives_ok(
  $$ select api.create_listing(jsonb_build_object(
  'shipper_org_id', '00000000-0000-0000-0000-0000000000a1',
  'pickup_window', tstzrange(now() + interval '1 day', now() + interval '3 days', '[)')::text,
  'cargo_type', 'hàng xa',
  'weight_kg', 1500,
  'vehicle_type', 'box',
  'mode', 'ftl',
  'stops', jsonb_build_array(
    jsonb_build_object('lng', 103.02, 'lat', 22.40, 'province', '12', 'commune', 'Xã Đoàn Kết'),
    jsonb_build_object('lng', 103.10, 'lat', 22.45, 'province', '12', 'commune', 'Xã San Thàng')
  )
)) $$,
  'Tạo đơn ngoài bán kính'
);

select is(
  (select count(*)::int from (
     select api.publish_listing(id)
     from listing.listings
     where shipper_org_id = '00000000-0000-0000-0000-0000000000a1'
   ) as published),
  2,
  'Mở cả hai đơn'
);

select set_config('request.jwt.claims', json_build_object(
  'sub', '00000000-0000-0000-0000-0000000000b0',
  'role', 'authenticated',
  'org_ids', json_build_array('00000000-0000-0000-0000-0000000000b1'),
  'org_roles', json_build_object(
    '00000000-0000-0000-0000-0000000000b1', json_build_array('carrier_admin')
  )
)::text, true);

select lives_ok(
  $$ select api.create_offer(jsonb_build_object(
       'carrier_org_id', '00000000-0000-0000-0000-0000000000b1',
       'vehicle_id', '00000000-0000-0000-0000-0000000000b2',
       'lng', 105.8511,
       'lat', 21.0311,
       'available_province', '01',
       'heading_province', '79'
     )) $$,
  'Đăng xe hướng TP.HCM'
);

select lives_ok(
  $$ select api.create_offer(jsonb_build_object(
       'carrier_org_id', '00000000-0000-0000-0000-0000000000b1',
       'vehicle_id', '00000000-0000-0000-0000-0000000000b2',
       'lng', 105.8600,
       'lat', 21.0400,
       'available_province', '01',
       'heading_province', '01'
     )) $$,
  'Đăng xe hướng Hà Nội'
);

select is(
  (select count(*)::int from api.search_listings(jsonb_build_object(
     'pickup', jsonb_build_object('lng', 105.85, 'lat', 21.03),
     'dropoff', jsonb_build_object('lng', 106.70, 'lat', 10.78)
   ))),
  1,
  'Nhà xe chỉ thấy đơn trong bán kính mặc định'
);

select is(
  extensions.ST_Equals(
    (
      select hit.pickup_snapped::extensions.geometry
      from api.search_listings(jsonb_build_object(
        'pickup', jsonb_build_object('lng', 105.85, 'lat', 21.03),
        'dropoff', jsonb_build_object('lng', 106.70, 'lat', 10.78)
      )) as hit
    ),
    extensions.ST_SetSRID(extensions.ST_MakePoint(105.8417, 21.0245), 4326)
  ),
  false,
  'Tọa độ tìm đơn đã làm tròn, khác tọa độ gốc'
);

select is_empty(
  $$ select 1
     from api.search_listings(jsonb_build_object(
       'pickup', jsonb_build_object('lng', 105.85, 'lat', 21.03),
       'dropoff', jsonb_build_object('lng', 106.70, 'lat', 10.78)
     )) as hit
     cross join lateral jsonb_object_keys(to_jsonb(hit)) as key
     where key in ('phone', 'email', 'contact_name', 'address_detail', 'commune') $$,
  'Kết quả tìm đơn không có cột liên hệ'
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
  $$ select * from api.search_listings(jsonb_build_object(
       'pickup', jsonb_build_object('lng', 105.85, 'lat', 21.03),
       'dropoff', jsonb_build_object('lng', 106.70, 'lat', 10.78)
     )) $$,
  '42501',
  null,
  'Chủ hàng không tìm đơn'
);

select is(
  (
    select (match_reasons @> array['heading_match'])
    from api.search_offers(jsonb_build_object(
      'pickup', jsonb_build_object('lng', 105.85, 'lat', 21.03),
      'dropoff', jsonb_build_object('lng', 106.7009, 'lat', 10.7769)
    ))
    order by cardinality(match_reasons) desc
    limit 1
  ),
  true,
  'Xe hướng đúng tỉnh điểm B được xếp trước và có heading_match'
);

select is(
  (select count(*)::int from api.search_offers(jsonb_build_object(
     'pickup', jsonb_build_object('lng', 105.85, 'lat', 21.03),
     'dropoff', jsonb_build_object('lng', 106.7009, 'lat', 10.7769)
   ))),
  2,
  'Xe hướng khác hoặc null vẫn được trả về'
);

select is(
  extensions.ST_Equals(
    (
      select hit.pickup_snapped::extensions.geometry
      from api.search_offers(jsonb_build_object(
        'pickup', jsonb_build_object('lng', 105.85, 'lat', 21.03),
        'dropoff', jsonb_build_object('lng', 106.7009, 'lat', 10.7769)
      )) as hit
      order by cardinality(hit.match_reasons) desc
      limit 1
    ),
    extensions.ST_SetSRID(extensions.ST_MakePoint(105.8511, 21.0311), 4326)
  ),
  false,
  'Tọa độ tìm xe đã làm tròn, khác tọa độ gốc'
);

select is(
  (select count from api.map_listing_clusters(
     jsonb_build_object('west', 105.5, 'south', 20.7, 'east', 106.2, 'north', 21.4),
     6,
     '{}'::jsonb
   ) where province = '01'),
  1,
  'Cụm bản đồ đếm đơn đang mở theo tỉnh trong bbox'
);

select throws_ok(
  $$ select * from api.map_listing_clusters(
       jsonb_build_object('west', 90, 'south', 0, 'east', 130, 'north', 30),
       4,
       '{}'::jsonb
     ) $$,
  'P0001',
  null,
  'Bbox lớn hơn lãnh thổ Việt Nam mở rộng bị từ chối'
);

select set_config('request.jwt.claims', json_build_object(
  'sub', '00000000-0000-0000-0000-0000000000c0',
  'role', 'authenticated',
  'org_ids', json_build_array('00000000-0000-0000-0000-0000000000a1'),
  'org_roles', json_build_object(
    '00000000-0000-0000-0000-0000000000a1', json_build_array('finance')
  )
)::text, true);

select lives_ok(
  $$ select * from api.search_listings(jsonb_build_object(
       'pickup', jsonb_build_object('lng', 105.85, 'lat', 21.03),
       'dropoff', jsonb_build_object('lng', 106.70, 'lat', 10.78)
     )) $$,
  'Ops tìm được đơn'
);

select lives_ok(
  $$ select * from api.search_offers(jsonb_build_object(
       'pickup', jsonb_build_object('lng', 105.85, 'lat', 21.03),
       'dropoff', jsonb_build_object('lng', 106.7009, 'lat', 10.7769)
     )) $$,
  'Ops tìm được xe trống'
);

select set_config('request.jwt.claims', json_build_object(
  'sub', '00000000-0000-0000-0000-0000000000a0',
  'role', 'authenticated',
  'org_ids', json_build_array('00000000-0000-0000-0000-0000000000a1'),
  'org_roles', json_build_object(
    '00000000-0000-0000-0000-0000000000a1', json_build_array('shipper_admin')
  )
)::text, true);

select lives_ok(
  $$ select api.create_listing(jsonb_build_object(
       'shipper_org_id', '00000000-0000-0000-0000-0000000000a1',
       'pickup_window', tstzrange(now() + interval '1 day', now() + interval '2 days', '[)')::text,
       'cargo_type', 'trang-a',
       'weight_kg', 800,
       'vehicle_type', 'box',
       'mode', 'ftl',
       'stops', jsonb_build_array(
         jsonb_build_object('lng', 107.0511, 'lat', 20.9122, 'province', '22', 'commune', 'Phường Bãi Cháy'),
         jsonb_build_object('lng', 107.0800, 'lat', 20.9500, 'province', '22', 'commune', 'Phường Hồng Gai')
       )
     )) $$,
  'Tạo đơn trang A'
);

select lives_ok(
  $$ select api.create_listing(jsonb_build_object(
       'shipper_org_id', '00000000-0000-0000-0000-0000000000a1',
       'pickup_window', tstzrange(now() + interval '1 day', now() + interval '2 days', '[)')::text,
       'cargo_type', 'trang-b',
       'weight_kg', 800,
       'vehicle_type', 'box',
       'mode', 'ftl',
       'stops', jsonb_build_array(
         jsonb_build_object('lng', 107.0511, 'lat', 20.9122, 'province', '22', 'commune', 'Phường Bãi Cháy'),
         jsonb_build_object('lng', 107.0800, 'lat', 20.9500, 'province', '22', 'commune', 'Phường Hồng Gai')
       )
     )) $$,
  'Tạo đơn trang B'
);

reset role;
update listing.listings
   set created_at = timestamptz '2026-06-01 00:00+00',
       status = 'open'
 where cargo_type in ('trang-a', 'trang-b');
select set_config(
  'test.page_lo',
  (select id::text from listing.listings where cargo_type in ('trang-a', 'trang-b') order by id limit 1),
  true
);
select set_config(
  'test.page_hi',
  (select id::text from listing.listings where cargo_type in ('trang-a', 'trang-b') order by id desc limit 1),
  true
);

set local role authenticated;
select set_config('request.jwt.claims', json_build_object(
  'sub', '00000000-0000-0000-0000-0000000000b0',
  'role', 'authenticated',
  'org_ids', json_build_array('00000000-0000-0000-0000-0000000000b1'),
  'org_roles', json_build_object(
    '00000000-0000-0000-0000-0000000000b1', json_build_array('carrier_admin')
  )
)::text, true);

select is(
  (
    select hit.id
    from api.search_listings(jsonb_build_object(
      'pickup', jsonb_build_object('lng', 107.0511, 'lat', 20.9122),
      'dropoff', jsonb_build_object('lng', 107.0800, 'lat', 20.9500),
      'limit', 1,
      'offset', 0
    )) as hit
  ),
  current_setting('test.page_lo')::uuid,
  'Trang đầu khi cùng created_at lấy id nhỏ hơn'
);

select is(
  (
    select hit.id
    from api.search_listings(jsonb_build_object(
      'pickup', jsonb_build_object('lng', 107.0511, 'lat', 20.9122),
      'dropoff', jsonb_build_object('lng', 107.0800, 'lat', 20.9500),
      'limit', 1,
      'offset', 1
    )) as hit
  ),
  current_setting('test.page_hi')::uuid,
  'Trang sau không lặp và không mất đơn cùng thời điểm'
);

select * from finish();
rollback;
