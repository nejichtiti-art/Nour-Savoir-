import { createClient } from "npm:@supabase/supabase-js@2";
import { importPKCS8, SignJWT } from "npm:jose@5.9.6";

const cors = {
 "Access-Control-Allow-Origin": "*",
 "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
 "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
 new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

Deno.serve(async (req) => {
 if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
 if (req.method !== "POST") return json({ error: "Méthode non autorisée." }, 405);
 try {
  const url = Deno.env.get("SUPABASE_URL")!;
  const anon = Deno.env.get("SUPABASE_ANON_KEY")!;
  const appId = Deno.env.get("JAAS_APP_ID");
  const kid = Deno.env.get("JAAS_API_KEY_ID");
  const privatePem = Deno.env.get("JAAS_PRIVATE_KEY");
  if (!appId || !kid || !privatePem) return json({ error: "La configuration vidéo JaaS n'est pas terminée." }, 503);
  const authHeader = req.headers.get("Authorization") ?? "";
  const client = createClient(url, anon, { global: { headers: { Authorization: authHeader } } });
  const body = await req.json();
  const sessionId = String(body.session_id ?? "");
  if (!sessionId) return json({ error: "Séance manquante." }, 400);

  let roomName = "";
  let displayName = "";
  let isModerator = false;
  const { data: authData } = await client.auth.getUser();
  if (authData.user) {
   const { data: profile } = await client.from("profiles").select("role").eq("user_id", authData.user.id).maybeSingle();
   if (profile?.role !== "teacher") return json({ error: "Accès professeure requis." }, 403);
   const { data, error } = await client.rpc("ns_teacher_live_room", { p_session_id: sessionId });
   if (error || !data?.ok) return json({ error: data?.message ?? "Séance inaccessible." }, 403);
   roomName = data.room_name;
   displayName = "Professeure";
   isModerator = true;
  } else {
   const studentId = String(body.student_id ?? "");
   const uploadToken = String(body.upload_token ?? "");
   if (!studentId || !uploadToken) return json({ error: "Accès élève manquant." }, 400);
   const { data, error } = await client.rpc("ns_student_live_invitation", { p_student_id: studentId, p_upload_token: uploadToken });
   if (error || !data?.ok || data.session_id !== sessionId || data.status !== "active") {
    return json({ error: data?.status === "expired" ? "Le délai de 10 minutes est dépassé." : "Invitation invalide ou expirée." }, 403);
   }
   roomName = data.room_name;
   // The invitation RPC verifies the upload token before issuing a room token.
   const { data: student } = await client.rpc("ns_student_live_display_name", { p_student_id: studentId, p_upload_token: uploadToken });
   displayName = student?.name ?? "Élève";
  }

  const pem = privatePem.replace(/\\n/g, "\n");
  const key = await importPKCS8(pem, "RS256");
  const now = Math.floor(Date.now() / 1000);
  const token = await new SignJWT({
   aud: "jitsi",
   context: { user: { id: isModerator ? "teacher" : "student-" + sessionId, name: displayName, moderator: isModerator ? "true" : "false" },
    features: { livestreaming: false, recording: false, transcription: false } },
   room: roomName,
  })
   .setProtectedHeader({ alg: "RS256", kid, typ: "JWT" })
   .setIssuer("chat")
   .setSubject(appId)
   .setNotBefore(now - 5)
   .setExpirationTime(now + 5 * 60)
   .sign(key);
  return json({ token, app_id: appId, room_name: roomName, domain: "8x8.vc", moderator: isModerator, display_name: displayName });
 } catch (error) {
  console.error("jaas-token:", error);
  return json({ error: "Impossible de préparer la connexion vidéo." }, 500);
 }
});
