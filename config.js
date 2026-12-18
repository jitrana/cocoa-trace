// ตั้งค่าการเชื่อมต่อ Supabase (ดูขั้นตอนใน README.md)
// คีย์ anon / publishable เปิดเผยได้ตามการออกแบบของ Supabase ข้อมูลถูกป้องกันด้วย RLS ใน schema.sql
// ห้ามใส่ service_role key หรือ secret key ในไฟล์นี้เด็ดขาด
window.CONFIG = {
  SUPABASE_URL: 'NEXT_PUBLIC_SUPABASE_URL=https://jytqlibygfdrbhkodbwi.supabase.co',
  SUPABASE_ANON_KEY: 'Ysb_publishable_V00Ku7oKxtuFgmqtBwqkow_j6wPpaUH',
  // เปลี่ยนเป็น true หลังติดตั้ง Edge Function "read-slip" (ขั้นตอนที่ 6 ใน README)
  AI_ENABLED: false
};
