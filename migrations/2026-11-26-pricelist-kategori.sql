-- =====================================================================
-- STP PARTS - MIGRASI 2026-11-26: Pricelist (harga jual) & Kategori / Sub-Kategori
-- Cara pakai: Supabase > SQL Editor > New query > tempel SEMUA isi file ini > Run
-- Aman dijalankan ulang. Tidak mengubah / menghapus data yang sudah ada.
-- =====================================================================

-- 1) PRICELIST: harga jual per part number --------------------------------------------
create table if not exists public.pricelist (
  kode_norm text primary key,          -- part number huruf besar, tanpa spasi di ujung (kunci cocok ke stok & penjualan)
  kode      text,
  nama      text,
  harga     numeric,
  satuan    text,
  mata_uang text,
  berlaku   date
);
create table if not exists public.pricelist_meta (
  id        integer primary key default 1 check (id = 1),
  file      text,
  synced_at timestamptz not null default now(),
  items     integer,
  synced_by uuid default auth.uid()
);

create or replace function public.replace_pricelist(p_reset boolean, p_rows jsonb) returns integer
language plpgsql security definer set search_path = public as $$
declare n integer;
begin
  if not public.can_write() then raise exception 'tidak diizinkan'; end if;
  if p_reset then delete from public.pricelist where true; end if;
  insert into public.pricelist (kode_norm, kode, nama, harga, satuan, mata_uang, berlaku)
  select x.kode_norm, x.kode, x.nama, x.harga, x.satuan, x.mata_uang, x.berlaku
  from jsonb_to_recordset(p_rows) as x(kode_norm text, kode text, nama text, harga numeric, satuan text, mata_uang text, berlaku date)
  on conflict (kode_norm) do update set kode = excluded.kode, nama = excluded.nama, harga = excluded.harga,
    satuan = excluded.satuan, mata_uang = excluded.mata_uang, berlaku = excluded.berlaku;
  get diagnostics n = row_count;
  return n;
end; $$;

-- 2) KATEGORI & SUB-KATEGORI (perampingan) ------------------------------------------------
-- key_type 'part'     : berlaku untuk satu part number (prioritas utama)
-- key_type 'kategori' : berlaku untuk semua part dengan kategori Accurate tersebut
create table if not exists public.category_map (
  key_type     text not null check (key_type in ('part','kategori')),
  key_norm     text not null,
  key_text     text,
  kategori     text not null,
  sub_kategori text,
  primary key (key_type, key_norm)
);
create table if not exists public.category_meta (
  id            integer primary key default 1 check (id = 1),
  file          text,
  synced_at     timestamptz not null default now(),
  items         integer,
  rows_part     integer,
  rows_kategori integer,
  synced_by     uuid default auth.uid()
);

create or replace function public.replace_category_map(p_reset boolean, p_rows jsonb) returns integer
language plpgsql security definer set search_path = public as $$
declare n integer;
begin
  if not public.can_write() then raise exception 'tidak diizinkan'; end if;
  if p_reset then delete from public.category_map where true; end if;
  insert into public.category_map (key_type, key_norm, key_text, kategori, sub_kategori)
  select x.key_type, x.key_norm, x.key_text, x.kategori, x.sub_kategori
  from jsonb_to_recordset(p_rows) as x(key_type text, key_norm text, key_text text, kategori text, sub_kategori text)
  on conflict (key_type, key_norm) do update set key_text = excluded.key_text, kategori = excluded.kategori, sub_kategori = excluded.sub_kategori;
  get diagnostics n = row_count;
  return n;
end; $$;

-- 3) KEAMANAN: semua pengguna yang login boleh membaca; menulis hanya admin/editor ------
alter table public.pricelist      enable row level security;
alter table public.pricelist_meta enable row level security;
alter table public.category_map   enable row level security;
alter table public.category_meta  enable row level security;

drop policy if exists p_pl_sel  on public.pricelist;
drop policy if exists p_plm_sel on public.pricelist_meta;
drop policy if exists p_plm_ins on public.pricelist_meta;
drop policy if exists p_plm_upd on public.pricelist_meta;
create policy p_pl_sel  on public.pricelist      for select to authenticated using (true);
create policy p_plm_sel on public.pricelist_meta for select to authenticated using (true);
create policy p_plm_ins on public.pricelist_meta for insert to authenticated with check (public.can_write());
create policy p_plm_upd on public.pricelist_meta for update to authenticated using (public.can_write()) with check (public.can_write());

drop policy if exists p_cm_sel  on public.category_map;
drop policy if exists p_cmm_sel on public.category_meta;
drop policy if exists p_cmm_ins on public.category_meta;
drop policy if exists p_cmm_upd on public.category_meta;
create policy p_cm_sel  on public.category_map  for select to authenticated using (true);
create policy p_cmm_sel on public.category_meta for select to authenticated using (true);
create policy p_cmm_ins on public.category_meta for insert to authenticated with check (public.can_write());
create policy p_cmm_upd on public.category_meta for update to authenticated using (public.can_write()) with check (public.can_write());

revoke all on public.pricelist, public.pricelist_meta, public.category_map, public.category_meta from anon;
grant select                 on public.pricelist      to authenticated;
grant select, insert, update on public.pricelist_meta to authenticated;
grant select                 on public.category_map   to authenticated;
grant select, insert, update on public.category_meta  to authenticated;
revoke execute on function public.replace_pricelist(boolean, jsonb)    from public, anon;
revoke execute on function public.replace_category_map(boolean, jsonb) from public, anon;
grant execute on function public.replace_pricelist(boolean, jsonb)    to authenticated;
grant execute on function public.replace_category_map(boolean, jsonb) to authenticated;

-- 4) Muat ulang cache API agar tabel baru langsung terbaca aplikasi
notify pgrst, 'reload schema';
-- SELESAI.
