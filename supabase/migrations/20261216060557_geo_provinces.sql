-- Danh mục 34 tỉnh, thành theo Quyết định 19/2025/QĐ-TTg.
-- Tâm điểm là tọa độ gần đúng của trung tâm hành chính, không phải tọa độ đo đạc.

create or replace function geo.alias_key(p_input text)
returns text
language sql
immutable
set search_path = ''
as $$
  select nullif(btrim(regexp_replace(
    regexp_replace(
      regexp_replace(
        translate(
          lower(btrim(coalesce(p_input, ''))),
          'àáảãạăằắẳẵặâầấẩẫậèéẻẽẹêềếểễệìíỉĩịòóỏõọôồốổỗộơờớởỡợùúủũụưừứửữựỳýỷỹỵđ',
          'aaaaaaaaaaaaaaaaaeeeeeeeeeeeiiiiiooooooooooooooooouuuuuuuuuuuyyyyyd'
        ),
        '[^a-z0-9]+',
        ' ',
        'g'
      ),
      '^(tinh|thanh pho|tp)\s+',
      ''
    ),
    '\s+',
    ' ',
    'g'
  )), '');
$$;

revoke all on function geo.alias_key(text) from public;
grant execute on function geo.alias_key(text) to anon, authenticated, service_role;

create or replace function geo.touch_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

revoke all on function geo.touch_updated_at() from public, anon, authenticated;

create table geo.provinces (
  code text primary key,
  name text not null,
  center extensions.geography(Point, 4326) not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint provinces_code_format check (code ~ '^[0-9]{2}$')
);

create index provinces_center_idx on geo.provinces using gist (center);

create trigger provinces_touch_updated_at
  before update on geo.provinces
  for each row execute function geo.touch_updated_at();

create table geo.province_aliases (
  alias_name text primary key,
  alias_key text not null unique,
  province_code text not null references geo.provinces (code),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index province_aliases_province_code_idx
  on geo.province_aliases (province_code);

create trigger province_aliases_touch_updated_at
  before update on geo.province_aliases
  for each row execute function geo.touch_updated_at();

create or replace function geo.resolve_province(p_input text)
returns text
language sql
stable
set search_path = ''
as $$
  select coalesce(
    (
      select province.code
      from geo.provinces as province
      where province.code = btrim(p_input)
    ),
    (
      select alias_row.province_code
      from geo.province_aliases as alias_row
      where alias_row.alias_key = geo.alias_key(p_input)
    )
  );
$$;

revoke all on function geo.resolve_province(text) from public;
grant execute on function geo.resolve_province(text) to anon, authenticated, service_role;

grant usage on schema geo to anon, authenticated, service_role;

insert into geo.provinces (code, name, center)
values
  ('01', 'Thành phố Hà Nội', extensions.ST_SetSRID(extensions.ST_MakePoint(105.8542, 21.0285), 4326)::extensions.geography),
  ('04', 'Tỉnh Cao Bằng', extensions.ST_SetSRID(extensions.ST_MakePoint(106.2522, 22.6666), 4326)::extensions.geography),
  ('08', 'Tỉnh Tuyên Quang', extensions.ST_SetSRID(extensions.ST_MakePoint(105.2180, 21.8233), 4326)::extensions.geography),
  ('11', 'Tỉnh Điện Biên', extensions.ST_SetSRID(extensions.ST_MakePoint(103.0160, 21.3860), 4326)::extensions.geography),
  ('12', 'Tỉnh Lai Châu', extensions.ST_SetSRID(extensions.ST_MakePoint(103.4580, 22.3964), 4326)::extensions.geography),
  ('14', 'Tỉnh Sơn La', extensions.ST_SetSRID(extensions.ST_MakePoint(103.9188, 21.3256), 4326)::extensions.geography),
  ('15', 'Tỉnh Lào Cai', extensions.ST_SetSRID(extensions.ST_MakePoint(103.9950, 22.4800), 4326)::extensions.geography),
  ('19', 'Tỉnh Thái Nguyên', extensions.ST_SetSRID(extensions.ST_MakePoint(105.8442, 21.5671), 4326)::extensions.geography),
  ('20', 'Tỉnh Lạng Sơn', extensions.ST_SetSRID(extensions.ST_MakePoint(106.7615, 21.8537), 4326)::extensions.geography),
  ('22', 'Tỉnh Quảng Ninh', extensions.ST_SetSRID(extensions.ST_MakePoint(107.0448, 20.9101), 4326)::extensions.geography),
  ('24', 'Tỉnh Bắc Ninh', extensions.ST_SetSRID(extensions.ST_MakePoint(106.0763, 21.1861), 4326)::extensions.geography),
  ('25', 'Tỉnh Phú Thọ', extensions.ST_SetSRID(extensions.ST_MakePoint(105.2260, 21.3227), 4326)::extensions.geography),
  ('31', 'Thành phố Hải Phòng', extensions.ST_SetSRID(extensions.ST_MakePoint(106.6881, 20.8449), 4326)::extensions.geography),
  ('33', 'Tỉnh Hưng Yên', extensions.ST_SetSRID(extensions.ST_MakePoint(106.0511, 20.8525), 4326)::extensions.geography),
  ('37', 'Tỉnh Ninh Bình', extensions.ST_SetSRID(extensions.ST_MakePoint(105.9750, 20.2506), 4326)::extensions.geography),
  ('38', 'Tỉnh Thanh Hóa', extensions.ST_SetSRID(extensions.ST_MakePoint(105.7764, 19.8067), 4326)::extensions.geography),
  ('40', 'Tỉnh Nghệ An', extensions.ST_SetSRID(extensions.ST_MakePoint(105.6813, 18.6796), 4326)::extensions.geography),
  ('42', 'Tỉnh Hà Tĩnh', extensions.ST_SetSRID(extensions.ST_MakePoint(105.8877, 18.3559), 4326)::extensions.geography),
  ('44', 'Tỉnh Quảng Trị', extensions.ST_SetSRID(extensions.ST_MakePoint(107.1856, 16.7543), 4326)::extensions.geography),
  ('46', 'Thành phố Huế', extensions.ST_SetSRID(extensions.ST_MakePoint(107.5909, 16.4637), 4326)::extensions.geography),
  ('48', 'Thành phố Đà Nẵng', extensions.ST_SetSRID(extensions.ST_MakePoint(108.2022, 16.0544), 4326)::extensions.geography),
  ('51', 'Tỉnh Quảng Ngãi', extensions.ST_SetSRID(extensions.ST_MakePoint(108.8044, 15.1214), 4326)::extensions.geography),
  ('52', 'Tỉnh Gia Lai', extensions.ST_SetSRID(extensions.ST_MakePoint(108.0000, 13.9833), 4326)::extensions.geography),
  ('56', 'Tỉnh Khánh Hòa', extensions.ST_SetSRID(extensions.ST_MakePoint(109.1967, 12.2388), 4326)::extensions.geography),
  ('66', 'Tỉnh Đắk Lắk', extensions.ST_SetSRID(extensions.ST_MakePoint(108.0500, 12.6667), 4326)::extensions.geography),
  ('68', 'Tỉnh Lâm Đồng', extensions.ST_SetSRID(extensions.ST_MakePoint(108.4420, 11.9404), 4326)::extensions.geography),
  ('75', 'Tỉnh Đồng Nai', extensions.ST_SetSRID(extensions.ST_MakePoint(106.8243, 10.9574), 4326)::extensions.geography),
  ('79', 'Thành phố Hồ Chí Minh', extensions.ST_SetSRID(extensions.ST_MakePoint(106.7009, 10.7769), 4326)::extensions.geography),
  ('80', 'Tỉnh Tây Ninh', extensions.ST_SetSRID(extensions.ST_MakePoint(106.1093, 11.3354), 4326)::extensions.geography),
  ('82', 'Tỉnh Đồng Tháp', extensions.ST_SetSRID(extensions.ST_MakePoint(105.6320, 10.4938), 4326)::extensions.geography),
  ('86', 'Tỉnh Vĩnh Long', extensions.ST_SetSRID(extensions.ST_MakePoint(105.9722, 10.2537), 4326)::extensions.geography),
  ('91', 'Tỉnh An Giang', extensions.ST_SetSRID(extensions.ST_MakePoint(105.4352, 10.5216), 4326)::extensions.geography),
  ('92', 'Thành phố Cần Thơ', extensions.ST_SetSRID(extensions.ST_MakePoint(105.7874, 10.0452), 4326)::extensions.geography),
  ('96', 'Tỉnh Cà Mau', extensions.ST_SetSRID(extensions.ST_MakePoint(105.1524, 9.1768), 4326)::extensions.geography);

insert into geo.province_aliases (alias_name, alias_key, province_code)
select name, geo.alias_key(name), code
from geo.provinces
on conflict (alias_key) do nothing;

insert into geo.province_aliases (alias_name, alias_key, province_code)
select alias_name, geo.alias_key(alias_name), province_code
from (
  values
    ('Hà Nội', '01'),
    ('Cao Bằng', '04'),
    ('Tuyên Quang', '08'),
    ('Hà Giang', '08'),
    ('Điện Biên', '11'),
    ('Lai Châu', '12'),
    ('Sơn La', '14'),
    ('Lào Cai', '15'),
    ('Yên Bái', '15'),
    ('Thái Nguyên', '19'),
    ('Bắc Kạn', '19'),
    ('Bắc Cạn', '19'),
    ('Lạng Sơn', '20'),
    ('Quảng Ninh', '22'),
    ('Bắc Ninh', '24'),
    ('Bắc Giang', '24'),
    ('Phú Thọ', '25'),
    ('Vĩnh Phúc', '25'),
    ('Hòa Bình', '25'),
    ('Hải Phòng', '31'),
    ('Hải Dương', '31'),
    ('Hưng Yên', '33'),
    ('Thái Bình', '33'),
    ('Ninh Bình', '37'),
    ('Hà Nam', '37'),
    ('Nam Định', '37'),
    ('Thanh Hóa', '38'),
    ('Nghệ An', '40'),
    ('Hà Tĩnh', '42'),
    ('Quảng Trị', '44'),
    ('Quảng Bình', '44'),
    ('Huế', '46'),
    ('Thừa Thiên Huế', '46'),
    ('Đà Nẵng', '48'),
    ('Quảng Nam', '48'),
    ('Quảng Ngãi', '51'),
    ('Kon Tum', '51'),
    ('Gia Lai', '52'),
    ('Bình Định', '52'),
    ('Khánh Hòa', '56'),
    ('Ninh Thuận', '56'),
    ('Đắk Lắk', '66'),
    ('Phú Yên', '66'),
    ('Lâm Đồng', '68'),
    ('Đắk Nông', '68'),
    ('Bình Thuận', '68'),
    ('Đồng Nai', '75'),
    ('Bình Phước', '75'),
    ('Hồ Chí Minh', '79'),
    ('TP.HCM', '79'),
    ('TPHCM', '79'),
    ('TP. Hồ Chí Minh', '79'),
    ('Sài Gòn', '79'),
    ('Bình Dương', '79'),
    ('Bà Rịa - Vũng Tàu', '79'),
    ('Bà Rịa Vũng Tàu', '79'),
    ('Tây Ninh', '80'),
    ('Long An', '80'),
    ('Đồng Tháp', '82'),
    ('Tiền Giang', '82'),
    ('Vĩnh Long', '86'),
    ('Bến Tre', '86'),
    ('Trà Vinh', '86'),
    ('An Giang', '91'),
    ('Kiên Giang', '91'),
    ('Cần Thơ', '92'),
    ('Sóc Trăng', '92'),
    ('Hậu Giang', '92'),
    ('Cà Mau', '96'),
    ('Bạc Liêu', '96')
) as old_names(alias_name, province_code)
on conflict (alias_key) do nothing;

alter table geo.provinces enable row level security;
alter table geo.province_aliases enable row level security;

revoke all on geo.provinces from public, anon, authenticated;
revoke all on geo.province_aliases from public, anon, authenticated;
grant select on geo.provinces to anon, authenticated;
grant select on geo.province_aliases to anon, authenticated;

-- Danh mục quốc gia, không có dòng theo doanh nghiệp.
create policy "catalog read provinces"
  on geo.provinces
  for select
  to anon, authenticated
  using (true);

create policy "catalog read province aliases"
  on geo.province_aliases
  for select
  to anon, authenticated
  using (true);
