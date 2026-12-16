# UNITRAX Marketplace — Bước 1: Khung repo

Monorepo cho sàn UNITRAX: website công khai, 3 cổng (Khách hàng, Nhà vận tải, Control Tower) và PWA tài xế, chạy trên Supabase.

```
unitrax-marketplace/
├─ apps/web/           # TanStack Start (tạo ở mục 3 bên dưới)
├─ packages/ui/        # design tokens + component UNITRAX
├─ packages/shared/    # kiểu dữ liệu sinh từ Supabase, hằng số dùng chung
├─ supabase/           # migrations, functions, tests, seed (tạo ở mục 4)
├─ docs/               # kiến trúc, thiết kế, ADR
└─ scripts/            # tiện ích
```

## Làm theo thứ tự

### 1. Kiểm tra máy
```bash
./scripts/check-env.sh
```
Cần: Node 20 trở lên, pnpm, Docker Desktop (đang chạy), Supabase CLI, Git.

### 2. Mở bằng Cursor và khởi tạo Git
```bash
cursor .
git init && git add . && git commit -m "chore: khung repo UNITRAX Marketplace"
```

### 3. Tạo ứng dụng web bằng TanStack CLI
```bash
cd apps
npx @tanstack/cli create web
cd ..
```
Khi CLI hỏi: chọn **pnpm**, thêm add-on **TanStack Query** và **Tailwind**. Không chọn add-on đăng nhập hay database (sẽ dùng Supabase).

Sau đó trong `apps/web/package.json` thêm 2 dòng vào `dependencies`:
```json
"@unitrax/ui": "workspace:*",
"@unitrax/shared": "workspace:*"
```
và thêm `"typecheck": "tsc --noEmit"` vào `scripts`. Import token trong file CSS gốc của app:
```css
@import "@unitrax/ui/tokens.css";
```

### 4. Khởi tạo Supabase local
```bash
supabase init          # tạo thư mục supabase/ với config.toml
supabase start         # chạy Supabase đầy đủ trong Docker (lần đầu tải image, hơi lâu)
supabase status        # lấy API URL và anon key
```
Chép `.env.example` thành `apps/web/.env.local`, điền `VITE_SUPABASE_ANON_KEY` từ `supabase status`.

Tạo sẵn các thư mục mà các bước sau dùng:
```bash
mkdir -p supabase/tests supabase/functions
```

### 5. Cài đặt và chạy thử
```bash
pnpm install
pnpm dev               # mở http://localhost:3000
```

### 6. Liên kết project Supabase dev (trên Cloud)
```bash
supabase login
supabase link --project-ref <ref-của-unitrax-dev>
```
Chỉ liên kết project **dev**. Không link production vào máy cá nhân.

### 7. Commit
```bash
git add . && git commit -m "chore: thêm apps/web và supabase local"
```

## Xong Bước 1 khi
- [ ] `pnpm dev` mở được trang mặc định của TanStack Start
- [ ] `supabase status` hiện đủ API URL, DB URL, Studio URL
- [ ] Studio local mở được tại http://127.0.0.1:54323
- [ ] Repo đã có 2 commit, không có file `.env` nào bị commit

## Câu lệnh nhờ Cursor kiểm tra Bước 1
Dán vào Cursor (chế độ Agent):

> Kiểm tra repo này đã hoàn thành Bước 1 theo README chưa: workspace pnpm nhận đủ apps/web, packages/ui, packages/shared; apps/web import được @unitrax/ui/tokens.css; supabase/config.toml tồn tại; .gitignore chặn mọi file .env. Liệt kê chỗ thiếu và sửa, không thêm tính năng mới.

## Bước 2

Đã có nguồn sự thật ở `docs/architecture.md`, hướng dẫn agent ở `AGENTS.md`, và bộ quy tắc chính thức trong `.cursor/rules/`. Đọc các file đó trước khi viết migration đầu tiên. Chưa có bảng hay RPC trong Bước 2.
