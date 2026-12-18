-- Cocoa Trace: โครงสร้างฐานข้อมูล
-- วิธีใช้: Supabase → SQL Editor → New query → วางทั้งไฟล์ → Run (รันซ้ำได้ ไม่ลบข้อมูลเดิม)

-- ทะเบียนเกษตรกร
create table if not exists public.farmers (
  id         text primary key,                 -- F-0101
  name       text not null,
  village    text,
  created_at timestamptz not null default now()
);

-- ทะเบียนแปลง (หนึ่งแปลงหนึ่งบัตร QR)
create table if not exists public.plots (
  id      text primary key,                    -- P-0101-01
  farmer  text not null references public.farmers(id),
  village text,
  area    numeric,                             -- ไร่
  lat     double precision,
  lng     double precision,
  eudr    text not null default 'pending' check (eudr in ('pass','pending','fail')),
  note    text default ''
);

-- รุ่นฝักสด (หนึ่งการรับซื้อ = หนึ่งรุ่น E หรือ N)
create table if not exists public.purchases (
  id      text primary key,                    -- E-2569-001 / N-2569-001 (ออฟไลน์จะมีรหัสเครื่องต่อท้าย)
  plot    text references public.plots(id),    -- null = ไม่ทราบแปลง (Non-EUDR)
  farmer  text references public.farmers(id),
  date    date not null default current_date,
  harvest date,
  pod_kg  numeric not null check (pod_kg > 0),
  pods    integer,
  eudr    boolean not null,
  staff   text,
  note    text,
  src     text,
  dry     text,                                -- รุ่นเมล็ดแห้งที่รุ่นนี้ถูกรวมเข้าไป
  at      timestamptz not null default now()
);

-- รุ่นเมล็ดแห้ง (รวมหลายรุ่นฝักสด)
create table if not exists public.drylots (
  id         text primary key,                 -- DE-2569-001 / DN-2569-001
  inputs     text[] not null,
  pod_kg     numeric,
  wet_kg     numeric,
  start      date,
  dry_kg     numeric,
  moist      numeric,
  status     text,
  export_lot text,
  eudr       boolean not null,
  at         timestamptz not null default now()
);

-- เกณฑ์ (มีแถวเดียว)
create table if not exists public.settings (
  id        int primary key default 1 check (id = 1),
  moist_max numeric not null default 7,
  r_min     numeric not null default 30,
  r_max     numeric not null default 45
);
insert into public.settings (id) values (1) on conflict do nothing;

-- กฎข้อเดียวบังคับที่ฐานข้อมูลด้วย: รุ่น E ต้องมาจากแปลงที่ผ่าน และรุ่น DE ห้ามมีรุ่น N ปน
create or replace function public.check_eudr_rules() returns trigger
language plpgsql as $$
begin
  -- upsert ของแถวเดิม (เช่น ผูกรุ่นเข้ารุ่นเมล็ดแห้ง) ไม่ต้องตรวจซ้ำ
  if tg_table_name = 'purchases' and exists (select 1 from public.purchases x where x.id = new.id) then return new; end if;
  if tg_table_name = 'drylots' and exists (select 1 from public.drylots x where x.id = new.id) then return new; end if;
  if tg_table_name = 'purchases' and new.eudr then
    if new.plot is null or not exists (select 1 from public.plots p where p.id = new.plot and p.eudr = 'pass') then
      raise exception 'รุ่น % ตั้งเป็น EUDR ไม่ได้ เพราะแปลงไม่ผ่านหรือไม่ทราบแปลง', new.id;
    end if;
  end if;
  if tg_table_name = 'drylots' and new.eudr then
    if exists (select 1 from public.purchases u where u.id = any(new.inputs) and not u.eudr) then
      raise exception 'รุ่น % มีรุ่นฝักสด Non-EUDR ปน จึงเป็น DE ไม่ได้', new.id;
    end if;
  end if;
  return new;
end $$;

drop trigger if exists purchases_rules on public.purchases;
create trigger purchases_rules before insert on public.purchases
  for each row execute function public.check_eudr_rules();
drop trigger if exists drylots_rules on public.drylots;
create trigger drylots_rules before insert on public.drylots
  for each row execute function public.check_eudr_rules();

-- บันทึกประวัติการแก้ไข (ใคร แก้อะไร เมื่อไร) ใช้เป็นหลักฐานตอนตรวจสอบ
create table if not exists public.audit_log (
  id      bigserial primary key,
  tbl     text not null,
  row_id  text,
  action  text not null,
  by_user uuid default auth.uid(),
  at      timestamptz not null default now(),
  data    jsonb
);

create or replace function public.write_audit() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.audit_log (tbl, row_id, action, by_user, data)
  values (tg_table_name,
          coalesce(to_jsonb(new)->>'id', to_jsonb(old)->>'id'),
          tg_op, auth.uid(),
          case when tg_op = 'DELETE' then to_jsonb(old) else to_jsonb(new) end);
  return coalesce(new, old);
end $$;

do $$
declare t text;
begin
  foreach t in array array['farmers','plots','purchases','drylots','settings'] loop
    execute format('drop trigger if exists %I_audit on public.%I', t, t);
    execute format('create trigger %I_audit after insert or update or delete on public.%I for each row execute function public.write_audit()', t, t);
  end loop;
end $$;

-- สิทธิ์: เฉพาะเจ้าหน้าที่ที่เข้าสู่ระบบแล้วเท่านั้นที่อ่าน/เขียนได้ คนที่มีแค่ลิงก์เว็บอ่านข้อมูลไม่ได้
do $$
declare t text;
begin
  foreach t in array array['farmers','plots','purchases','drylots','settings'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists staff_all on public.%I', t);
    execute format('create policy staff_all on public.%I for all to authenticated using (true) with check (true)', t);
  end loop;
end $$;

alter table public.audit_log enable row level security;
drop policy if exists staff_read on public.audit_log;
create policy staff_read on public.audit_log for select to authenticated using (true);

-- ไม่ให้ลบรุ่นรับซื้อและรุ่นเมล็ดแห้ง (แก้ได้ แต่ลบไม่ได้ ประวัติจะได้ไม่หาย)
drop policy if exists staff_all on public.purchases;
drop policy if exists staff_rw on public.purchases;
drop policy if exists staff_ins on public.purchases;
drop policy if exists staff_upd on public.purchases;
create policy staff_rw on public.purchases for select to authenticated using (true);
create policy staff_ins on public.purchases for insert to authenticated with check (true);
create policy staff_upd on public.purchases for update to authenticated using (true) with check (true);
drop policy if exists staff_all on public.drylots;
drop policy if exists staff_rw on public.drylots;
drop policy if exists staff_ins on public.drylots;
drop policy if exists staff_upd on public.drylots;
create policy staff_rw on public.drylots for select to authenticated using (true);
create policy staff_ins on public.drylots for insert to authenticated with check (true);
create policy staff_upd on public.drylots for update to authenticated using (true) with check (true);

-- เปิด Realtime ให้ทุกเครื่องเห็นข้อมูลใหม่ทันที
do $$
declare t text;
begin
  foreach t in array array['farmers','plots','purchases','drylots','settings'] loop
    if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t) then
      execute format('alter publication supabase_realtime add table public.%I', t);
    end if;
  end loop;
end $$;
