import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";

const cors = {
  "Access-Control-Allow-Origin": "https://nour-savoir.vercel.app",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Vary": "Origin",
};
const json = (status: number, body: Record<string, unknown>) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

function b64url(bytes: Uint8Array): string {
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/=/g, "").replace(/\+/g, "-").replace(/\//g, "_");
}
async function signRoomToken(teamId: string, developerKey: string, roomId: string, username: string, role: string, externalId: string) {
  const now = Math.floor(Date.now() / 1000);
  const header = b64url(new TextEncoder().encode(JSON.stringify({ typ: "JWT", alg: "HS256" })));
  const payload = b64url(new TextEncoder().encode(JSON.stringify({
    td: teamId, rd: roomId, ud: externalId, u: username, role,
    iat: now, nbf: now - 5, exp: now + 60 * 60 * 2
  })));
  const data = new TextEncoder().encode(header + "." + payload);
  const key = await crypto.subtle.importKey("raw", new TextEncoder().encode(developerKey), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const signature = new Uint8Array(await crypto.subtle.sign("HMAC", key, data));
  return header + "." + payload + "." + b64url(signature);
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json(405, { error: "Méthode non autorisée." });
  const origin = req.headers.get("Origin");
  if (origin && origin !== "https://nour-savoir.vercel.app") return json(403, { error: "Origine non autorisée." });

  const teamId = Deno.env.get("DS_TEAM_ID");
  const developerKey = Deno.env.get("DS_DEVELOPER_KEY");
  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  if (!teamId || !developerKey || !supabaseUrl || !anonKey) return json(503, { error: "Digital Samba n'est pas encore configuré côté serveur." });

  try {
    const body = await req.json();
    const action = body?.action;
    const sessionId = String(body?.session_id || "");
    if (!sessionId || !["teacher", "student"].includes(action)) return json(400, { error: "Demande invalide." });

    const headers: Record<string, string> = {};
    const auth = req.headers.get("Authorization");
    if (auth) headers.Authorization = auth;
    const supabase = createClient(supabaseUrl, anonKey, {
      global: { headers },
      auth: { persistSession: false, autoRefreshToken: false },
    });

    let roomId = "";
    let roomUrlSlug = "";
    let displayName = "";
    let role = "attendee";
    let externalId = "";

    if (action === "teacher") {
      const { data: userData, error: authError } = await supabase.auth.getUser();
      if (authError || !userData.user) return json(401, { error: "Connexion professeure requise." });
      const { data: live, error: liveError } = await supabase.rpc("ns_teacher_live_room", { p_session_id: sessionId });
      if (liveError || !live?.ok) return json(403, { error: live?.message || "Séance inaccessible." });

      roomId = live.digital_samba_room_id || "";
      roomUrlSlug = live.room_name;
      displayName = "Professeure";
      role = "moderator";
      externalId = "teacher-" + userData.user.id;

      if (!roomId) {
        const response = await fetch("https://api.digitalsamba.com/api/v1/rooms", {
          method: "POST",
          headers: { "Authorization": "Bearer " + developerKey, "Content-Type": "application/json", "Accept": "application/json" },
          body: JSON.stringify({
            privacy: "private",
            friendly_url: roomUrlSlug,
            description: "Cours privé NOUR & SAVOIR",
            roles: ["moderator", "attendee"],
            default_role: "attendee",
            language: "fr",
            whiteboard_enabled: true,
            screenshare_enabled: true,
            chat_enabled: true,
            raise_hand_enabled: true,
            room_reactions_enabled: true,
            end_session_enabled: true,
            join_screen_enabled: true,
            max_participants: 21
          })
        });
        const created = await response.json().catch(() => ({}));
        if (!response.ok || !created.id) {
          console.error("Digital Samba create room:", response.status, created);
          return json(502, { error: "Digital Samba n'a pas pu créer la salle. Vérifie le compte et le forfait." });
        }
        roomId = String(created.id);
        roomUrlSlug = String(created.friendly_url || roomUrlSlug);
        const { data: saved, error: saveError } = await supabase.rpc("ns_teacher_set_live_room", { p_session_id: sessionId, p_room_id: roomId });
        if (saveError || !saved?.ok) return json(500, { error: saved?.message || "La salle a été créée mais son association a échoué." });
      }
    } else {
      const studentId = String(body?.student_id || "");
      const uploadToken = String(body?.upload_token || "");
      if (!studentId || !uploadToken) return json(400, { error: "Accès élève incomplet." });
      const { data: joined, error: joinError } = await supabase.rpc("ns_student_live_join", {
        p_session_id: sessionId, p_student_id: studentId, p_upload_token: uploadToken
      });
      if (joinError || !joined?.ok || !joined?.room_name) return json(403, { error: joined?.message || "Invitation invalide ou expirée." });
      roomId = String(joined.room_name);
      displayName = String(joined.student_name || "Élève").slice(0, 80);
      externalId = "student-" + studentId;
    }

    const token = await signRoomToken(teamId, developerKey, roomId, displayName, role, externalId);
    const slug = roomUrlSlug || roomId;
    const roomUrl = "https://nour-savoir.digitalsamba.com/" + encodeURIComponent(slug) + "?token=" + encodeURIComponent(token);
    return json(200, { room_url: roomUrl, room_id: roomId, display_name: displayName });
  } catch (error) {
    console.error("nour-live:", error);
    return json(500, { error: "Impossible de préparer la salle vidéo." });
  }
});
