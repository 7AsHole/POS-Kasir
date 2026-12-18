-- WARNING: This schema is for context only and is not meant to be run.
-- Table order and constraints may not be valid for execution.

CREATE TABLE public.profiles (
  id uuid NOT NULL,
  username text NOT NULL,
  nama text NOT NULL,
  role text NOT NULL CHECK (role = ANY (ARRAY['admin'::text, 'kasir'::text])),
  is_active boolean NOT NULL DEFAULT true,
  CONSTRAINT profiles_pkey PRIMARY KEY (id),
  CONSTRAINT profiles_id_fkey FOREIGN KEY (id) REFERENCES auth.users(id)
);
CREATE TABLE public.menu (
  id bigint GENERATED ALWAYS AS IDENTITY NOT NULL,
  nama text NOT NULL,
  harga bigint NOT NULL CHECK (harga >= 0),
  deskripsi text NOT NULL DEFAULT ''::text,
  is_active boolean NOT NULL DEFAULT true,
  CONSTRAINT menu_pkey PRIMARY KEY (id)
);
CREATE TABLE public.customer (
  id bigint GENERATED ALWAYS AS IDENTITY NOT NULL,
  nama text NOT NULL CHECK (nama = btrim(nama) AND nama <> ''::text),
  CONSTRAINT customer_pkey PRIMARY KEY (id)
);
CREATE TABLE public.shift_kasir (
  id bigint GENERATED ALWAYS AS IDENTITY NOT NULL,
  kasir_id uuid NOT NULL,
  status text NOT NULL DEFAULT 'open'::text CHECK (status = ANY (ARRAY['open'::text, 'closed'::text])),
  modal_awal bigint NOT NULL CHECK (modal_awal >= 0),
  antrian_terakhir integer NOT NULL DEFAULT 0,
  cash_seharusnya bigint,
  uang_fisik bigint,
  selisih bigint,
  dibuka_pada timestamp with time zone NOT NULL DEFAULT now(),
  ditutup_pada timestamp with time zone,
  CONSTRAINT shift_kasir_pkey PRIMARY KEY (id),
  CONSTRAINT shift_kasir_kasir_id_fkey FOREIGN KEY (kasir_id) REFERENCES public.profiles(id)
);
CREATE TABLE public.transaksi (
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
CREATE TABLE public.transaksi_detail (
  id bigint GENERATED ALWAYS AS IDENTITY NOT NULL,
  transaksi_id bigint NOT NULL,
  menu_id bigint NOT NULL,
  nama_menu_snapshot text NOT NULL,
  harga_snapshot bigint NOT NULL,
  qty integer NOT NULL CHECK (qty > 0),
  note text NOT NULL DEFAULT ''::text,
  tipe_pesanan text NOT NULL CHECK (tipe_pesanan = ANY (ARRAY['dine_in'::text, 'takeaway'::text])),
  CONSTRAINT transaksi_detail_pkey PRIMARY KEY (id),
  CONSTRAINT transaksi_detail_transaksi_id_fkey FOREIGN KEY (transaksi_id) REFERENCES public.transaksi(id),
  CONSTRAINT transaksi_detail_menu_id_fkey FOREIGN KEY (menu_id) REFERENCES public.menu(id)
);