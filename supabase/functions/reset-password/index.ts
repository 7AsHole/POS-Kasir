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
  const username = String(payload.username ?? "").trim().toLowerCase();
  const newPassword = String(payload.password ?? "");

  if (newPassword.length < 8) {
    return jsonResponse(
      { error: "Password baru minimal 8 karakter." },
      400,
    );
  }

  if (!userId && !username) {
    return jsonResponse(
      { error: "Target kasir (user_id atau username) wajib diisi." },
      400,
    );
  }

  const query = supabaseAdmin
    .from("profiles")
    .select("id, username, role");

  const { data: target, error: targetError } = userId
    ? await query.eq("id", userId).maybeSingle()
    : await query.ilike("username", username).maybeSingle();

  if (targetError) {
    return jsonResponse({ error: targetError.message }, 500);
  }
  if (!target) {
    return jsonResponse({ error: "Akun kasir tidak ditemukan." }, 404);
  }
  if (target.role !== "kasir") {
    return jsonResponse(
      { error: "Reset password ini hanya untuk akun kasir." },
      403,
    );
  }

  const { error: updateError } = await supabaseAdmin.auth.admin.updateUserById(
    target.id,
    { password: newPassword },
  );

  if (updateError) {
    return jsonResponse({ error: updateError.message }, 400);
  }

  return jsonResponse({
    ok: true,
    user_id: target.id,
    username: target.username,
  });
});
