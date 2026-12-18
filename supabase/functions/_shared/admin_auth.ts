import { createClient, SupabaseClient } from "npm:@supabase/supabase-js@2";

export const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

export function jsonResponse(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      ...corsHeaders,
      "Content-Type": "application/json",
    },
  });
}

export interface AdminContext {
  supabaseAdmin: SupabaseClient;
  adminId: string;
}

export async function requireActiveAdmin(
  req: Request,
): Promise<AdminContext | Response> {
  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !serviceRoleKey) {
    return jsonResponse(
      { error: "Konfigurasi server Supabase belum lengkap." },
      500,
    );
  }

  const authHeader = req.headers.get("Authorization") ?? "";
  const token = authHeader.replace(/^Bearer\s+/i, "").trim();
  if (!token) {
    return jsonResponse({ error: "Token otentikasi tidak ditemukan." }, 401);
  }

  const supabaseAdmin = createClient(supabaseUrl, serviceRoleKey, {
    auth: {
      autoRefreshToken: false,
      persistSession: false,
    },
  });

  const {
    data: { user },
    error: authError,
  } = await supabaseAdmin.auth.getUser(token);

  if (authError || !user) {
    return jsonResponse({ error: "Sesi tidak valid atau sudah berakhir." }, 401);
  }

  const { data: profile, error: profileError } = await supabaseAdmin
    .from("profiles")
    .select("id, role, is_active")
    .eq("id", user.id)
    .maybeSingle();

  if (profileError) {
    return jsonResponse(
      { error: `Gagal membaca profil admin: ${profileError.message}` },
      500,
    );
  }

  if (!profile) {
    return jsonResponse(
      { error: `Profil admin tidak ditemukan (uid: ${user.id}).` },
      403,
    );
  }

  if (!profile.is_active || profile.role !== "admin") {
    return jsonResponse(
      { error: "Hanya admin aktif yang dapat melakukan tindakan ini." },
      403,
    );
  }

  return { supabaseAdmin, adminId: user.id };
}
