#!/usr/bin/env bash
# Kiểm tra máy đã đủ công cụ cho Bước 1.
set -u
ok=1
for c in node pnpm docker supabase git; do
  if command -v "$c" >/dev/null 2>&1; then
    printf "✓ %-9s %s\n" "$c" "$($c --version 2>/dev/null | head -n1)"
  else
    printf "✗ %-9s CHƯA CÀI\n" "$c"; ok=0
  fi
done
docker info >/dev/null 2>&1 || { echo "✗ Docker chưa chạy: mở Docker Desktop trước khi chạy supabase start"; ok=0; }
[ "$ok" = 1 ] && echo "Đủ công cụ." || exit 1
