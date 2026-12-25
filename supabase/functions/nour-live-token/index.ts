import { AccessToken } from "npm:livekit-server-sdk@2.9.6";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Content-Type": "application/json",
};

const reply = (status: number, body: Record<string, unknown>) =>
  new Response(JSON.stringify(body), { status, headers: cors });

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return reply(405, { error: "Méthode non autorisée." });

  const livekitUrl = Deno.env.get("LIVEKIT_URL");
  const livekitKey = Deno.env.get("LIVEKIT_API_KEY");
  const livekitSecret = Deno.env.get("LIVEKIT_API_SECRET");
  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const supabaseAnonKey = Deno.env.get("SUPABASE_ANON_KEY");
  if (!livekitUrl || !livekitKey || !livekitSecret || !supabaseUrl || !supabaseAnonKey) {
    return reply(503, { error: "NOUR LIVE n'est pas encore configuré côté serveur." });
  }

  try {
    const body = await req.json();
    const role = body?.role;
    const sessionId = body?.session_id;
    if (!sessionId || !["teacher", "student"].includes(role)) {
      return reply(400, { error: "Demande de connexion invalide." });
    }

    const requestHeaders: Record<string, string> = {};
    const authorization = req.headers.get("Authorization");
    if (authorization) requestHeaders.Authorization = authorization;
    const supabase = createClient(supabaseUrl, supabaseAnonKey, {
      global: { headers: requestHeaders },
      auth: { persistSession: false, autoRefreshToken: false },
    });

    let roomName = "";
    let identity = "";
    let displayName = "";
    let isTeacher = false;

    if (role === "teacher") {
      const { data: userData, error: authError } = await supabase.auth.getUser();
      if (authError || !userData.user) return reply(401, { error: "Connexion professeure requise." });
      const { data, error } = await supabase.rpc("ns_teacher_live_room", { p_session_id: sessionId });
      if (error || !data?.ok || !data?.room_name) return reply(403, { error: data?.message ?? "Séance inaccessible." });
      roomName = data.room_name;
      identity = `teacher-${userData.user.id}`;
      displayName = "Professeure";
      isTeacher = true;
    } else {
      const studentId = body?.student_id;
      const uploadToken = body?.upload_token;
      if (!studentId || !uploadToken) return reply(400, { error: "Accès élève incomplet." });
      const { data, error } = await supabase.rpc("ns_student_live_join", {
        p_session_id: sessionId,
        p_student_id: studentId,
        p_upload_token: uploadToken,
      });
      if (error || !data?.ok || !data?.room_name) return reply(403, { error: data?.message ?? "Invitation invalide ou expirée." });
      roomName = data.room_name;
      identity = `student-${studentId}`;
      displayName = String(data.student_name ?? "Élève").slice(0, 80);
    }

    const token = new AccessToken(livekitKey, livekitSecret, {
      identity,
      name: displayName,
      ttl: "2h",
    });
    token.addGrant({
      roomJoin: true,
      room: roomName,
      canPublish: true,
      canSubscribe: true,
      canPublishData: true,
      roomAdmin: isTeacher,
    });

    return reply(200, {
      server_url: livekitUrl,
      participant_token: await token.toJwt(),
      room_name: roomName,
      identity,
      display_name: displayName,
    });
  } catch (error) {
    console.error("nour-live-token:", error);
    return reply(500, { error: "Impossible de préparer la connexion vidéo." });
  }
});
