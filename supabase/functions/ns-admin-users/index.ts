import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";
const cors = {"Access-Control-Allow-Origin":"*","Access-Control-Allow-Headers":"authorization, x-client-info, apikey, content-type","Access-Control-Allow-Methods":"POST, OPTIONS","Content-Type":"application/json"};
function json(body: unknown, status=200){return new Response(JSON.stringify(body),{status,headers:cors});}
Deno.serve(async(req:Request)=>{
 if(req.method==="OPTIONS")return new Response("ok",{headers:cors});
 if(req.method!=="POST")return json({ok:false,error:"Méthode non autorisée."},405);
 const url=Deno.env.get("SUPABASE_URL"),serviceKey=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
 if(!url||!serviceKey)return json({ok:false,error:"Configuration serveur indisponible."},500);
 const token=(req.headers.get("Authorization")||"").replace(/^Bearer\\s+/i,"").trim();
 if(!token)return json({ok:false,error:"Connexion administrateur requise."},401);
 const admin=createClient(url,serviceKey,{auth:{autoRefreshToken:false,persistSession:false,detectSessionInUrl:false}});
 const {data:authData,error:authError}=await admin.auth.getUser(token),caller=authData?.user;
 if(authError||!caller)return json({ok:false,error:"Session invalide."},401);
 const {data:cp,error:cpError}=await admin.from("profiles").select("role,is_admin,status").eq("user_id",caller.id).maybeSingle();
 if(cpError||!cp||!(cp.is_admin===true||cp.role==="admin")||cp.status!=="active")return json({ok:false,error:"Action réservée à l’administrateur actif."},403);
 let body:Record<string,unknown>;try{body=await req.json();}catch{return json({ok:false,error:"Requête JSON invalide."},400);}
 const action=String(body.action||"");
 if(action==="invite_teacher"){
  const email=String(body.email||"").trim().toLowerCase(),displayName=String(body.display_name||"").trim();
  if(!/^[^\\s@]+@[^\\s@]+\\.[^\\s@]+$/.test(email)||displayName.length<2||displayName.length>100)return json({ok:false,error:"Nom ou adresse e-mail invalide."},400);
  const {data,error}=await admin.auth.admin.inviteUserByEmail(email,{data:{display_name:displayName}});
  if(error||!data?.user?.id)return json({ok:false,error:error?.message||"Invitation impossible."},400);
  const {error:saveError}=await admin.from("profiles").upsert({user_id:data.user.id,role:"teacher",is_admin:false,display_name:displayName,status:"active",updated_at:new Date().toISOString()},{onConflict:"user_id"});
  if(saveError)return json({ok:false,error:"Invitation envoyée, mais profil à finaliser depuis Supabase."},500);
  return json({ok:true,invited:true,email,user_id:data.user.id});
 }
 if(action==="suspend_teacher"||action==="reactivate_teacher"){
  const userId=String(body.user_id||"").trim();
  if(!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(userId)||userId===caller.id)return json({ok:false,error:"Compte professeur invalide."},400);
  const {data:teacher,error:teacherError}=await admin.from("profiles").select("user_id,role,is_admin,status").eq("user_id",userId).maybeSingle();
  if(teacherError||!teacher||teacher.role!=="teacher"||teacher.is_admin===true)return json({ok:false,error:"Professeur introuvable ou compte protégé."},404);
  const nextStatus=action==="suspend_teacher"?"suspended":"active";
  const {error:statusError}=await admin.from("profiles").update({status:nextStatus,updated_at:new Date().toISOString()}).eq("user_id",userId);
  if(statusError)return json({ok:false,error:"Mise à jour du profil impossible."},500);
  const {error:banError}=await admin.auth.admin.updateUserById(userId,{ban_duration:action==="suspend_teacher"?"876000h":"none"});
  if(banError){await admin.from("profiles").update({status:teacher.status||"active",updated_at:new Date().toISOString()}).eq("user_id",userId);return json({ok:false,error:"Le changement d’accès Auth a échoué ; le statut précédent a été restauré."},500);}
  if(action==="suspend_teacher"){
   const {error:endError}=await admin.from("ns_live_sessions").update({status:"ended",ended_at:new Date().toISOString()}).eq("teacher_id",userId).eq("status","active");
   if(endError)return json({ok:false,error:"Compte suspendu, mais fermeture d’une visioconférence à vérifier."},500);
  }
  return json({ok:true,status:nextStatus});
 }
 return json({ok:false,error:"Action inconnue."},400);
});
