-- POS Kasir Supabase Schema, RLS Policies, and RPC Functions
-- Jalankan file ini di Supabase SQL Editor.

-- 1. TABLES

CREATE TABLE IF NOT EXISTS public.profiles (
  id uuid NOT NULL,
  username text NOT NULL,
  nama text NOT NULL,
  role text NOT NULL CHECK (role = ANY (ARRAY['admin'::text, 'kasir'::text])),
  is_active boolean NOT NULL DEFAULT true,
  CONSTRAINT profiles_pkey PRIMARY KEY (id),
  CONSTRAINT profiles_id_fkey FOREIGN KEY (id) REFERENCES auth.users(id) ON DELETE CASCADE
);

CREATE UNIQUE INDEX IF NOT EXISTS profiles_username_lower_uidx
  ON public.profiles (lower(username));

CREATE TABLE IF NOT EXISTS public.menu (
  id bigint GENERATED ALWAYS AS IDENTITY NOT NULL,
  nama text NOT NULL CHECK (btrim(nama) <> ''::text),
  harga bigint NOT NULL CHECK (harga >= 0),
  deskripsi text NOT NULL DEFAULT ''::text,
  gambar_url text NOT NULL DEFAULT ''::text,
  is_active boolean NOT NULL DEFAULT true,
  CONSTRAINT menu_pkey PRIMARY KEY (id)
);

ALTER TABLE public.menu
  ADD COLUMN IF NOT EXISTS gambar_url text NOT NULL DEFAULT ''::text;

CREATE TABLE IF NOT EXISTS public.customer (
  id bigint GENERATED ALWAYS AS IDENTITY NOT NULL,
  nama text NOT NULL CHECK (nama = btrim(nama) AND nama <> ''::text),
  CONSTRAINT customer_pkey PRIMARY KEY (id)
);

CREATE UNIQUE INDEX IF NOT EXISTS customer_nama_lower_uidx
  ON public.customer (lower(nama));

CREATE TABLE IF NOT EXISTS public.shift_kasir (
  id bigint GENERATED ALWAYS AS IDENTITY NOT NULL,
  kasir_id uuid NOT NULL,
  status text NOT NULL DEFAULT 'open'::text CHECK (status = ANY (ARRAY['open'::text, 'closed'::text])),
  modal_awal bigint NOT NULL CHECK (modal_awal >= 0),
  antrian_terakhir integer NOT NULL DEFAULT 0,
  cash_seharusnya bigint,
  uang_fisik bigint,
  selisih bigint,
  catatan_selisih text,
  dibuka_pada timestamp with time zone NOT NULL DEFAULT now(),
  ditutup_pada timestamp with time zone,
  CONSTRAINT shift_kasir_pkey PRIMARY KEY (id),
  CONSTRAINT shift_kasir_kasir_id_fkey FOREIGN KEY (kasir_id) REFERENCES public.profiles(id)
);

ALTER TABLE public.shift_kasir
  ADD COLUMN IF NOT EXISTS catatan_selisih text;

CREATE UNIQUE INDEX IF NOT EXISTS shift_kasir_one_open_per_kasir_uidx
  ON public.shift_kasir (kasir_id)
  WHERE status = 'open'::text;

CREATE TABLE IF NOT EXISTS public.mutasi_kas (
  id bigint GENERATED ALWAYS AS IDENTITY NOT NULL,
  shift_id bigint NOT NULL,
  kasir_id uuid NOT NULL,
  nominal bigint NOT NULL CHECK (nominal <> 0),
  alasan text NOT NULL CHECK (btrim(alasan) <> ''::text),
  dibuat_pada timestamp with time zone NOT NULL DEFAULT now(),
  CONSTRAINT mutasi_kas_pkey PRIMARY KEY (id),
  CONSTRAINT mutasi_kas_shift_id_fkey FOREIGN KEY (shift_id) REFERENCES public.shift_kasir(id) ON DELETE CASCADE,
  CONSTRAINT mutasi_kas_kasir_id_fkey FOREIGN KEY (kasir_id) REFERENCES public.profiles(id)
);

-- Keep the signed amount so deposits increase expected cash and withdrawals reduce it.
ALTER TABLE public.mutasi_kas
  DROP CONSTRAINT IF EXISTS mutasi_kas_nominal_check;
ALTER TABLE public.mutasi_kas
  ADD CONSTRAINT mutasi_kas_nominal_check CHECK (nominal <> 0);

CREATE TABLE IF NOT EXISTS public.transaksi (
  id bigint GENERATED ALWAYS AS IDENTITY NOT NULL,
  request_id uuid NOT NULL UNIQUE,
  shift_id bigint NOT NULL,
  kasir_id uuid NOT NULL,
  customer_id bigint,
  no_antrian integer NOT NULL,
  total bigint NOT NULL,
  metode text NOT NULL CHECK (metode = ANY (ARRAY['cash'::text, 'qris'::text])),
  uang_diterima bigint NOT NULL,
  kembalian bigint NOT NULL,
  status text NOT NULL DEFAULT 'selesai'::text CHECK (status = ANY (ARRAY['selesai'::text, 'void'::text])),
  alasan_void text,
  void_oleh uuid,
  void_pada timestamp with time zone,
  dibuat_pada timestamp with time zone NOT NULL DEFAULT now(),
  CONSTRAINT transaksi_pkey PRIMARY KEY (id),
  CONSTRAINT transaksi_shift_id_fkey FOREIGN KEY (shift_id) REFERENCES public.shift_kasir(id),
  CONSTRAINT transaksi_kasir_id_fkey FOREIGN KEY (kasir_id) REFERENCES public.profiles(id),
  CONSTRAINT transaksi_customer_id_fkey FOREIGN KEY (customer_id) REFERENCES public.customer(id),
  CONSTRAINT transaksi_void_oleh_fkey FOREIGN KEY (void_oleh) REFERENCES public.profiles(id)
);

CREATE INDEX IF NOT EXISTS transaksi_shift_id_idx ON public.transaksi (shift_id);
CREATE INDEX IF NOT EXISTS transaksi_dibuat_pada_idx ON public.transaksi (dibuat_pada DESC);

CREATE TABLE IF NOT EXISTS public.transaksi_detail (
  id bigint GENERATED ALWAYS AS IDENTITY NOT NULL,
  transaksi_id bigint NOT NULL,
  menu_id bigint NOT NULL,
  nama_menu_snapshot text NOT NULL,
  harga_snapshot bigint NOT NULL,
  qty integer NOT NULL CHECK (qty > 0),
  note text NOT NULL DEFAULT ''::text,
  tipe_pesanan text NOT NULL CHECK (tipe_pesanan = ANY (ARRAY['dine_in'::text, 'takeaway'::text])),
  CONSTRAINT transaksi_detail_pkey PRIMARY KEY (id),
  CONSTRAINT transaksi_detail_transaksi_id_fkey FOREIGN KEY (transaksi_id) REFERENCES public.transaksi(id) ON DELETE CASCADE,
  CONSTRAINT transaksi_detail_menu_id_fkey FOREIGN KEY (menu_id) REFERENCES public.menu(id)
);

CREATE INDEX IF NOT EXISTS transaksi_detail_transaksi_id_idx
  ON public.transaksi_detail (transaksi_id);

-- 2. HELPER FUNCTIONS (SECURITY DEFINER to avoid recursive RLS)

CREATE OR REPLACE FUNCTION public.is_active_staff()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.profiles
    WHERE id = auth.uid()
      AND is_active = true
  );

$$;

CREATE OR REPLACE FUNCTION public.is_active_admin()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.profiles
    WHERE id = auth.uid()
      AND role = 'admin'
      AND is_active = true
  );
$$;

-- 3. ROW LEVEL SECURITY

ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.menu ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.customer ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.shift_kasir ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.mutasi_kas ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.transaksi ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.transaksi_detail ENABLE ROW LEVEL SECURITY;

-- profiles policies
DROP POLICY IF EXISTS profiles_select_own ON public.profiles;
CREATE POLICY profiles_select_own ON public.profiles
  FOR SELECT TO authenticated
  USING (id = auth.uid());

DROP POLICY IF EXISTS profiles_select_admin ON public.profiles;
CREATE POLICY profiles_select_admin ON public.profiles
  FOR SELECT TO authenticated
  USING (public.is_active_admin());

DROP POLICY IF EXISTS profiles_update_admin ON public.profiles;
CREATE POLICY profiles_update_admin ON public.profiles
  FOR UPDATE TO authenticated
  USING (public.is_active_admin())
  WITH CHECK (public.is_active_admin());

-- menu policies
DROP POLICY IF EXISTS menu_select_staff ON public.menu;
CREATE POLICY menu_select_staff ON public.menu
  FOR SELECT TO authenticated
  USING (public.is_active_staff());

DROP POLICY IF EXISTS menu_insert_admin ON public.menu;
CREATE POLICY menu_insert_admin ON public.menu
  FOR INSERT TO authenticated
  WITH CHECK (public.is_active_admin());

DROP POLICY IF EXISTS menu_update_admin ON public.menu;
CREATE POLICY menu_update_admin ON public.menu
  FOR UPDATE TO authenticated
  USING (public.is_active_admin())
  WITH CHECK (public.is_active_admin());

-- customer policies
DROP POLICY IF EXISTS customer_select_staff ON public.customer;
CREATE POLICY customer_select_staff ON public.customer
  FOR SELECT TO authenticated
  USING (public.is_active_staff());

DROP POLICY IF EXISTS customer_insert_staff ON public.customer;
CREATE POLICY customer_insert_staff ON public.customer
  FOR INSERT TO authenticated
  WITH CHECK (public.is_active_staff());

-- shift_kasir policies (writes go through RPC)
DROP POLICY IF EXISTS shift_select_own_or_admin ON public.shift_kasir;
CREATE POLICY shift_select_own_or_admin ON public.shift_kasir
  FOR SELECT TO authenticated
  USING (
    public.is_active_admin()
    OR (public.is_active_staff() AND kasir_id = auth.uid())
  );

-- mutasi_kas policies (writes go through RPC)
DROP POLICY IF EXISTS mutasi_kas_select_own_or_admin ON public.mutasi_kas;
CREATE POLICY mutasi_kas_select_own_or_admin ON public.mutasi_kas
  FOR SELECT TO authenticated
  USING (
    public.is_active_admin()
    OR (public.is_active_staff() AND kasir_id = auth.uid())
  );

-- transaksi policies (writes go through RPC)
DROP POLICY IF EXISTS transaksi_select_own_or_admin ON public.transaksi;
CREATE POLICY transaksi_select_own_or_admin ON public.transaksi
  FOR SELECT TO authenticated
  USING (
    public.is_active_admin()
    OR (public.is_active_staff() AND kasir_id = auth.uid())
  );

-- transaksi_detail policies (writes go through RPC)
DROP POLICY IF EXISTS transaksi_detail_select_own_or_admin ON public.transaksi_detail;
CREATE POLICY transaksi_detail_select_own_or_admin ON public.transaksi_detail
  FOR SELECT TO authenticated
  USING (
    public.is_active_admin()
    OR EXISTS (
      SELECT 1
      FROM public.transaksi t
      WHERE t.id = transaksi_detail.transaksi_id
        AND t.kasir_id = auth.uid()
        AND public.is_active_staff()
    )
  );

-- 4. RPC FUNCTIONS
-- Hapus fungsi RPC lama (jika sudah pernah dibuat dengan nama/tipe parameter berbeda)
DO $$
DECLARE
  r record;
BEGIN
  FOR r IN
    SELECT p.oid::regprocedure AS sig
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.proname IN (
        'buka_shift',
        'tambah_cash_shift',
        'tutup_shift',
        'simpan_transaksi',
        'void_transaksi',
        'set_menu_active'
      )
  LOOP
    EXECUTE 'DROP FUNCTION ' || r.sig;
  END LOOP;
END $$;

CREATE OR REPLACE FUNCTION public.buka_shift(p_modal_awal bigint)
RETURNS public.shift_kasir
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_profile public.profiles;
  v_existing public.shift_kasir;
  v_shift public.shift_kasir;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Unauthorized: user belum login.';
  END IF;

  SELECT * INTO v_profile
  FROM public.profiles
  WHERE id = v_uid;

  IF NOT FOUND OR NOT v_profile.is_active THEN
    RAISE EXCEPTION 'Akun tidak aktif atau profil tidak ditemukan.';
  END IF;

  IF p_modal_awal IS NULL OR p_modal_awal < 0 THEN
    RAISE EXCEPTION 'Modal awal harus bernilai >= 0.';
  END IF;

  SELECT * INTO v_existing
  FROM public.shift_kasir
  WHERE kasir_id = v_uid AND status = 'open'
  LIMIT 1;

  IF FOUND THEN
    RETURN v_existing;
  END IF;

  INSERT INTO public.shift_kasir (kasir_id, modal_awal)
  VALUES (v_uid, p_modal_awal)
  RETURNING * INTO v_shift;

  RETURN v_shift;
END;
$$;

CREATE OR REPLACE FUNCTION public.tambah_cash_shift(
  p_shift_id bigint,
  p_nominal bigint,
  p_alasan text
)
RETURNS public.mutasi_kas
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_profile public.profiles;
  v_shift public.shift_kasir;
  v_reason text := btrim(coalesce(p_alasan, ''));
  v_row public.mutasi_kas;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Unauthorized: user belum login.';
  END IF;

  SELECT * INTO v_profile
  FROM public.profiles
  WHERE id = v_uid;

  IF NOT FOUND OR NOT v_profile.is_active THEN
    RAISE EXCEPTION 'Akun tidak aktif.';
  END IF;

  IF p_nominal IS NULL OR p_nominal <= 0 THEN
    RAISE EXCEPTION 'Nominal tambahan cash harus lebih dari 0.';
  END IF;

  IF v_reason = '' THEN
    RAISE EXCEPTION 'Alasan tambahan cash wajib diisi.';
  END IF;

  SELECT * INTO v_shift
  FROM public.shift_kasir
  WHERE id = p_shift_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Shift tidak ditemukan.';
  END IF;

  IF v_shift.status <> 'open' THEN
    RAISE EXCEPTION 'Shift sudah ditutup.';
  END IF;

  IF v_shift.kasir_id <> v_uid THEN
    RAISE EXCEPTION 'Tidak berhak mengubah kas shift kasir lain.';
  END IF;

  INSERT INTO public.mutasi_kas (shift_id, kasir_id, nominal, alasan)
  VALUES (p_shift_id, v_uid, p_nominal, v_reason)
  RETURNING * INTO v_row;

  RETURN v_row;
END;
$$;

CREATE OR REPLACE FUNCTION public.keluar_cash_shift(
  p_shift_id bigint,
  p_nominal bigint,
  p_alasan text
)
RETURNS public.mutasi_kas
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_profile public.profiles;
  v_shift public.shift_kasir;
  v_reason text := btrim(coalesce(p_alasan, ''));
  v_balance bigint;
  v_row public.mutasi_kas;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Unauthorized: user belum login.';
  END IF;

  SELECT * INTO v_profile FROM public.profiles WHERE id = v_uid;
  IF NOT FOUND OR NOT v_profile.is_active THEN
    RAISE EXCEPTION 'Akun tidak aktif.';
  END IF;
  IF p_nominal IS NULL OR p_nominal <= 0 THEN
    RAISE EXCEPTION 'Nominal pengeluaran harus lebih dari 0.';
  END IF;
  IF v_reason = '' THEN
    RAISE EXCEPTION 'Alasan pengeluaran wajib diisi.';
  END IF;

  SELECT * INTO v_shift FROM public.shift_kasir
  WHERE id = p_shift_id FOR UPDATE;
  IF NOT FOUND OR v_shift.status <> 'open' THEN
    RAISE EXCEPTION 'Shift tidak ditemukan atau sudah ditutup.';
  END IF;
  IF v_shift.kasir_id <> v_uid THEN
    RAISE EXCEPTION 'Tidak berhak mengubah kas shift kasir lain.';
  END IF;

  SELECT v_shift.modal_awal
    + coalesce((SELECT sum(total) FROM public.transaksi
                WHERE shift_id = p_shift_id AND status = 'selesai' AND metode = 'cash'), 0)
    + coalesce((SELECT sum(nominal) FROM public.mutasi_kas
                WHERE shift_id = p_shift_id), 0)
  INTO v_balance;
  IF p_nominal > v_balance THEN
    RAISE EXCEPTION 'Pengeluaran melebihi saldo cash yang tersedia.';
  END IF;

  INSERT INTO public.mutasi_kas (shift_id, kasir_id, nominal, alasan)
  VALUES (p_shift_id, v_uid, -p_nominal, v_reason)
  RETURNING * INTO v_row;
  RETURN v_row;
END;
$$;

DROP FUNCTION IF EXISTS public.tutup_shift(bigint, bigint);

CREATE OR REPLACE FUNCTION public.tutup_shift(
  p_shift_id bigint,
  p_uang_fisik bigint,
  p_catatan_selisih text
)
RETURNS public.shift_kasir
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_profile public.profiles;
  v_shift public.shift_kasir;
  v_cash_sales bigint := 0;
  v_cash_added bigint := 0;
  v_expected bigint := 0;
  v_diff bigint := 0;
  v_reason text := btrim(coalesce(p_catatan_selisih, ''));
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Unauthorized: user belum login.';
  END IF;

  SELECT * INTO v_profile
  FROM public.profiles
  WHERE id = v_uid;

  IF NOT FOUND OR NOT v_profile.is_active THEN
    RAISE EXCEPTION 'Akun tidak aktif.';
  END IF;

  IF p_uang_fisik IS NULL OR p_uang_fisik < 0 THEN
    RAISE EXCEPTION 'Uang fisik harus bernilai >= 0.';
  END IF;

  SELECT * INTO v_shift
  FROM public.shift_kasir
  WHERE id = p_shift_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Shift tidak ditemukan.';
  END IF;

  IF v_shift.kasir_id <> v_uid AND v_profile.role <> 'admin' THEN
    RAISE EXCEPTION 'Tidak berhak menutup shift ini.';
  END IF;

  IF v_shift.status <> 'open' THEN
    RETURN v_shift;
  END IF;

  SELECT coalesce(sum(total), 0) INTO v_cash_sales
  FROM public.transaksi
  WHERE shift_id = p_shift_id
    AND status = 'selesai'
    AND metode = 'cash';

  SELECT coalesce(sum(nominal), 0) INTO v_cash_added
  FROM public.mutasi_kas
  WHERE shift_id = p_shift_id;

  v_expected := v_shift.modal_awal + v_cash_sales + v_cash_added;
  v_diff := p_uang_fisik - v_expected;

  IF v_diff <> 0 AND v_reason = '' THEN
    RAISE EXCEPTION 'Catatan selisih wajib diisi.';
  END IF;

  UPDATE public.shift_kasir
  SET status = 'closed',
      cash_seharusnya = v_expected,
      uang_fisik = p_uang_fisik,
      selisih = v_diff,
      catatan_selisih = CASE WHEN v_diff = 0 THEN NULL ELSE v_reason END,
      ditutup_pada = now()
  WHERE id = p_shift_id
  RETURNING * INTO v_shift;

  RETURN v_shift;
END;
$$;

CREATE OR REPLACE FUNCTION public.simpan_transaksi(
  p_request_id uuid,
  p_shift_id bigint,
  p_customer_id bigint,
  p_metode text,
  p_uang_diterima bigint,
  p_items jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_profile public.profiles;
  v_shift public.shift_kasir;
  v_existing public.transaksi;
  v_tx public.transaksi;
  v_item jsonb;
  v_menu public.menu;
  v_qty integer;
  v_note text;
  v_tipe text;
  v_total bigint := 0;
  v_uang_diterima bigint;
  v_kembalian bigint := 0;
  v_no_antrian integer;
  v_items_out jsonb := '[]'::jsonb;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Unauthorized: user belum login.';
  END IF;

  SELECT * INTO v_profile
  FROM public.profiles
  WHERE id = v_uid;

  IF NOT FOUND OR NOT v_profile.is_active THEN
    RAISE EXCEPTION 'Akun tidak aktif.';
  END IF;

  IF p_request_id IS NULL THEN
    RAISE EXCEPTION 'request_id wajib diisi.';
  END IF;

  -- Idempotency: kembalikan transaksi yang sudah ada bila request_id sama
  SELECT * INTO v_existing
  FROM public.transaksi
  WHERE request_id = p_request_id;

  IF FOUND THEN
    SELECT coalesce(
      jsonb_agg(
        jsonb_build_object(
          'id', d.id,
          'menu_id', d.menu_id,
          'nama_menu_snapshot', d.nama_menu_snapshot,
          'harga_snapshot', d.harga_snapshot,
          'qty', d.qty,
          'note', d.note,
          'tipe_pesanan', d.tipe_pesanan
        )
        ORDER BY d.id
      ),
      '[]'::jsonb
    )
    INTO v_items_out
    FROM public.transaksi_detail d
    WHERE d.transaksi_id = v_existing.id;

    RETURN to_jsonb(v_existing) || jsonb_build_object('items', v_items_out);
  END IF;

  IF p_metode NOT IN ('cash', 'qris') THEN
    RAISE EXCEPTION 'Metode pembayaran tidak valid.';
  END IF;

  IF p_items IS NULL OR jsonb_typeof(p_items) <> 'array' OR jsonb_array_length(p_items) = 0 THEN
    RAISE EXCEPTION 'Item pesanan tidak boleh kosong.';
  END IF;

  SELECT * INTO v_shift
  FROM public.shift_kasir
  WHERE id = p_shift_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Shift tidak ditemukan.';
  END IF;

  IF v_shift.status <> 'open' THEN
    RAISE EXCEPTION 'Shift sudah ditutup.';
  END IF;

  IF v_shift.kasir_id <> v_uid THEN
    RAISE EXCEPTION 'Shift ini bukan milik akun yang sedang login.';
  END IF;

  -- Cek ulang setelah mengunci shift agar double-submit bersamaan tetap idempoten
  SELECT * INTO v_existing
  FROM public.transaksi
  WHERE request_id = p_request_id;

  IF FOUND THEN
    SELECT coalesce(
      jsonb_agg(
        jsonb_build_object(
          'id', d.id,
          'menu_id', d.menu_id,
          'nama_menu_snapshot', d.nama_menu_snapshot,
          'harga_snapshot', d.harga_snapshot,
          'qty', d.qty,
          'note', d.note,
          'tipe_pesanan', d.tipe_pesanan
        )
        ORDER BY d.id
      ),
      '[]'::jsonb
    )
    INTO v_items_out
    FROM public.transaksi_detail d
    WHERE d.transaksi_id = v_existing.id;

    RETURN to_jsonb(v_existing) || jsonb_build_object('items', v_items_out);
  END IF;

  IF p_customer_id IS NOT NULL THEN
    IF NOT EXISTS (SELECT 1 FROM public.customer WHERE id = p_customer_id) THEN
      RAISE EXCEPTION 'Customer tidak ditemukan.';
    END IF;
  END IF;

  -- Hitung total dari harga menu di database
  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items)
  LOOP
    SELECT * INTO v_menu
    FROM public.menu
    WHERE id = (v_item->>'menu_id')::bigint;

    IF NOT FOUND OR NOT v_menu.is_active THEN
      RAISE EXCEPTION 'Menu ID % tidak tersedia atau nonaktif.', v_item->>'menu_id';
    END IF;

    v_qty := (v_item->>'qty')::integer;
    IF v_qty IS NULL OR v_qty <= 0 THEN
      RAISE EXCEPTION 'Jumlah item harus lebih dari 0.';
    END IF;

    v_tipe := coalesce(v_item->>'tipe_pesanan', 'dine_in');
    IF v_tipe NOT IN ('dine_in', 'takeaway') THEN
      RAISE EXCEPTION 'Tipe pesanan tidak valid.';
    END IF;

    v_total := v_total + (v_menu.harga * v_qty);
  END LOOP;

  IF p_metode = 'qris' THEN
    v_uang_diterima := v_total;
    v_kembalian := 0;
  ELSE
    IF p_uang_diterima IS NULL OR p_uang_diterima < v_total THEN
      RAISE EXCEPTION 'Uang diterima kurang dari total.';
    END IF;
    v_uang_diterima := p_uang_diterima;
    v_kembalian := v_uang_diterima - v_total;
  END IF;

  v_no_antrian := v_shift.antrian_terakhir + 1;

  UPDATE public.shift_kasir
  SET antrian_terakhir = v_no_antrian
  WHERE id = p_shift_id;

  INSERT INTO public.transaksi (
    request_id,
    shift_id,
    kasir_id,
    customer_id,
    no_antrian,
    total,
    metode,
    uang_diterima,
    kembalian
  )
  VALUES (
    p_request_id,
    p_shift_id,
    v_uid,
    p_customer_id,
    v_no_antrian,
    v_total,
    p_metode,
    v_uang_diterima,
    v_kembalian
  )
  RETURNING * INTO v_tx;

  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items)
  LOOP
    SELECT * INTO v_menu
    FROM public.menu
    WHERE id = (v_item->>'menu_id')::bigint;

    v_qty := (v_item->>'qty')::integer;
    v_note := coalesce(v_item->>'note', '');
    v_tipe := coalesce(v_item->>'tipe_pesanan', 'dine_in');

    INSERT INTO public.transaksi_detail (
      transaksi_id,
      menu_id,
      nama_menu_snapshot,
      harga_snapshot,
      qty,
      note,
      tipe_pesanan
    )
    VALUES (
      v_tx.id,
      v_menu.id,
      v_menu.nama,
      v_menu.harga,
      v_qty,
      v_note,
      v_tipe
    );
  END LOOP;

  SELECT coalesce(
    jsonb_agg(
      jsonb_build_object(
        'id', d.id,
        'menu_id', d.menu_id,
        'nama_menu_snapshot', d.nama_menu_snapshot,
        'harga_snapshot', d.harga_snapshot,
        'qty', d.qty,
        'note', d.note,
        'tipe_pesanan', d.tipe_pesanan
      )
      ORDER BY d.id
    ),
    '[]'::jsonb
  )
  INTO v_items_out
  FROM public.transaksi_detail d
  WHERE d.transaksi_id = v_tx.id;

  RETURN to_jsonb(v_tx) || jsonb_build_object('items', v_items_out);
END;
$$;

CREATE OR REPLACE FUNCTION public.void_transaksi(
  p_transaksi_id bigint,
  p_alasan text
)
RETURNS public.transaksi
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_profile public.profiles;
  v_tx public.transaksi;
  v_shift public.shift_kasir;
  v_reason text := btrim(coalesce(p_alasan, ''));
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Unauthorized: user belum login.';
  END IF;

  SELECT * INTO v_profile
  FROM public.profiles
  WHERE id = v_uid;

  IF NOT FOUND OR NOT v_profile.is_active THEN
    RAISE EXCEPTION 'Akun tidak aktif.';
  END IF;

  IF v_reason = '' THEN
    RAISE EXCEPTION 'Alasan void wajib diisi.';
  END IF;

  SELECT * INTO v_tx
  FROM public.transaksi
  WHERE id = p_transaksi_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Transaksi tidak ditemukan.';
  END IF;

  IF v_tx.status <> 'selesai' THEN
    RAISE EXCEPTION 'Transaksi sudah di-void.';
  END IF;

  SELECT * INTO v_shift
  FROM public.shift_kasir
  WHERE id = v_tx.shift_id
  FOR UPDATE;

  IF NOT FOUND OR v_shift.status <> 'open' THEN
    RAISE EXCEPTION 'Void hanya diperbolehkan selama shift masih open.';
  END IF;

  IF v_shift.kasir_id <> v_uid AND v_profile.role <> 'admin' THEN
    RAISE EXCEPTION 'Tidak berhak melakukan void pada transaksi ini.';
  END IF;

  UPDATE public.transaksi
  SET status = 'void',
      alasan_void = v_reason,
      void_oleh = v_uid,
      void_pada = now()
  WHERE id = p_transaksi_id
  RETURNING * INTO v_tx;

  RETURN v_tx;
END;
$$;

CREATE OR REPLACE FUNCTION public.set_menu_active(
  p_menu_id bigint,
  p_is_active boolean
)
RETURNS public.menu
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_profile public.profiles;
  v_menu public.menu;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Unauthorized: user belum login.';
  END IF;

  SELECT * INTO v_profile
  FROM public.profiles
  WHERE id = v_uid;

  IF NOT FOUND OR NOT v_profile.is_active THEN
    RAISE EXCEPTION 'Akun tidak aktif.';
  END IF;

  IF p_is_active IS NULL THEN
    RAISE EXCEPTION 'Status aktif menu wajib diisi.';
  END IF;

  UPDATE public.menu
  SET is_active = p_is_active
  WHERE id = p_menu_id
  RETURNING * INTO v_menu;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Menu tidak ditemukan.';
  END IF;

  RETURN v_menu;
END;
$$;

-- 5. GRANTS

GRANT USAGE ON SCHEMA public TO authenticated, service_role;
GRANT SELECT ON public.profiles, public.menu, public.customer, public.shift_kasir, public.mutasi_kas, public.transaksi, public.transaksi_detail TO authenticated;
GRANT INSERT, UPDATE ON public.menu TO authenticated;
GRANT INSERT ON public.customer TO authenticated;
GRANT UPDATE ON public.profiles TO authenticated;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO authenticated;
GRANT ALL ON ALL TABLES IN SCHEMA public TO service_role;
GRANT ALL ON ALL SEQUENCES IN SCHEMA public TO service_role;

REVOKE ALL ON FUNCTION public.buka_shift(bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.tambah_cash_shift(bigint, bigint, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.keluar_cash_shift(bigint, bigint, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.tutup_shift(bigint, bigint, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.simpan_transaksi(uuid, bigint, bigint, text, bigint, jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.void_transaksi(bigint, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.set_menu_active(bigint, boolean) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION public.buka_shift(bigint) TO authenticated;
GRANT EXECUTE ON FUNCTION public.tambah_cash_shift(bigint, bigint, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.keluar_cash_shift(bigint, bigint, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.tutup_shift(bigint, bigint, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.simpan_transaksi(uuid, bigint, bigint, text, bigint, jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION public.void_transaksi(bigint, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.set_menu_active(bigint, boolean) TO authenticated;

-- 6. STORAGE BUCKET UNTUK GAMBAR MENU

INSERT INTO storage.buckets (id, name, public)
VALUES ('menu-images', 'menu-images', true)
ON CONFLICT (id) DO UPDATE SET public = true;

DROP POLICY IF EXISTS menu_images_select_public ON storage.objects;
CREATE POLICY menu_images_select_public ON storage.objects
  FOR SELECT
  USING (bucket_id = 'menu-images');

DROP POLICY IF EXISTS menu_images_insert_admin ON storage.objects;
CREATE POLICY menu_images_insert_admin ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'menu-images' AND public.is_active_admin());

DROP POLICY IF EXISTS menu_images_update_admin ON storage.objects;
CREATE POLICY menu_images_update_admin ON storage.objects
  FOR UPDATE TO authenticated
  USING (bucket_id = 'menu-images' AND public.is_active_admin())
  WITH CHECK (bucket_id = 'menu-images' AND public.is_active_admin());

DROP POLICY IF EXISTS menu_images_delete_admin ON storage.objects;
CREATE POLICY menu_images_delete_admin ON storage.objects
  FOR DELETE TO authenticated
  USING (bucket_id = 'menu-images' AND public.is_active_admin());
