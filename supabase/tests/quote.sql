begin;
select plan(21);

create temp table quote_hold (id uuid);
create temp table id_hold (key text primary key, id uuid);
grant all on quote_hold, id_hold to public;

insert into auth.users (id, aud, role, email)
values
  ('00000000-0000-0000-0000-00000000a010', 'authenticated', 'authenticated', 'quote-shipper@example.test'),
  ('00000000-0000-0000-0000-00000000b010', 'authenticated', 'authenticated', 'quote-carrier-b@example.test'),
  ('00000000-0000-0000-0000-00000000c010', 'authenticated', 'authenticated', 'quote-carrier-c@example.test'),
  ('00000000-0000-0000-0000-00000000d010', 'authenticated', 'authenticated', 'quote-dispatcher@example.test'),
  ('00000000-0000-0000-0000-00000000e010', 'authenticated', 'authenticated', 'quote-multi@example.test');

insert into party.organizations (id, tax_code, name, roles)
values
  ('00000000-0000-0000-0000-00000000a011', '0100000301', 'Chủ hàng báo giá', array['shipper']),
  ('00000000-0000-0000-0000-00000000b011', '0100000302', 'Nhà xe B', array['carrier']),
  ('00000000-0000-0000-0000-00000000c011', '0100000303', 'Nhà xe C', array['carrier']),
  ('00000000-0000-0000-0000-00000000e011', '0100000304', 'Nhà xe E1', array['carrier']),
  ('00000000-0000-0000-0000-00000000e012', '0100000305', 'Nhà xe E2', array['carrier']);

insert into party.memberships (user_id, organization_id, role)
values
  ('00000000-0000-0000-0000-00000000a010', '00000000-0000-0000-0000-00000000a011', 'shipper_admin'),
  ('00000000-0000-0000-0000-00000000b010', '00000000-0000-0000-0000-00000000b011', 'carrier_admin'),
  ('00000000-0000-0000-0000-00000000c010', '00000000-0000-0000-0000-00000000c011', 'carrier_admin'),
  ('00000000-0000-0000-0000-00000000d010', '00000000-0000-0000-0000-00000000b011', 'dispatcher'),
  ('00000000-0000-0000-0000-00000000e010', '00000000-0000-0000-0000-00000000e011', 'carrier_admin'),
  ('00000000-0000-0000-0000-00000000e010', '00000000-0000-0000-0000-00000000e012', 'dispatcher');

insert into party.vehicles (
  id, organization_id, plate_no, vehicle_type, capacity_kg, docs_valid_until
)
values
  ('00000000-0000-0000-0000-00000000b020', '00000000-0000-0000-0000-00000000b011', '29A-11111', 'box', 5000, current_date + 30),
  ('00000000-0000-0000-0000-00000000b021', '00000000-0000-0000-0000-00000000b011', '29A-22222', 'box', 5000, current_date - 1);

set local role authenticated;
select set_config('request.jwt.claims', json_build_object(
  'sub', '00000000-0000-0000-0000-00000000a010',
  'role', 'authenticated',
  'org_ids', json_build_array('00000000-0000-0000-0000-00000000a011'),
  'org_roles', json_build_object(
    '00000000-0000-0000-0000-00000000a011', json_build_array('shipper_admin')
  )
)::text, true);

insert into id_hold(key, id)
select 'listing', listing_row.id
from api.create_listing(jsonb_build_object(
  'shipper_org_id', '00000000-0000-0000-0000-00000000a011',
  'pickup_window', tstzrange(now() + interval '2 days', now() + interval '4 days', '[)')::text,
  'cargo_type', 'hàng khô',
  'weight_kg', 1200,
  'vehicle_type', 'box',
  'mode', 'ftl',
  'stops', jsonb_build_array(
    jsonb_build_object('lng', 105.8417, 'lat', 21.0245, 'province', '01', 'commune', 'Phường Hoàn Kiếm'),
    jsonb_build_object('lng', 106.7023, 'lat', 10.7791, 'province', '79', 'commune', 'Phường Bến Nghé')
  )
)) as listing_row;

select set_config('request.jwt.claims', json_build_object(
  'sub', '00000000-0000-0000-0000-00000000b010',
  'role', 'authenticated',
  'org_ids', json_build_array('00000000-0000-0000-0000-00000000b011'),
  'org_roles', json_build_object(
    '00000000-0000-0000-0000-00000000b011', json_build_array('carrier_admin')
  )
)::text, true);

select throws_ok(
  format(
    'select api.submit_quote(%L, 5000000, null, %L, null)',
    (select id from id_hold where key = 'listing'),
    now() + interval '1 day'
  ),
  'P0001',
  null,
  'Đơn chưa open thì không báo giá'
);

select set_config('request.jwt.claims', json_build_object(
  'sub', '00000000-0000-0000-0000-00000000a010',
  'role', 'authenticated',
  'org_ids', json_build_array('00000000-0000-0000-0000-00000000a011'),
  'org_roles', json_build_object(
    '00000000-0000-0000-0000-00000000a011', json_build_array('shipper_admin')
  )
)::text, true);

select api.publish_listing(
  (select id from id_hold where key = 'listing')
);

select set_config('request.jwt.claims', json_build_object(
  'sub', '00000000-0000-0000-0000-00000000b010',
  'role', 'authenticated',
  'org_ids', json_build_array('00000000-0000-0000-0000-00000000b011'),
  'org_roles', json_build_object(
    '00000000-0000-0000-0000-00000000b011', json_build_array('carrier_admin')
  )
)::text, true);

select throws_ok(
  format(
    'select api.submit_quote(%L, 0, null, %L, null)',
    (select id from id_hold where key = 'listing'),
    now() + interval '1 day'
  ),
  'P0001',
  'price_invalid',
  'Giá phải lớn hơn 0'
);

select throws_ok(
  format(
    'select api.submit_quote(%L, 5000000, null, %L, null)',
    (select id from id_hold where key = 'listing'),
    now() - interval '1 hour'
  ),
  'P0001',
  'valid_until_invalid',
  'Hạn báo giá đã qua bị từ chối'
);

select throws_ok(
  format(
    'select api.submit_quote(%L, 5000000, null, %L, null)',
    (select id from id_hold where key = 'listing'),
    now() + interval '10 days'
  ),
  'P0001',
  'valid_until_invalid',
  'Hạn báo giá sau hạn đơn bị từ chối'
);

select is(
  (
    select status
    from api.submit_quote(
      (select id from id_hold where key = 'listing'),
      5000000,
      null,
      now() + interval '1 day',
      'có xe'
    )
  ),
  'submitted',
  'Nhà xe báo giá trên đơn open'
);

select set_config('request.jwt.claims', json_build_object(
  'sub', '00000000-0000-0000-0000-00000000a010',
  'role', 'authenticated',
  'org_ids', json_build_array('00000000-0000-0000-0000-00000000a011'),
  'org_roles', json_build_object(
    '00000000-0000-0000-0000-00000000a011', json_build_array('shipper_admin')
  )
)::text, true);

select throws_ok(
  format(
    'select api.submit_quote(%L, 1000, null, %L, null)',
    (select id from id_hold where key = 'listing'),
    now() + interval '1 day'
  ),
  '42501',
  null,
  'Chủ hàng không được báo giá'
);

select set_config('request.jwt.claims', json_build_object(
  'sub', '00000000-0000-0000-0000-00000000c010',
  'role', 'authenticated',
  'org_ids', json_build_array('00000000-0000-0000-0000-00000000c011'),
  'org_roles', json_build_object(
    '00000000-0000-0000-0000-00000000c011', json_build_array('carrier_admin')
  )
)::text, true);

select api.submit_quote(
  (select id from id_hold where key = 'listing'),
  6200000,
  null,
  now() + interval '1 day',
  null
);

select is_empty(
  $$ select 1 from quote.quotes where carrier_org_id = '00000000-0000-0000-0000-00000000b011' $$,
  'Nhà xe C không thấy giá của nhà xe B'
);

select set_config('request.jwt.claims', json_build_object(
  'sub', '00000000-0000-0000-0000-00000000a010',
  'role', 'authenticated',
  'org_ids', json_build_array('00000000-0000-0000-0000-00000000a011'),
  'org_roles', json_build_object(
    '00000000-0000-0000-0000-00000000a011', json_build_array('shipper_admin')
  )
)::text, true);

select is(
  (select count(*)::int from quote.quotes),
  2,
  'Chủ hàng đọc được báo giá trên đơn của mình'
);

select set_config('request.jwt.claims', json_build_object(
  'sub', '00000000-0000-0000-0000-00000000b010',
  'role', 'authenticated',
  'org_ids', json_build_array('00000000-0000-0000-0000-00000000b011'),
  'org_roles', json_build_object(
    '00000000-0000-0000-0000-00000000b011', json_build_array('carrier_admin')
  )
)::text, true);

select is(
  (select price_vnd from quote.quotes),
  5000000::bigint,
  'Nhà xe chỉ đọc báo giá của mình'
);

select throws_ok(
  $$ insert into quote.quotes (
       listing_id, carrier_org_id, price_vnd, valid_until
     ) values (
       (select id from id_hold where key = 'listing'),
       '00000000-0000-0000-0000-00000000b011',
       1000,
       now() + interval '1 day'
     ) $$,
  '42501',
  null,
  'Client không ghi thẳng báo giá'
);

select api.submit_quote(
  (select id from id_hold where key = 'listing'),
  5500000,
  null,
  now() + interval '1 day',
  'báo lại'
);

select is(
  (
    select status
    from quote.quotes
    where carrier_org_id = '00000000-0000-0000-0000-00000000b011'
      and status <> 'submitted'
    order by created_at
    limit 1
  ),
  'withdrawn',
  'Báo lại thì báo giá cũ chuyển withdrawn'
);

select is(
  (
    select count(*)::int
    from quote.quotes
    where carrier_org_id = '00000000-0000-0000-0000-00000000b011'
      and status = 'submitted'
  ),
  1,
  'Mỗi nhà xe một báo giá submitted'
);

insert into quote_hold
select id
from quote.quotes
where carrier_org_id = '00000000-0000-0000-0000-00000000b011'
  and status = 'submitted';

reset role;
select is(
  (select count(*)::int from outbox.events where type = 'quote.submitted'),
  3,
  'Mỗi lần báo giá ghi quote.submitted'
);

set local role authenticated;
select set_config('request.jwt.claims', json_build_object(
  'sub', '00000000-0000-0000-0000-00000000c010',
  'role', 'authenticated',
  'org_ids', json_build_array('00000000-0000-0000-0000-00000000c011'),
  'org_roles', json_build_object(
    '00000000-0000-0000-0000-00000000c011', json_build_array('carrier_admin')
  )
)::text, true);

select throws_ok(
  'select api.withdraw_quote((select id from quote_hold))',
  '42501',
  null,
  'Nhà xe khác không rút báo giá'
);

select set_config('request.jwt.claims', json_build_object(
  'sub', '00000000-0000-0000-0000-00000000b010',
  'role', 'authenticated',
  'org_ids', json_build_array('00000000-0000-0000-0000-00000000b011'),
  'org_roles', json_build_object(
    '00000000-0000-0000-0000-00000000b011', json_build_array('carrier_admin')
  )
)::text, true);

select is(
  (
    select status
    from api.withdraw_quote((
      select id from quote.quotes
      where carrier_org_id = '00000000-0000-0000-0000-00000000b011'
        and status = 'submitted'
    ))
  ),
  'withdrawn',
  'Nhà xe rút báo giá submitted'
);

select throws_ok(
  $$ select api.withdraw_quote((
       select id from quote.quotes
       where carrier_org_id = '00000000-0000-0000-0000-00000000b011'
       order by created_at desc
       limit 1
     )) $$,
  'P0001',
  null,
  'Rút báo giá không còn submitted bị từ chối'
);

select set_config('request.jwt.claims', json_build_object(
  'sub', '00000000-0000-0000-0000-00000000e010',
  'role', 'authenticated',
  'org_ids', json_build_array(
    '00000000-0000-0000-0000-00000000e011',
    '00000000-0000-0000-0000-00000000e012'
  ),
  'org_roles', json_build_object(
    '00000000-0000-0000-0000-00000000e011', json_build_array('carrier_admin'),
    '00000000-0000-0000-0000-00000000e012', json_build_array('dispatcher')
  )
)::text, true);

select throws_ok(
  format(
    'select api.submit_quote(%L, 4800000, null, %L, null)',
    (select id from id_hold where key = 'listing'),
    now() + interval '1 day'
  ),
  'P0001',
  'org_required',
  'Nhiều doanh nghiệp mà không chỉ định thì org_required'
);

select is(
  (
    select carrier_org_id
    from api.submit_quote(
      (select id from id_hold where key = 'listing'),
      4800000,
      null,
      now() + interval '1 day',
      null,
      '00000000-0000-0000-0000-00000000e011'
    )
  ),
  '00000000-0000-0000-0000-00000000e011'::uuid,
  'Truyền carrier_org_id thì báo giá cho đúng doanh nghiệp'
);

select set_config('request.jwt.claims', json_build_object(
  'sub', '00000000-0000-0000-0000-00000000b010',
  'role', 'authenticated',
  'org_ids', json_build_array('00000000-0000-0000-0000-00000000b011'),
  'org_roles', json_build_object(
    '00000000-0000-0000-0000-00000000b011', json_build_array('carrier_admin')
  )
)::text, true);

select throws_ok(
  format(
    'select api.submit_quote(%L, 5100000, %L, %L, null)',
    (select id from id_hold where key = 'listing'),
    '00000000-0000-0000-0000-00000000b021',
    now() + interval '1 day'
  ),
  'P0001',
  'vehicle_docs_expired',
  'Xe hết hạn giấy tờ không được báo giá'
);

select set_config('request.jwt.claims', json_build_object(
  'sub', '00000000-0000-0000-0000-00000000d010',
  'role', 'authenticated',
  'org_ids', json_build_array('00000000-0000-0000-0000-00000000b011'),
  'org_roles', json_build_object(
    '00000000-0000-0000-0000-00000000b011', json_build_array('dispatcher')
  )
)::text, true);

select is(
  (
    select status
    from api.submit_quote(
      (select id from id_hold where key = 'listing'),
      5300000,
      '00000000-0000-0000-0000-00000000b020',
      now() + interval '1 day',
      null
    )
  ),
  'submitted',
  'Điều phối được báo giá'
);

reset role;
update party.organizations
   set roles = array['shipper', 'carrier']
 where id = '00000000-0000-0000-0000-00000000a011';
insert into auth.users (id, aud, role, email)
values (
  '00000000-0000-0000-0000-00000000a012',
  'authenticated',
  'authenticated',
  'quote-self@example.test'
);
insert into party.memberships (user_id, organization_id, role)
values (
  '00000000-0000-0000-0000-00000000a012',
  '00000000-0000-0000-0000-00000000a011',
  'carrier_admin'
);

set local role authenticated;
select set_config('request.jwt.claims', json_build_object(
  'sub', '00000000-0000-0000-0000-00000000a012',
  'role', 'authenticated',
  'org_ids', json_build_array('00000000-0000-0000-0000-00000000a011'),
  'org_roles', json_build_object(
    '00000000-0000-0000-0000-00000000a011', json_build_array('carrier_admin')
  )
)::text, true);

select throws_ok(
  format(
    'select api.submit_quote(%L, 4700000, null, %L, null)',
    (select id from id_hold where key = 'listing'),
    now() + interval '1 day'
  ),
  'P0001',
  'self_quote_forbidden',
  'Doanh nghiệp không báo giá đơn của chính mình'
);

select * from finish();
rollback;
