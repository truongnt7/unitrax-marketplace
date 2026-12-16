# Hướng dẫn cho AI agent

Dự án: sàn UNITRAX Marketplace (Supabase + TanStack Start).

1. Đọc `docs/architecture.md` trước mọi thay đổi có ý nghĩa.
2. Quy tắc chi tiết nằm trong `.cursor/rules/` (00-project luôn áp dụng; các file khác theo thư mục đang sửa).
3. Đưa kế hoạch trước khi sửa từ 2 file trở lên; dừng và hỏi khi mâu thuẫn với kiến trúc.
4. Trước khi commit: `pnpm db:reset && pnpm db:test && pnpm typecheck && pnpm lint`.
