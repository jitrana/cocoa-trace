// Supabase Edge Function: read-slip
// รับรูปใบรับซื้อจากแอป ส่งให้ Gemini อ่าน แล้วตอบกลับเป็นตาราง JSON
// คีย์ Gemini เก็บเป็น secret ฝั่งเซิร์ฟเวอร์ ไม่อยู่ในเว็บ และเรียกได้เฉพาะเจ้าหน้าที่ที่เข้าสู่ระบบแล้ว
import { createClient } from "npm:@supabase/supabase-js@2.119.2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "content-type": "application/json" } });

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "POST only" }, 405);

  // ตรวจว่าเป็นเจ้าหน้าที่ที่เข้าสู่ระบบ
  const auth = req.headers.get("Authorization") ?? "";
  const sb = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_ANON_KEY")!, {
    global: { headers: { Authorization: auth } },
  });
  const { data: { user } } = await sb.auth.getUser(auth.replace(/^Bearer\s+/i, ""));
  if (!user) return json({ error: "ต้องเข้าสู่ระบบก่อน" }, 401);

  const key = Deno.env.get("GEMINI_API_KEY");
  if (!key) return json({ error: "ยังไม่ได้ตั้ง GEMINI_API_KEY" }, 500);
  const model = Deno.env.get("GEMINI_MODEL") ?? "gemini-3.8-flash";

  let body: { image?: string; mime?: string; names?: string[] };
  try { body = await req.json(); } catch { return json({ error: "ข้อมูลไม่ถูกต้อง" }, 400); }
  const image = body.image ?? "";
  if (!image || image.length > 8_000_000) return json({ error: "ไม่มีรูปหรือรูปใหญ่เกินไป" }, 400);
  const names = (body.names ?? []).slice(0, 500).map(String).join(", ");

  const prompt = `ภาพนี้เป็นสมุดหรือใบรับซื้อโกโก้ (ฝักสดหรือเมล็ด) ภาษาไทย อาจเป็นลายมือ
ดึงทุกแถวที่เป็นรายการรับซื้อ ตอบเป็น JSON array เท่านั้น แต่ละรายการมีรูปแบบ:
{"name": ชื่อผู้ขายตามที่เขียน, "plot": รหัสแปลงถ้ามี เช่น P-0101-01 ไม่มีให้เป็น null, "kg": น้ำหนักเป็นตัวเลขกิโลกรัม อ่านไม่ออกให้เป็น null, "date": วันที่รูปแบบ YYYY-MM-DD แบบ ค.ศ. (ถ้าเขียนเป็น พ.ศ. ให้ลบ 543) ไม่มีให้เป็น null, "unsure": true ถ้าอ่านไม่ชัด}
ชื่อเกษตรกรที่ลงทะเบียนไว้ (ใช้ช่วยอ่านลายมือ แต่ห้ามเดาชื่อที่ไม่ได้เขียน): ${names}
ถ้าไม่ใช่ใบรับซื้อ ให้ตอบ []`;

  const r = await fetch(`https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent`, {
    method: "POST",
    headers: { "content-type": "application/json", "x-goog-api-key": key },
    body: JSON.stringify({
      contents: [{ parts: [{ inline_data: { mime_type: body.mime ?? "image/jpeg", data: image } }, { text: prompt }] }],
      generationConfig: { responseMimeType: "application/json", temperature: 0 },
    }),
  });
  const j = await r.json().catch(() => ({}));
  if (!r.ok) return json({ error: j?.error?.message ?? `AI ตอบกลับผิดพลาด (${r.status})` }, 502);

  const text = (j?.candidates?.[0]?.content?.parts ?? []).map((p: { text?: string }) => p.text ?? "").join("");
  let rows: unknown = [];
  try { rows = JSON.parse(text || "[]"); } catch { rows = []; }
  if (!Array.isArray(rows)) rows = (rows as { rows?: unknown[] })?.rows ?? [];
  return json({ rows });
});
