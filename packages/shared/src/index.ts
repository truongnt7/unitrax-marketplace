// Kiểu dữ liệu sinh từ Supabase: chạy `pnpm db:types` sau mỗi migration.
export * from './database.types';

// Vai trò người dùng trong một doanh nghiệp (khớp bảng memberships ở Bước 3).
export const ROLES = ['shipper_admin', 'shipper_member', 'carrier_admin', 'dispatcher', 'driver', 'ops', 'finance', 'super_admin'] as const;
export type Role = (typeof ROLES)[number];
