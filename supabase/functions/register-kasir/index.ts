import {
  corsHeaders,
  jsonResponse,
  requireActiveAdmin,
} from "../_shared/admin_auth.ts";

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  if (req.method !== "POST") {
    return jsonResponse({ error: "Method tidak diizinkan." }, 405);
  }

  const auth = await requireActiveAdmin(req);
  if (auth instanceof Response) return auth;
  const { supabaseAdmin } = auth;

  let payload: Record<string, unknown>;
  try {
    payload = await req.json();
  } catch {
    return jsonResponse({ error: "Body JSON tidak valid." }, 400);
  }

  const nama = String(payload.nama ?? "").trim();
  const username = String(payload.username ?? "").trim().toLowerCase();
  const password = String(payload.password ?? "");

  if (!nama) {
    return jsonResponse({ error: "Nama lengkap wajib diisi." }, 400);
  }
  if (!username || !/^[a-z0-9._-]+$/.test(username)) {
    return jsonResponse(
      {
        error:
          "Username hanya boleh berisi huruf kecil, angka, titik, garis bawah, atau tanda hubung.",
      },
      400,
    );
  }
  if (password.length < 8) {
    return jsonResponse(
      { error: "Password awal minimal 8 karakter." },
      400,
    );
  }

  const { data: existing, error: checkError } = await supabaseAdmin
    .from("profiles")
    .select("id")
    .ilike("username", username)
    .maybeSingle();

  if (checkError) {
    return jsonResponse({ error: checkError.message }, 500);
  }
  if (existing) {
    return jsonResponse({ error: "Username sudah terdaftar." }, 409);
  }

  const email = `${username}@pos.local`;
  const { data: created, error: createError } =
    await supabaseAdmin.auth.admin.createUser({
      email,
      password,
      email_confirm: true,
      user_metadata: {
        nama,
        username,
        role: "kasir",
      },
    });

  if (createError || !created.user) {
    return jsonResponse(
      { error: createError?.message ?? "Gagal membuat akun kasir." },
      400,
    );
  }

  const { data: profile, error: insertError } = await supabaseAdmin
    .from("profiles")
    .insert({
      id: created.user.id,
      username,
      nama,
      role: "kasir",
      is_active: true,
    })
    .select("id, username, nama, role, is_active")
    .single();

  if (insertError) {
    await supabaseAdmin.auth.admin.deleteUser(created.user.id);
    return jsonResponse(
      { error: `Gagal menyimpan profil kasir: ${insertError.message}` },
      500,
    );
  }

  return jsonResponse({ user: profile }, 201);
});
