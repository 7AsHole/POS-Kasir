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

  const userId = String(payload.user_id ?? "").trim();
  const newUsername = String(payload.username ?? "").trim().toLowerCase();

  if (!userId) {
    return jsonResponse({ error: "user_id kasir wajib diisi." }, 400);
  }

  if (!newUsername || !/^[a-z0-9._-]+$/.test(newUsername)) {
    return jsonResponse(
      {
        error:
          "Username hanya boleh berisi huruf kecil, angka, titik, garis bawah, atau tanda hubung.",
      },
      400,
    );
  }

  const { data: target, error: targetError } = await supabaseAdmin
    .from("profiles")
    .select("id, username, nama, role")
    .eq("id", userId)
    .maybeSingle();

  if (targetError) {
    return jsonResponse({ error: targetError.message }, 500);
  }
  if (!target) {
    return jsonResponse({ error: "Akun kasir tidak ditemukan." }, 404);
  }
  if (target.role !== "kasir") {
    return jsonResponse(
      { error: "Reset username ini hanya untuk akun kasir." },
      403,
    );
  }

  if (target.username.toLowerCase() === newUsername) {
    return jsonResponse({
      ok: true,
      user_id: target.id,
      username: newUsername,
    });
  }

  const { data: duplicate, error: dupError } = await supabaseAdmin
    .from("profiles")
    .select("id")
    .ilike("username", newUsername)
    .neq("id", target.id)
    .maybeSingle();

  if (dupError) {
    return jsonResponse({ error: dupError.message }, 500);
  }
  if (duplicate) {
    return jsonResponse({ error: "Username sudah digunakan akun lain." }, 409);
  }

  const newEmail = `${newUsername}@pos.local`;
  const oldEmail = `${target.username}@pos.local`;

  const { error: authUpdateError } =
    await supabaseAdmin.auth.admin.updateUserById(target.id, {
      email: newEmail,
      email_confirm: true,
      user_metadata: {
        nama: target.nama,
        username: newUsername,
        role: target.role,
      },
    });

  if (authUpdateError) {
    return jsonResponse({ error: authUpdateError.message }, 400);
  }

  const { error: profileUpdateError } = await supabaseAdmin
    .from("profiles")
    .update({ username: newUsername })
    .eq("id", target.id);

  if (profileUpdateError) {
    await supabaseAdmin.auth.admin.updateUserById(target.id, {
      email: oldEmail,
      email_confirm: true,
      user_metadata: {
        nama: target.nama,
        username: target.username,
        role: target.role,
      },
    });
    return jsonResponse(
      { error: `Gagal memperbarui username: ${profileUpdateError.message}` },
      500,
    );
  }

  return jsonResponse({
    ok: true,
    user_id: target.id,
    username: newUsername,
  });
});
