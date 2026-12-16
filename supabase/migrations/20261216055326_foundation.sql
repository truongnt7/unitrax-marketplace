-- Nền tảng: extension, schema, danh tính doanh nghiệp, claims JWT, outbox, bucket riêng tư.
-- Chưa có RPC nghiệp vụ. Client không được ghi các bảng này.

create extension if not exists postgis with schema extensions;
create extension if not exists pg_cron with schema pg_catalog;
create extension if not exists pgmq;

create schema if not exists party;
create schema if not exists listing;
create schema if not exists capacity;
create schema if not exists quote;
create schema if not exists booking;
create schema if not exists trip;
create schema if not exists ledger;
create schema if not exists review;
create schema if not exists eco;
create schema if not exists geo;
create schema if not exists outbox;
create schema if not exists api;

grant usage on schema api to anon, authenticated, service_role;
grant usage on schema party to authenticated, service_role, supabase_auth_admin;
grant usage on schema listing, capacity, quote, booking, trip, ledger, review, eco, geo, outbox
  to service_role;

alter default privileges for role postgres in schema api
  grant select on tables to anon, authenticated, service_role;
alter default privileges for role postgres in schema api
  grant execute on functions to anon, authenticated, service_role;

-- Cột updated_at do trigger ghi, để client không tự đặt thời điểm.
create or replace function party.touch_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

revoke all on function party.touch_updated_at() from public, anon, authenticated;

create table party.organizations (
  id uuid primary key default gen_random_uuid(),
  tax_code text not null unique,
  name text not null,
  roles text[] not null,
  kyb_status text not null default 'pending',
  os_tenant_id text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint organizations_roles_known check (
    cardinality(roles) > 0
    and roles <@ array['shipper', 'carrier', 'warehouse', 'garage']::text[]
  ),
  constraint organizations_kyb_status_known check (
    kyb_status in ('pending', 'verified', 'rejected', 'expired')
  )
);

create table party.organization_contacts (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references party.organizations (id) on delete cascade,
  contact_name text not null,
  phone text not null,
  email text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index organization_contacts_organization_id_idx
  on party.organization_contacts (organization_id);

-- Một người một vai trò trong một doanh nghiệp. Danh sách khớp ROLES trong packages/shared.
create table party.memberships (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  organization_id uuid not null references party.organizations (id) on delete cascade,
  role text not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (user_id, organization_id),
  constraint memberships_role_known check (
    role in (
      'shipper_admin',
      'shipper_member',
      'carrier_admin',
      'dispatcher',
      'driver',
      'ops',
      'finance',
      'super_admin'
    )
  )
);

create index memberships_organization_id_idx
  on party.memberships (organization_id);
create index memberships_user_id_idx
  on party.memberships (user_id);

create trigger organizations_touch_updated_at
  before update on party.organizations
  for each row execute function party.touch_updated_at();

create trigger organization_contacts_touch_updated_at
  before update on party.organization_contacts
  for each row execute function party.touch_updated_at();

create trigger memberships_touch_updated_at
  before update on party.memberships
  for each row execute function party.touch_updated_at();

alter table party.organizations enable row level security;
alter table party.organization_contacts enable row level security;
alter table party.memberships enable row level security;

-- Đọc claim do Custom Access Token Hook gắn. security definer để policy gọi được khi search_path trống.
create or replace function party.current_org_ids()
returns uuid[]
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    (
      select array_agg(value::uuid)
      from jsonb_array_elements_text(coalesce(auth.jwt() -> 'org_ids', '[]'::jsonb)) as ids(value)
    ),
    '{}'::uuid[]
  );
$$;

create or replace function party.has_role(p_org_id uuid, p_roles text[])
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from jsonb_array_elements_text(
      coalesce(auth.jwt() -> 'org_roles' -> (p_org_id::text), '[]'::jsonb)
    ) as roles(role)
    where roles.role = any (p_roles)
  );
$$;

create or replace function party.is_ops()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from jsonb_each(coalesce(auth.jwt() -> 'org_roles', '{}'::jsonb)) as org(org_id, roles)
    cross join lateral jsonb_array_elements_text(
      case
        when jsonb_typeof(org.roles) = 'array' then org.roles
        else '[]'::jsonb
      end
    ) as roles(role)
    where roles.role in ('ops', 'finance', 'super_admin')
  );
$$;

revoke all on function party.current_org_ids() from public, anon;
revoke all on function party.has_role(uuid, text[]) from public, anon;
revoke all on function party.is_ops() from public, anon;
grant execute on function party.current_org_ids() to authenticated, service_role;
grant execute on function party.has_role(uuid, text[]) to authenticated, service_role;
grant execute on function party.is_ops() to authenticated, service_role;

-- Không có policy ghi: hồ sơ doanh nghiệp và tư cách thành viên không do client sửa thẳng.
-- unnest của subquery để hàm claim chỉ chạy một lần; any(subquery) so uuid với cả mảng.
create policy "members read own organizations"
  on party.organizations
  for select
  to authenticated
  using (
    id in (select org_id from unnest((select party.current_org_ids())) as org_id)
    or (select party.is_ops())
  );

create policy "members read own contacts"
  on party.organization_contacts
  for select
  to authenticated
  using (
    organization_id in (select org_id from unnest((select party.current_org_ids())) as org_id)
    or (select party.is_ops())
  );

create policy "members read memberships"
  on party.memberships
  for select
  to authenticated
  using (
    user_id = (select auth.uid())
    or organization_id in (select org_id from unnest((select party.current_org_ids())) as org_id)
    or (select party.is_ops())
  );

grant select on party.organizations to authenticated;
grant select on party.organization_contacts to authenticated;
grant select on party.memberships to authenticated, supabase_auth_admin;

create or replace function party.custom_access_token_hook(event jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  org_ids uuid[];
  org_roles jsonb;
begin
  select
    coalesce(array_agg(m.organization_id), '{}'::uuid[]),
    coalesce(
      jsonb_object_agg(m.organization_id::text, jsonb_build_array(m.role)),
      '{}'::jsonb
    )
  into org_ids, org_roles
  from party.memberships as m
  where m.user_id = (event ->> 'user_id')::uuid;

  event := jsonb_set(event, '{claims,org_ids}', to_jsonb(org_ids), true);
  event := jsonb_set(event, '{claims,org_roles}', org_roles, true);
  return event;
end;
$$;

revoke all on function party.custom_access_token_hook(jsonb) from public, anon, authenticated;
grant execute on function party.custom_access_token_hook(jsonb) to supabase_auth_admin;

-- Hàng đợi sự kiện. Client không đọc. Worker dùng service_role.
create table outbox.events (
  id bigint generated always as identity primary key,
  aggregate text not null,
  aggregate_id uuid not null,
  type text not null,
  payload jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  processed_at timestamptz
);

create index events_unprocessed_idx
  on outbox.events (id)
  where processed_at is null;

alter table outbox.events enable row level security;

select pgmq.create('outbox');

create or replace function outbox.enqueue_event()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform pgmq.send('outbox', jsonb_build_object('id', new.id));
  return new;
end;
$$;

revoke all on function outbox.enqueue_event() from public, anon, authenticated;

create trigger events_enqueue
  after insert on outbox.events
  for each row execute function outbox.enqueue_event();

grant select, update on outbox.events to service_role;

insert into storage.buckets (id, name, public)
values
  ('epod', 'epod', false),
  ('contracts', 'contracts', false),
  ('kyc', 'kyc', false);

-- Đường dẫn bắt đầu bằng organization_id. Không có policy thì không đọc được bucket khác.
create policy "members read own files"
  on storage.objects
  for select
  to authenticated
  using (
    bucket_id in ('epod', 'contracts', 'kyc')
    and (storage.foldername(name))[1]::uuid in (
      select org_id from unnest((select party.current_org_ids())) as org_id
    )
  );

create policy "members insert own files"
  on storage.objects
  for insert
  to authenticated
  with check (
    bucket_id in ('epod', 'contracts', 'kyc')
    and (storage.foldername(name))[1]::uuid in (
      select org_id from unnest((select party.current_org_ids())) as org_id
    )
  );

create policy "members update own files"
  on storage.objects
  for update
  to authenticated
  using (
    bucket_id in ('epod', 'contracts', 'kyc')
    and (storage.foldername(name))[1]::uuid in (
      select org_id from unnest((select party.current_org_ids())) as org_id
    )
  )
  with check (
    bucket_id in ('epod', 'contracts', 'kyc')
    and (storage.foldername(name))[1]::uuid in (
      select org_id from unnest((select party.current_org_ids())) as org_id
    )
  );

create policy "members delete own files"
  on storage.objects
  for delete
  to authenticated
  using (
    bucket_id in ('epod', 'contracts', 'kyc')
    and (storage.foldername(name))[1]::uuid in (
      select org_id from unnest((select party.current_org_ids())) as org_id
    )
  );
