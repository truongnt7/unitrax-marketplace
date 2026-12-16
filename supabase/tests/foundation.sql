begin;
select plan(12);

insert into auth.users (id, aud, role, email)
values
  ('00000000-0000-0000-0000-0000000000a0', 'authenticated', 'authenticated', 'shipper-a@example.test'),
  ('00000000-0000-0000-0000-0000000000b0', 'authenticated', 'authenticated', 'carrier-b@example.test'),
  ('00000000-0000-0000-0000-0000000000c0', 'authenticated', 'authenticated', 'ops-c@example.test');

insert into party.organizations (id, tax_code, name, roles)
values
  ('00000000-0000-0000-0000-0000000000a1', '0100000001', 'Chủ hàng A', array['shipper']),
  ('00000000-0000-0000-0000-0000000000b1', '0100000002', 'Nhà xe B', array['carrier']);

insert into party.organization_contacts (organization_id, contact_name, phone, email)
values
  ('00000000-0000-0000-0000-0000000000a1', 'Nguyễn A', '0900000001', 'a@example.test');

insert into party.memberships (user_id, organization_id, role)
values
  ('00000000-0000-0000-0000-0000000000a0', '00000000-0000-0000-0000-0000000000a1', 'shipper_admin'),
  ('00000000-0000-0000-0000-0000000000b0', '00000000-0000-0000-0000-0000000000b1', 'carrier_admin'),
  ('00000000-0000-0000-0000-0000000000c0', '00000000-0000-0000-0000-0000000000a1', 'finance');

select throws_ok(
  $$ insert into party.memberships (user_id, organization_id, role)
     values ('00000000-0000-0000-0000-0000000000a0', '00000000-0000-0000-0000-0000000000b1', 'boss') $$,
  '23514',
  null,
  'Vai trò lạ không được ghi vào memberships'
);

select is(
  party.custom_access_token_hook(jsonb_build_object(
    'user_id', '00000000-0000-0000-0000-0000000000a0',
    'claims', jsonb_build_object('sub', '00000000-0000-0000-0000-0000000000a0', 'role', 'authenticated')
  )) -> 'claims' -> 'org_roles' -> '00000000-0000-0000-0000-0000000000a1',
  jsonb_build_array('shipper_admin'),
  'Hook gắn vai trò shipper_admin của chủ hàng A'
);

select is(
  (
    select count(*)::int
    from pgmq.q_outbox
  ),
  0,
  'Hàng đợi outbox bắt đầu trống'
);

insert into outbox.events (aggregate, aggregate_id, type, payload)
values (
  'listing',
  '00000000-0000-0000-0000-0000000000aa',
  'listing.published',
  '{"listing_id":"00000000-0000-0000-0000-0000000000aa"}'::jsonb
);

select is(
  (select count(*)::int from pgmq.q_outbox),
  1,
  'Thêm sự kiện thì đẩy id vào hàng đợi pgmq'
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
  party.has_role('00000000-0000-0000-0000-0000000000a1', array['shipper_admin', 'shipper_member']),
  true,
  'Chủ hàng A có vai trò shipper_admin'
);

select is(party.is_ops(), false, 'Chủ hàng A không phải vận hành');

select results_eq(
  $$ select name from party.organizations order by name $$,
  array['Chủ hàng A'],
  'Chủ hàng A chỉ đọc doanh nghiệp của mình'
);

select results_eq(
  $$ select phone from party.organization_contacts $$,
  array['0900000001'],
  'Chủ hàng A đọc được liên hệ của chính mình'
);

select lives_ok(
  $$ insert into storage.objects (bucket_id, name)
     values ('kyc', '00000000-0000-0000-0000-0000000000a1/kyc/file.pdf') $$,
  'Chủ hàng A tải file vào tiền tố của mình'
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
  $$ select 1 from party.organization_contacts
     where organization_id = '00000000-0000-0000-0000-0000000000a1' $$,
  'Nhà xe B không đọc được liên hệ của chủ hàng A khi chưa có booking'
);

select throws_ok(
  $$ insert into party.organization_contacts (organization_id, contact_name, phone)
     values ('00000000-0000-0000-0000-0000000000a1', 'Lạ', '0900000099') $$,
  '42501',
  null,
  'Nhà xe B không ghi được liên hệ của chủ hàng A'
);

select is_empty(
  $$ select 1 from storage.objects
     where name = '00000000-0000-0000-0000-0000000000a1/kyc/file.pdf' $$,
  'Nhà xe B không đọc file KYC của chủ hàng A'
);

select * from finish();
rollback;
