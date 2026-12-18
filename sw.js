// เก็บไฟล์แอปไว้ในเครื่อง เพื่อให้เปิดแอปได้แม้ไม่มีสัญญาณ (ข้อมูลยังส่งผ่าน Supabase ตามปกติ)
const C='cocoa-trace-v1';
const SHELL=['./','./index.html','./config.js','./manifest.json','./icon-192.png',
 'https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2.119.2/dist/umd/supabase.js',
 'https://cdn.jsdelivr.net/npm/qrcode-generator@1.4.4/qrcode.js',
 'https://cdn.jsdelivr.net/npm/jsqr@1.4.0/dist/jsQR.js'];
self.addEventListener('install',e=>e.waitUntil(caches.open(C).then(c=>c.addAll(SHELL)).then(()=>self.skipWaiting())));
self.addEventListener('activate',e=>e.waitUntil(caches.keys().then(ks=>Promise.all(ks.filter(k=>k!==C).map(k=>caches.delete(k)))).then(()=>self.clients.claim())));
self.addEventListener('fetch',e=>{
  const u=new URL(e.request.url);
  if(e.request.method!=='GET'||u.hostname.endsWith('.supabase.co')||u.hostname.endsWith('.supabase.in'))return;
  e.respondWith(fetch(e.request).then(r=>{if(r.ok||r.type==='opaque'){const cp=r.clone();caches.open(C).then(c=>c.put(e.request,cp))}return r}).catch(()=>caches.match(e.request,{ignoreSearch:true})));
});
