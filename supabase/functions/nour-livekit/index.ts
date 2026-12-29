import { createClient } from "npm:@supabase/supabase-js@2";
import { AccessToken, LiveKitAPI } from "npm:livekit-server-sdk@2.21.0";

const PRODUCTION_ORIGIN = "https://nour-savoir.vercel.app";
const PREVIEW_ORIGIN = /^https:\/\/nour-savoir(?:-[a-z0-9-]+)?\.vercel\.app$/i;

function corsHeaders(origin: string | null) {
  const allowed = !origin || origin === PRODUCTION_ORIGIN || PREVIEW_ORIGIN.test(origin);
  return {
    "Access-Control-Allow-Origin": allowed ? (origin || PRODUCTION_ORIGIN) : PRODUCTION_ORIGIN,
    "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Vary": "Origin",
  };
}

function json(status: number, body: Record<string, unknown>, origin: string | null) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders(origin), "Content-Type": "application/json" },
  });
}

function livekitHttpUrl(url: string) {
  return url.trim().replace(/^wss:/i, "https:").replace(/^ws:/i, "http:").replace(/\/+$/, "");
}

Deno.serve(async (req: Request) => {
  const origin = req.headers.get("Origin");
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders(origin) });
  }
  if (req.method !== "POST") return json(405, { error: "Méthode non autorisée." }, origin);
  if (origin && origin !== PRODUCTION_ORIGIN && !PREVIEW_ORIGIN.test(origin)) {
    return json(403, { error: "Origine non autorisée." }, origin);
  }

  const livekitUrl = Deno.env.get("LIVEKIT_URL") || "";
  const livekitKey = Deno.env.get("LIVEKIT_API_KEY") || "";
  const livekitSecret = Deno.env.get("LIVEKIT_API_SECRET") || "";
  const supabaseUrl = Deno.env.get("SUPABASE_URL") || "";
  const supabaseKey = Deno.env.get("SUPABASE_ANON_KEY") || "";

  if (!supabaseUrl || !supabaseKey) {
    return json(503, { error: "La connexion sécurisée à NOUR & SAVOIR n’est pas configurée." }, origin);
  }

  try {
    const body = await req.json();
    const action = String(body?.action || "");
    const sessionId = String(body?.session_id || "");
    if (!sessionId || !/^[0-9a-f-]{36}$/i.test(sessionId)) {
      return json(400, { error: "Numéro de séance invalide." }, origin);
    }
    if (!["teacher", "student", "end"].includes(action)) {
      return json(400, { error: "Action inconnue." }, origin);
    }

    const authorization = req.headers.get("Authorization") || "";
    const supabase = createClient(supabaseUrl, supabaseKey, {
      global: { headers: authorization ? { Authorization: authorization } : {} },
      auth: { persistSession: false, autoRefreshToken: false },
    });

    if (action === "teacher") {
      if (!livekitUrl || !livekitKey || !livekitSecret) {
        return json(503, { error: "Le moteur vidéo NOUR LIVE doit encore être configuré côté serveur." }, origin);
      }
      const { data: userData, error: authError } = await supabase.auth.getUser();
      if (authError || !userData.user) return json(401, { error: "Connexion professeure requise." }, origin);
      const { data: live, error: liveError } = await supabase.rpc("ns_teacher_live_room", {
        p_session_id: sessionId,
      });
      if (liveError || !live?.ok) {
        return json(403, { error: live?.message || "Cette séance n’est pas accessible à ce compte." }, origin);
      }
      const name = "Professeure";
      const identity = "teacher-" + userData.user.id;
      const roomName = String(live.room_name || "");
      if (!roomName) return json(500, { error: "Cette séance ne possède pas de salle vidéo valide." }, origin);
      const accessToken = new AccessToken(livekitKey, livekitSecret, {
        identity,
        name,
        ttl: 60 * 60 * 2,
      });
      accessToken.addGrant({
        roomJoin: true,
        room: roomName,
        canPublish: true,
        canSubscribe: true,
        canPublishData: true,
      });
      return json(200, { ok: true, url: livekitUrl, token: await accessToken.toJwt(), room_name: roomName, display_name: name }, origin);
    }

    if (action === "student") {
      if (!livekitUrl || !livekitKey || !livekitSecret) {
        return json(503, { error: "Le moteur vidéo NOUR LIVE doit encore être configuré côté serveur." }, origin);
      }
      const studentId = String(body?.student_id || "");
      const uploadToken = String(body?.upload_token || "");
      if (!studentId || !uploadToken) return json(401, { error: "Reconnecte-toi avec ton code élève." }, origin);

      const { data: joined, error: joinError } = await supabase.rpc("ns_livekit_student_join", {
        p_session_id: sessionId,
        p_student_id: studentId,
        p_upload_token: uploadToken,
      });
      if (joinError || !joined?.ok) {
        return json(403, { error: joined?.message || "Invitation invalide ou délai d’accès dépassé." }, origin);
      }

      const name = "Élève"; // Keep child names out of RTC tokens and provider logs.
      const identity = "student-" + studentId;
      const roomName = String(joined.room_name || "");
      if (!roomName) return json(500, { error: "Cette séance ne possède pas de salle vidéo valide." }, origin);
      const accessToken = new AccessToken(livekitKey, livekitSecret, {
        identity,
        name,
        ttl: 60 * 60 * 2,
      });
      accessToken.addGrant({
        roomJoin: true,
        room: roomName,
        canPublish: true,
        canSubscribe: true,
        canPublishData: true,
      });
      return json(200, { ok: true, url: livekitUrl, token: await accessToken.toJwt(), room_name: roomName, display_name: name }, origin);
    }

    const { data: userData, error: authError } = await supabase.auth.getUser();
    if (authError || !userData.user) return json(401, { error: "Connexion professeure requise." }, origin);
    const { data: live, error: liveError } = await supabase.rpc("ns_teacher_live_room", {
      p_session_id: sessionId,
    });
    if (liveError || !live?.ok) {
      return json(403, { error: live?.message || "Cette séance n’est pas accessible à ce compte." }, origin);
    }

    const { data: ended, error: endError } = await supabase.rpc("ns_teacher_end_live_session", {
      p_session_id: sessionId,
    });
    if (endError || !ended?.ok) {
      return json(403, { error: ended?.message || "Impossible de terminer cette séance." }, origin);
    }

    let roomClosed = false;
    if (livekitUrl && livekitKey && livekitSecret) {
      try {
        const api = new LiveKitAPI({
          host: livekitHttpUrl(livekitUrl),
          apiKey: livekitKey,
          secret: livekitSecret,
        });
        await api.room.deleteRoom(String(live.room_name || ""));
        roomClosed = true;
      } catch (error) {
        console.error("NOUR LIVE room close:", error);
      }
    }
    return json(200, { ok: true, room_closed: roomClosed }, origin);
  } catch (error) {
    console.error("NOUR LIVE:", error);
    return json(500, { error: "Impossible de préparer ou terminer la classe virtuelle." }, origin);
  }
});