begin;
select plan(3);

insert into auth.users (id, aud, role, email)
values
  ('00000000-0000-0000-0000-0000000000a0', 'authenticated', 'authenticated', 'vehicle-a@example.test'),
  ('00000000-0000-0000-0000-0000000000b0', 'authenticated', 'authenticated', 'vehicle-b@example.test');

insert into party.organizations (id, tax_code, name, roles)
values
  ('00000000-0000-0000-0000-0000000000a1', '0100000201', 'Nhà xe A', array['carrier']),
  ('00000000-0000-0000-0000-0000000000b1', '0100000202', 'Nhà xe B', array['carrier']);

insert into party.memberships (user_id, organization_id, role)
values
  ('00000000-0000-0000-0000-0000000000a0', '00000000-0000-0000-0000-0000000000a1', 'carrier_admin'),
  ('00000000-0000-0000-0000-0000000000b0', '00000000-0000-0000-0000-0000000000b1', 'carrier_admin');

insert into party.vehicles (id, organization_id, plate_no, vehicle_type, capacity_kg, docs_valid_until)
values (
  '00000000-0000-0000-0000-0000000000aa',
  '00000000-0000-0000-0000-0000000000a1',
  '29A-10001',
  'box',
  5000,
  current_date + 30
);

set local role authenticated;
select set_config('request.jwt.claims', json_build_object(
  'sub', '00000000-0000-0000-0000-0000000000a0',
  'role', 'authenticated',
  'org_ids', json_build_array('00000000-0000-0000-0000-0000000000a1'),
  'org_roles', json_build_object(
    '00000000-0000-0000-0000-0000000000a1', json_build_array('carrier_admin')
  )
)::text, true);

select is(
  (select plate_no from party.vehicles where id = '00000000-0000-0000-0000-0000000000aa'),
  '29A-10001',
  'Nhà xe đọc được xe của mình'
);

select throws_ok(
  $$ insert into party.vehicles (organization_id, plate_no, vehicle_type, capacity_kg)
     values ('00000000-0000-0000-0000-0000000000a1', '29A-10002', 'box', 1000) $$,
  '42501',
  null,
  'Client không ghi thẳng hồ sơ xe'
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
  $$ select 1 from party.vehicles where id = '00000000-0000-0000-0000-0000000000aa' $$,
  'Nhà xe B không đọc được xe của nhà xe A'
);

select * from finish();
rollback;
