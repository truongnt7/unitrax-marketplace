# Kiến trúc sàn UNITRAX Marketplace — bản cho Cursor

> File này là **nguồn sự thật** cho mọi code trong repo. Trước khi tạo bảng, hàm, route hay Edge Function mới, đọc mục liên quan ở đây.
> Nếu yêu cầu mâu thuẫn với file này: **dừng lại và hỏi**, không tự chọn.
> Bản đầy đủ cho người đọc: tài liệu "Kiến trúc sàn UNITRAX Marketplace" (Claude Doc). File này là bản rút gọn, ưu tiên MVP.

---

## 1. Bối cảnh

UNITRAX là sàn giao dịch vận tải đường dài và hàng lạnh B2B tại Việt Nam, kết nối:

- **Chủ hàng** (shipper): đăng đơn, nhận báo giá, chốt xe, theo dõi chuyến.
- **Nhà vận tải** (carrier): đăng xe trống, tìm đơn, báo giá, chạy chuyến.
- **Tài xế** (driver): nhận chuyến, gửi vị trí, làm ePOD.
- **Vận hành UNITRAX** (ops, finance, super_admin): Control Tower, thẩm định, đối soát.
- **Đối tác hệ sinh thái**: kho, gara, cứu hộ, trạm dừng (MVP: chỉ danh bạ).

**UNITRAX OS** (TMS/FMS cho nhà xe) **đã vận hành và nằm ngoài repo này.** Sàn chỉ kết nối với OS qua Edge Function `os-connector`. Không sửa, không sao chép code OS.

## 2. Phạm vi MVP

| Có trong MVP | Chưa làm (đừng tự thêm) |
|---|---|
| Đăng đơn, đăng xe trống | Freight Index công khai |
| Tìm theo tuyến và trên bản đồ (gom cụm theo tỉnh) | OpenSearch, tìm kiếm ngoài Postgres |
| Báo giá, chốt đơn | Đấu giá nhiều vòng |
| Hợp đồng PDF xác nhận bằng OTP | Ký số qua nhà cung cấp chữ ký số |
| Chuyến, vị trí từ OS và điện thoại tài xế, ePOD có ảnh | IoT nhiệt độ qua MQTT, TimescaleDB |
| Kết nối UNITRAX OS (xe trống vào, đơn đã chốt ra) | API mở cho đối tác khác |
| Sổ cái ghi nhận công nợ (thanh toán làm ngoài hệ thống) | Tài khoản ảo, đối soát ngân hàng, T+3 |
| Đánh giá hai chiều, khiếu nại cơ bản | Bảo hiểm, gói thuê bao, thu phí tự động |
| Danh bạ kho và gara | Đặt chỗ kho, đặt lịch gara, điều phối cứu hộ |
| Thông báo Zalo, Control Tower tối giản | Managed Transport đầy đủ |

## 3. Nguyên tắc bất biến

1. **Tiền cước không đi qua UNITRAX.** Hệ thống chỉ *ghi nhận* công nợ trong sổ cái. Không có ví, không có số dư nạp tiền, không nhận hộ tiền.
2. **RLS trên mọi bảng.** Không có bảng nào trong schema được expose mà tắt RLS.
3. **Client không ghi thẳng trạng thái.** Cột `status` và mọi bảng `ledger.*` chỉ thay đổi qua hàm RPC (`security definer`, tự kiểm quyền bên trong).
4. **Sổ cái chỉ thêm.** Không UPDATE, không DELETE. Sửa sai bằng bút toán đảo.
5. **Mỗi thay đổi trạng thái ghi một sự kiện vào `outbox.events`** trong cùng giao dịch.
6. **Ẩn liên hệ đến khi có booking.** Số điện thoại, tên người liên hệ, địa chỉ chi tiết của bên kia chỉ đọc được khi hai bên có booking `confirmed` trở lên.
7. **Vị trí công khai chỉ gần đúng.** Trang công khai chỉ thấy số đếm gộp theo tỉnh, trễ 15 phút, ô dưới 3 mục thì ẩn. Không biển số, không tọa độ thật.
8. **Khóa `service_role` chỉ nằm trong Edge Functions.** Không bao giờ có trong `apps/web`, kể cả code server-side của TanStack Start.
9. **Tiền là `bigint` đơn vị đồng (VND).** Không dùng `float`, `numeric` có phần lẻ cho tiền.
10. **Không log dữ liệu cá nhân** (số điện thoại, CCCD, tọa độ tài xế) ra console hay hệ thống log.

## 4. Thành phần MVP

```
apps/web (TanStack Start)
 ├─ /                 website công khai, render phía server (SEO)
 ├─ /app/shipper/*    cổng Khách hàng (WEB-01)
 ├─ /app/carrier/*    cổng Nhà vận tải (WEB-02)
 ├─ /app/ops/*        Control Tower (WEB-03)
 └─ /driver/*         PWA tài xế (offline-first cho ePOD)
        │  supabase-js (anon key + JWT người dùng)
        ▼
Supabase
 ├─ Postgres 15+ : PostGIS, pgmq, pg_cron, pgTAP
 ├─ Auth         : OTP điện thoại/email; Custom Access Token Hook thêm claims
 ├─ RPC          : hàm SQL theo module (mục 8)
 ├─ Edge Functions: matching, notify-zalo, os-connector, map-proxy (mục 10)
 ├─ Storage      : bucket riêng tư epod/, contracts/, kyc/
 └─ Realtime     : vị trí xe trong cổng, trạng thái chuyến
```

Bản đồ: MapLibre GL ở client. Nền bản đồ và dẫn đường lấy từ nhà cung cấp trong nước (Vietmap / Goong / Track Asia, chưa chốt) **qua Edge Function `map-proxy`**. Bản đồ phải thể hiện Hoàng Sa, Trường Sa thuộc Việt Nam.

## 5. Module và schema

Mỗi module một schema Postgres. Module chỉ ghi vào schema của mình; đọc schema khác qua view hoặc RPC.

| Schema | Module | Sở hữu |
|---|---|---|
| `party` | Party & Trust, Identity | doanh nghiệp, thành viên, xe, tài xế, điểm uy tín |
| `listing` | Listing | đơn hàng đăng tìm xe, điểm dừng |
| `capacity` | Capacity | xe trống đăng tìm hàng |
| `quote` | Quotation & Pricing | báo giá |
| `booking` | Contract | chốt đơn, hợp đồng |
| `trip` | Trip Execution | chuyến, điểm dừng, vị trí, ePOD |
| `ledger` | Billing & Ledger | tài khoản, bút toán |
| `review` | Review, Dispute | đánh giá, khiếu nại |
| `eco` | Ecosystem Directory | danh bạ kho, gara, trạm dừng |
| `geo` | Search & Geo | danh mục tỉnh, hàm tìm kiếm, bảng tổng hợp công khai |
| `outbox` | (hạ tầng) | sự kiện chờ xử lý |
| `api` | (hạ tầng) | view và RPC expose cho client |

Chỉ schema `api` được thêm vào danh sách *Exposed schemas* của Supabase API. Các schema nghiệp vụ không expose trực tiếp.

## 6. Mô hình dữ liệu MVP

Quy ước chung: khóa chính `id uuid default gen_random_uuid()`, có `created_at timestamptz default now()`, `updated_at timestamptz`. Tọa độ dùng `geography(Point, 4326)`. Mã tỉnh dùng `text` theo `geo.provinces`: 34 đơn vị cấp tỉnh, mã hai chữ số của Quyết định 19/2025/QĐ-TTg. `geo.province_aliases.alias_key` là khóa chữ thường, bỏ dấu, bỏ tiền tố "tỉnh"/"thành phố"/"tp". `geo.resolve_province(text)` trả mã.

Địa chỉ một điểm có `province`, `commune` và `address_detail`. `commune` và `address_detail` không trả cho bên kia cho đến khi booking đã `confirmed`; lúc đó chỉ lấy qua `api.get_counterparty_contact`.

Policy RLS so doanh nghiệp bằng `in (select org_id from unnest((select party.current_org_ids())) as org_id)`. Không dùng `= any ((select party.current_org_ids()))`, vì Postgres hiểu vế phải là tập một cột kiểu `uuid[]`.

### party
- `organizations`: `tax_code` (unique), `name`, `roles text[]` (`shipper`, `carrier`, `warehouse`, `garage`), `kyb_status` (`pending|verified|rejected|expired`), `os_tenant_id` (nullable, liên kết UNITRAX OS).
- `organization_contacts`: `organization_id`, `contact_name`, `phone`, `email`. **Bảng riêng để áp quy tắc ẩn liên hệ.**
- `memberships`: `user_id → auth.users`, `organization_id`, `role` (xem `ROLES` trong `packages/shared`), unique (`user_id`, `organization_id`).
- `vehicles`: `organization_id`, `plate_no`, `vehicle_type` (`container_20|container_40|box|tarp|reefer|dump|special`), `capacity_kg`, `temp_min_c`, `temp_max_c`, `docs_valid_until date`, `os_vehicle_id`. `api.create_offer` từ chối xe có `docs_valid_until < current_date` bằng `P0001` và thông điệp `vehicle_docs_expired`.
- `drivers`: `organization_id`, `user_id` (nullable), `full_name`, `license_valid_until date`.
- `trust_scores`: `organization_id`, `score numeric(4,1)`, `on_time_rate`, `cancel_rate`, `computed_at`.

### listing
- `listings`: `shipper_org_id`, `pickup_point geography`, `pickup_province text`, `dropoff_point geography`, `dropoff_province text`, `pickup_window tstzrange`, `cargo_type`, `weight_kg int`, `requires_temp boolean`, `temp_min_c`, `temp_max_c`, `vehicle_type`, `mode` (`ftl|ltl|multi_drop`), `target_price_vnd bigint` (nullable), `status`, `expires_at`. `api.create_listing` lấy điểm lấy từ stop `seq = 1` và điểm giao từ stop `seq` lớn nhất.
- `listing_stops`: `listing_id`, `seq int`, `point geography`, `province`, `commune`, `address_detail` (xã/phường và chi tiết địa chỉ, **ẩn với bên kia đến khi booking đã `confirmed`**).

### capacity
- `offers`: `carrier_org_id`, `vehicle_id`, `available_point geography`, `available_province`, `available_from timestamptz`, `heading_province` (nullable), `source` (`manual|os`), `status` (`open|matched|expired|withdrawn`). `heading_province` không loại kết quả tìm kiếm; khớp mã tỉnh điểm B thì thêm `heading_match` và xếp cao hơn.

### quote
- `quotes`: `listing_id`, `carrier_org_id`, `vehicle_id` (nullable), `price_vnd bigint` (> 0), `suggested_price_vnd bigint` (nullable), `valid_until`, `note`, `status` (`submitted|accepted|rejected|withdrawn|expired`). Một nhà xe chỉ có một dòng `submitted` trên một đơn. Nhà xe chỉ đọc giá của mình; chủ hàng đọc giá trên đơn của mình. `api.submit_quote` có `p_carrier_org_id` tùy chọn; người gọi có nhiều doanh nghiệp nhà xe mà không truyền thì `P0001` `org_required`. Doanh nghiệp không được báo giá đơn của chính mình (`P0001` `self_quote_forbidden`), và `api.accept_quote` cũng từ chối báo giá đó. Xe có `docs_valid_until < current_date` thì `P0001` `vehicle_docs_expired`. Báo lại thì báo giá `submitted` cũ chuyển `withdrawn`.

### booking
- `bookings`: `listing_id`, `quote_id`, `shipper_org_id`, `carrier_org_id`, `payer_org_id` (mặc định là chủ hàng), `price_vnd bigint`, `status`, `contract_path text` (nullable, file PDF để sau), `contract_snapshot jsonb`, `contract_sha256 text`, `shipper_confirmed_at`, `carrier_confirmed_at`.
- `contract_snapshot` chốt lúc chấp nhận báo giá, `snapshot_version` = `1`, `terms_version` = `'1'`, tên và mã số thuế của chủ hàng và nhà xe, giá và nội dung đơn. Không gồm `commune`, `address_detail`, điện thoại hay email. `contract_sha256` là hex SHA-256 của `convert_to(contract_snapshot::text, 'UTF8')`. Postgres chuẩn hóa `jsonb` khi lưu (thứ tự khóa ổn định), nên hash tính trên bản `::text` của giá trị jsonb đã lưu, không sắp khóa bằng tay.
- `confirmation_codes`: `booking_id`, `side` (`shipper|carrier`), `code_hash`, `expires_at`, `attempts` (tối đa 5), `resend_count` (tối đa 3). Mã 6 số không lưu dạng chữ. `code_hash` là bcrypt `crypt(code, gen_salt('bf'))`, kiểm bằng `crypt(input, code_hash) = code_hash`. `booking.issue_otp` (chỉ `service_role`) sinh mã, vô hiệu mã cũ của phía đó, lưu hash và trả mã. Hết hạn sau 10 phút kể từ lúc phát. `api.confirm_booking` trả `jsonb` `{result, attempts_left, booking}`. Sai mã thì tăng `attempts` trong cùng giao dịch và trả `otp_invalid`, hoặc `otp_locked` khi đủ 5, không ném lỗi. Chỉ ném `otp_expired`, `already_confirmed` và `invalid_transition`. `api.resend_booking_otp` chỉ gửi lại phía của người gọi, tối đa 3 lần, đặt `attempts = 0`.

### trip
- `trips`: `booking_id`, `vehicle_id`, `driver_id`, `status`, `started_at`, `completed_at`.
- `trip_stops`: `trip_id`, `seq`, `kind` (`pickup|dropoff`), `point geography`, `planned_at`, `arrived_at`, `departed_at`.
- `positions`: `trip_id`, `vehicle_id`, `recorded_at`, `point geography`, `speed_kmh`, `source` (`os|driver_app`). **Phân vùng theo ngày, giữ 90 ngày.**
- `epods`: `trip_stop_id`, `received_qty`, `note`, `signature_path`, `photo_paths text[]`, `files_sha256 text[]`, `submitted_by`, `submitted_at`, `status` (`submitted|confirmed|auto_confirmed|disputed`).

### ledger
- `accounts`: `organization_id` (nullable cho tài khoản nền tảng), `code` (`AR_SHIPPER|AP_CARRIER|REV_PLATFORM_FEE`), unique (`organization_id`, `code`).
- `journal_entries`: `booking_id`, `kind`, `memo`, `created_by`, `created_at`. Chỉ INSERT.
- `postings`: `journal_entry_id`, `account_id`, `debit_vnd bigint`, `credit_vnd bigint`. Chỉ INSERT. Mỗi `journal_entry` có tổng Nợ = tổng Có (kiểm trong hàm `ledger.post_entry`).

### review
- `reviews`: `trip_id`, `from_org_id`, `to_org_id`, `stars smallint 1..5`, `comment`, `revealed_at` (đánh giá chỉ hiện cho bên kia khi cả hai đã gửi hoặc sau 14 ngày).
- `disputes`: `trip_id`, `opened_by_org_id`, `reason`, `status` (`open|investigating|resolved_shipper|resolved_carrier|withdrawn`), `resolution_note`.

### eco
- `service_points`: `organization_id`, `kind` (`warehouse_cold|warehouse_cool|warehouse_dry|bonded|icd|garage|tyre|rescue|rest_stop`), `name`, `point geography`, `province`, `capacity_note`, `open_hours`.

### outbox
- `events`: `id bigint identity`, `aggregate` (`listing|quote|booking|trip|epod|...`), `aggregate_id uuid`, `type text`, `payload jsonb`, `created_at`, `processed_at` (nullable).

## 7. Máy trạng thái

Chuyển trạng thái **chỉ** qua RPC ở mục 8. Hàm phải từ chối mọi chuyển không có trong bảng.

```
listing : draft → open → booked → closed
                   open → expired | cancelled
                   booked → open          khi hủy booking pending_confirm hoặc job 24 giờ, nếu đơn còn hạn
                   booked → expired       khi hủy mà đơn đã quá expires_at
quote   : submitted → accepted | rejected | withdrawn | expired
          accepted → withdrawn           khi booking pending_confirm bị hủy hoặc hết 24 giờ
booking : pending_confirm → confirmed → in_progress → delivered → settled
          pending_confirm → cancelled
          delivered → disputed → settled
trip    : assigned → en_route_pickup → loading → in_transit → delivered → closed
epod    : submitted → confirmed | auto_confirmed (sau 48 giờ) | disputed
```

Hủy bằng `api.cancel_booking` hoặc job giờ ghi outbox `listing.reopened` khi đơn từ `booked` về `open`. Nếu `expires_at` đã qua thì đơn chuyển `expired` và không phát `listing.reopened`.

## 8. Danh mục RPC (schema `api`)

Đặt tên `api.<động_từ>_<đối_tượng>`. Mỗi hàm: kiểm vai trò từ JWT, kiểm doanh nghiệp, kiểm trạng thái hợp lệ, ghi outbox. Hàm báo giá và đặt chỗ khóa theo thứ tự đơn → báo giá → booking.

| Hàm | Ai gọi | Việc |
|---|---|---|
| `api.create_listing(payload jsonb)` | shipper_admin, shipper_member | tạo đơn ở `draft` |
| `api.publish_listing(listing_id)` | shipper_admin, shipper_member | `draft → open`, phát `listing.published` |
| `api.search_listings(filters jsonb)` | carrier_admin, dispatcher, ops | tìm theo tuyến; không trả tọa độ gốc hay liên hệ |
| `api.map_listing_clusters(bbox, zoom, filters)` | mọi người đã đăng nhập | số đơn gộp theo tỉnh trong khung bản đồ |
| `api.create_offer(payload jsonb)` | carrier_admin, dispatcher | đăng xe trống; giấy tờ hết hạn thì `P0001` |
| `api.search_offers(filters jsonb)` | shipper_admin, shipper_member, ops | tìm xe theo tuyến; không trả tọa độ gốc hay liên hệ |
| `api.submit_quote(listing_id, price_vnd, vehicle_id, valid_until, note, carrier_org_id default null)` | carrier_admin, dispatcher | báo giá; nhiều doanh nghiệp mà không truyền `carrier_org_id` thì `P0001` `org_required` |
| `api.withdraw_quote(quote_id)` | carrier_admin, dispatcher | `submitted → withdrawn` |
| `api.accept_quote(quote_id)` | shipper_admin | khóa đơn; `open → booked`; báo giá được chọn `accepted`, báo giá `submitted` khác `rejected`; booking `pending_confirm`; phát `booking.otp_requested` cho hai phía |
| `api.confirm_booking(booking_id, otp)` | shipper_admin, carrier_admin | trả `{result, attempts_left, booking}`; sai mã thì `otp_invalid` hoặc `otp_locked` trong cùng giao dịch; đủ hai bên thì `confirmed` và một sự kiện `booking.confirmed` |
| `api.resend_booking_otp(booking_id)` | shipper_admin, carrier_admin | gửi lại OTP phía mình, tối đa 3 lần; quá thì `P0001` `otp_resend_limit` |
| `api.cancel_booking(booking_id)` | shipper_admin, carrier_admin | chỉ `pending_confirm`; booking `cancelled`, báo giá `accepted → withdrawn`; đơn còn hạn thì `booked → open` và `listing.reopened`, đơn quá `expires_at` thì `expired` |
| `api.start_trip(booking_id, vehicle_id, driver_id)` | carrier_admin, dispatcher | tạo trip `assigned` |
| `api.update_trip_status(trip_id, status)` | driver, dispatcher | chuyển trạng thái chuyến |
| `api.record_position(trip_id, lat, lng, speed_kmh, recorded_at)` | driver | ghi vị trí từ PWA |
| `api.submit_epod(trip_stop_id, payload jsonb)` | driver | ghi ePOD, kiểm SHA-256 file đã tải |
| `api.confirm_epod(epod_id)` | shipper_admin | xác nhận ePOD, gọi `ledger.post_delivery` |
| `api.open_dispute(trip_id, reason)` | shipper_admin, carrier_admin | mở khiếu nại |
| `api.submit_review(trip_id, stars, comment)` | shipper_admin, carrier_admin | đánh giá sau ePOD |
| `api.get_counterparty_contact(booking_id)` | bên trong booking | trả liên hệ và `address_detail` từng điểm dừng nếu booking ≥ `confirmed` |

Hàm nội bộ (không expose, chỉ gọi từ hàm khác hoặc Edge Function):
- `booking.issue_otp(booking_id, side)`: chỉ `service_role`. Sinh mã 6 số, vô hiệu mã cũ của phía đó, lưu bcrypt, trả mã. Không ghi mã vào outbox.
- `booking.run_hourly()`: báo giá `submitted` quá `valid_until` → `expired`; booking `pending_confirm` quá 24 giờ kể từ `created_at` → `cancelled` và đơn về `open`.
- `quote.expire_submitted()`: phần hết hạn báo giá của job giờ.
- `ledger.post_entry(booking_id, kind, memo, postings jsonb)`: kiểm cân, ghi bút toán.
- `ledger.post_delivery(booking_id)`: ghi phải thu chủ hàng, phải trả nhà xe khi ePOD được xác nhận.
- `party.recompute_trust_score(organization_id)`.
- `geo.refresh_public_counts()`.

## 9. Phân quyền và RLS

- **Claims:** Custom Access Token Hook thêm vào JWT: `org_ids uuid[]` và `org_roles jsonb` (dạng `{"<org_id>": ["carrier_admin"]}`), lấy từ `party.memberships`.
- **Hàm trợ giúp** (schema `party`, `stable`, `security definer`, `search_path` cố định):
  - `party.current_org_ids() returns uuid[]`
  - `party.has_role(org_id uuid, roles text[]) returns boolean`
  - `party.is_ops() returns boolean` (ops, finance, super_admin)
- **Mẫu policy:** đọc khi doanh nghiệp nằm trong `unnest((select party.current_org_ids()))` hoặc `party.is_ops()`. Ghi trực tiếp từ client chỉ cho phép ở bảng không nhạy cảm (ví dụ hồ sơ xe ở trạng thái nháp); mọi thứ khác đi qua RPC.
- **Liên hệ:** `party.organization_contacts`, `listing.listing_stops.commune` và `listing.listing_stops.address_detail` không có policy đọc cho bên kia; chỉ lấy được qua `api.get_counterparty_contact` khi booking đã `confirmed` trở lên.
- **Storage:** bucket `epod`, `contracts`, `kyc` đều riêng tư; đường dẫn bắt đầu bằng `<organization_id>/...`; policy trên `storage.objects` kiểm tiền tố đó. Trả file bằng signed URL có hạn.
- **Kiểm thử bắt buộc (pgTAP, `supabase/tests/`):** với mỗi bảng, người của doanh nghiệp A không đọc và không ghi được dữ liệu doanh nghiệp B; người chưa có booking không đọc được liên hệ.

## 10. Sự kiện và Edge Functions

### Sự kiện trong `outbox.events`

| type | Phát khi | Ai xử lý |
|---|---|---|
| `listing.published` | đơn mở | `matching` |
| `offer.published` | xe trống mới (tay hoặc từ OS) | `matching` |
| `quote.submitted` | có báo giá | `notify-zalo` |
| `booking.otp_requested` | chấp nhận báo giá, hoặc gửi lại OTP | `notify-zalo` gọi `booking.issue_otp`. Payload chỉ `booking_id` và `side`, không có mã |
| `booking.confirmed` | hai bên xác nhận | `notify-zalo`, `os-connector` (đẩy đơn về OS) |
| `listing.reopened` | hủy hoặc hết hạn `pending_confirm` đưa đơn `booked` về `open` | `matching` |
| `trip.status_changed` | đổi trạng thái chuyến | `notify-zalo` |
| `epod.submitted` | tài xế gửi ePOD | `notify-zalo` |
| `epod.confirmed` | ePOD được xác nhận | ghi sổ (đã làm trong RPC), `notify-zalo` |
| `dispute.opened` | mở khiếu nại | `notify-zalo` (ops) |

Trigger trên `outbox.events` đẩy `id` vào hàng đợi pgmq `outbox`. Edge Function lấy việc, xử lý, đánh dấu `processed_at`. Xử lý phải **idempotent** (chạy lại cùng sự kiện không gây trùng).

### Edge Functions (`supabase/functions/`)

| Function | Việc |
|---|---|
| `matching` | Với đơn hoặc xe mới: tìm tối đa 20 ứng viên theo tuyến, loại xe, nhiệt độ, tải trọng, thời gian, điểm uy tín; ghi gợi ý; tạo việc thông báo |
| `notify-zalo` | Gửi tin Zalo ZNS theo mẫu; ghi lại kết quả gửi |
| `os-connector` | Nhận webhook từ UNITRAX OS (kiểm chữ ký HMAC): xe trống → `capacity.offers` (`source='os'`), vị trí → `trip.positions`, ePOD; nghe `booking.confirmed` để đẩy đơn về OS |
| `map-proxy` | Chuyển tiếp yêu cầu nền bản đồ, tìm đường, tra địa chỉ tới nhà cung cấp; giữ khóa API; cache tra địa chỉ |

### Việc định kỳ (pg_cron)

| Lịch | Việc |
|---|---|
| mỗi 5 phút | ePOD `submitted` quá 48 giờ, không khiếu nại → `auto_confirmed` |
| mỗi 15 phút | `geo.refresh_public_counts()` cho trang công khai |
| mỗi giờ | báo giá `submitted` quá `valid_until` → `expired`; booking `pending_confirm` quá 24 giờ → `cancelled`, báo giá `accepted` → `withdrawn`; đơn còn hạn thì `booked` → `open` và `listing.reopened`, đơn đã quá `expires_at` thì `expired`. Đơn `open` quá `expires_at` → `expired` vẫn thuộc lịch giờ này khi có hàm hết hạn đơn |
| 02:00 hằng ngày | tính lại điểm uy tín; xóa phân vùng `trip.positions` quá 90 ngày |

## 11. Tìm kiếm và bản đồ

- **Theo tuyến:** điểm lấy trong bán kính R mét của A và điểm giao trong bán kính R mét của B: `ST_DWithin(pickup_point, :a, :r_m)`. Có chỉ mục GiST trên mọi cột `geography`. R mặc định 30 km, tối đa 200 km. `limit` mặc định 20, tối đa 50, có `offset`. Sắp xếp: số `match_reasons` giảm dần, khoảng cách điểm lấy tăng dần, `created_at` giảm dần, rồi `id` tăng dần để hai dòng cùng thời điểm không đổi chỗ khi phân trang. Truy vấn tuyến phải dùng chỉ mục GiST và xong trong dưới 300 ms.
- **Tọa độ trả về:** `api.search_listings` và `api.search_offers` không trả tọa độ gốc. Chúng trả `pickup_province`, `dropoff_province`, `distance_km` và điểm đã `ST_SnapToGrid` 0.05 độ (khoảng 5 km). Không trả `commune`, số điện thoại, email, tên liên hệ.
- **Khung bản đồ:** lọc `ST_Intersects` với bbox; `api.map_listing_clusters` gộp theo tỉnh. Bbox rộng hơn lãnh thổ Việt Nam mở rộng (khoảng 17° kinh, 18° vĩ, gồm Hoàng Sa và Trường Sa) bị từ chối. Zoom cao hơn trả từng điểm là việc của cổng đã đăng nhập, không nằm trong hàm cụm.
- **Trang công khai:** đọc `geo.public_counts` (materialized view làm mới 15 phút): `province`, `kind` (`listing|offer`), `count`; ô có `count < 3` không trả.
- **Xếp hạng:** số `match_reasons` giảm dần, khoảng cách điểm lấy tăng dần, `created_at` giảm dần, `id` tăng dần. Khi đã có `party.trust_scores`, hạng mới nhân thêm điểm uy tín. Mục tiêu thời gian cho tìm theo tuyến là dưới 300 ms, có chỉ mục GiST.

## 12. Frontend

- TanStack Start + TanStack Query; style bằng Tailwind với token trong `@unitrax/ui/tokens.css`.
- Font Be Vietnam Pro. Navy `#0F294A`, cam `#F97316`, nút chính `#C2410C` chữ trắng. Responsive từ 360 px.
- Thiết kế tham chiếu ở `docs/design/`. Dựng đúng bố cục màn thiết kế, dùng component trong `packages/ui`.
- Gọi dữ liệu: đọc qua view `api.*`, ghi qua RPC `api.*`. Không gọi bảng trong schema nghiệp vụ.
- Kiểu dữ liệu lấy từ `@unitrax/shared` (sinh bằng `pnpm db:types`), kiểm đầu vào bằng zod trước khi gọi RPC.
- PWA tài xế: hàng đợi ePOD và vị trí trong IndexedDB khi mất mạng, tự gửi lại khi có mạng; ảnh nén trước khi tải.

## 13. Quy ước làm việc

- **Migration:** tạo bằng `supabase migration new <ten_ngan>`. Một migration một việc. Không sửa migration đã commit; sửa bằng migration mới.
- **Test:** mỗi migration có RPC hoặc policy mới phải kèm test pgTAP. Chạy `pnpm db:reset && pnpm db:test` trước khi commit.
- **Types:** sau mỗi migration chạy `pnpm db:types` và commit file sinh ra.
- **Đặt tên:** bảng số nhiều, snake_case; cột tiền hậu tố `_vnd`; cột thời điểm hậu tố `_at`; cột ngày hậu tố `_date` hoặc `_until`.
- **Seed:** `supabase/seed.sql` chỉ chứa dữ liệu giả (doanh nghiệp, xe, đơn mẫu trên các tuyến Hà Nội – TP.HCM, Hải Phòng – TP.HCM, Đà Lạt – Hà Nội).
- **Commit:** theo Conventional Commits (`feat(listing): …`, `fix(rls): …`).
- **Không bao giờ** chạy lệnh vào project production từ máy cá nhân hay từ Cursor.

## 14. Thuật ngữ

| Tiếng Việt | Trong code |
|---|---|
| Chủ hàng | shipper |
| Nhà vận tải, nhà xe | carrier |
| Đơn hàng đăng tìm xe | listing |
| Xe trống | offer (capacity) |
| Báo giá | quote |
| Chốt đơn | booking |
| Chuyến | trip |
| Biên bản giao nhận điện tử | epod |
| Sổ cái | ledger |
| Chiều về | backhaul |
| Hàng lạnh | reefer / cold chain |
| Khiếu nại | dispute |
| Điểm uy tín | trust score |
