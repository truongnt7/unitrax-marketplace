begin;
select plan(9);

select is(
  (select count(*)::int from geo.provinces),
  34,
  'Đủ 34 tỉnh, thành theo Quyết định 19/2025/QĐ-TTg'
);

select is(geo.resolve_province('Hà Giang'), '08', 'Hà Giang ánh xạ sang Tuyên Quang');
select is(geo.resolve_province('TP.HCM'), '79', 'TP.HCM ánh xạ sang Hồ Chí Minh');
select is(geo.resolve_province('Sài Gòn'), '79', 'Sài Gòn ánh xạ sang Hồ Chí Minh');
select is(geo.resolve_province('Thừa Thiên Huế'), '46', 'Thừa Thiên Huế ánh xạ sang Huế');
select is(geo.resolve_province('Bà Rịa Vũng Tàu'), '79', 'Bà Rịa Vũng Tàu ánh xạ sang Hồ Chí Minh');
select is(geo.resolve_province('Đắk Lắk'), '66', 'Tên có dấu vẫn ra đúng mã');

set local role anon;
select is(
  (select name from geo.provinces where code = '01'),
  'Thành phố Hà Nội',
  'Anon đọc được danh mục tỉnh'
);

set local role authenticated;
select throws_ok(
  $$ insert into geo.provinces (code, name, center)
     values (
       '99',
       'Tỉnh Thử',
       extensions.ST_SetSRID(extensions.ST_MakePoint(0, 0), 4326)::extensions.geography
     ) $$,
  '42501',
  null,
  'Client không ghi danh mục tỉnh'
);

select * from finish();
rollback;
