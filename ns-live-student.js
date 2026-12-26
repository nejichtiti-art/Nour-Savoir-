// NOUR LIVE — invitations sécurisées et visioconférence Digital Samba intégrée.
(async function(){
 const $=s=>document.querySelector(s);
 const session=(()=>{try{return JSON.parse(sessionStorage.getItem('ns_session')||'null')}catch{return null}})();
 let notice=$('#nsLiveStudentNotice'),action=$('#nsLiveStudentAction'),video=$('#nsLiveStudentVideo');
 const globalMode=!notice;
 let banner=null;
 if(globalMode){
  banner=document.createElement('div');
  banner.style.cssText='display:none;position:fixed;z-index:9999;left:16px;right:16px;bottom:16px;max-width:560px;margin:auto;padding:16px 18px;background:#fff;border:2px solid #8b70e9;border-radius:18px;box-shadow:0 16px 45px #30264f30;color:#30264f;font-family:Nunito,sans-serif';
  notice=document.createElement('div');notice.style.cssText='font-weight:900;font-size:13px;line-height:1.5';
  action=document.createElement('div');action.style.cssText='margin-top:10px';
  banner.append(notice,action);document.body.appendChild(banner);
 }
 if(!session||session.role!=='student'||!session.student_id||!session.upload_token){
  if(notice)notice.textContent='Reconnecte-toi avec ton code élève pour vérifier tes invitations.';
  return;
 }
 if(!action)return;
 let joinedSession=null,frame=null,pollHandle=null,joining=false;
 const say=t=>{notice.textContent=t};
 function closeRoom(){
  if(video){video.innerHTML='';video.style.display='none'}
  frame=null;joinedSession=null;
 }
 async function join(invite){
  if(joining)return;joining=true;
  action.innerHTML='<span class="pill">Connexion à ta classe…</span>';
  try{
   const {data,error}=await window.nsSupabase.functions.invoke('nour-live',{
    body:{action:'student',session_id:invite.session_id,student_id:session.student_id,upload_token:session.upload_token}
   });
   if(error)throw error;
   if(!data?.room_slug||!data?.token)throw new Error(data?.error||'Invitation invalide ou délai dépassé.');
   if(globalMode){window.location.href='eleve-visio.html?session='+encodeURIComponent(invite.session_id);return}
   const sdk=await import('https://esm.sh/@digitalsamba/embedded-sdk');
   const DigitalSambaEmbedded=sdk.default||sdk.DigitalSambaEmbedded;
   if(!DigitalSambaEmbedded?.createControl)throw new Error('Le lecteur vidéo Digital Samba n’a pas pu être chargé.');
   video.style.display='block';video.innerHTML='';
   const control=DigitalSambaEmbedded.createControl({
    team:data.team_name||'nour-savoir',
    room:data.room_slug,
    token:data.token,
    root:video,
    roomSettings:{username:data.display_name||'Élève',appLanguage:'fr',videoEnabled:true,audioEnabled:true,showToolbar:true,showTopbar:true,joinScreenEnabled:true}
   });
   control.load({reportErrors:true,frameAttributes:{title:'Classe virtuelle NOUR & SAVOIR',allow:'camera; microphone; display-capture; autoplay; fullscreen'}});
   frame=control;joinedSession=invite.session_id;
   action.innerHTML='';say('Tu es dans la classe virtuelle. Bienvenue !');
  }catch(e){
   say(e.message||'Impossible de rejoindre la salle.');
   action.innerHTML='<button class="btn" id="nsLiveRetry">Réessayer</button>';
   $('#nsLiveRetry')?.addEventListener('click',()=>join(invite));
  }finally{joining=false}
 }
 async function poll(){
  try{
   const {data,error}=await window.nsSupabase.rpc('ns_student_live_invitation',{
    p_student_id:session.student_id,p_upload_token:session.upload_token
   });
   if(error)throw error;
   if(!data?.ok){say(data?.message||'Invitation indisponible.');return}
   if(data.status==='active'){
    if(joinedSession===data.session_id)return;
    const start=new Date(data.started_at).toLocaleTimeString('fr-FR',{hour:'2-digit',minute:'2-digit'});
    say('🔔 Ton cours commence ! Ta professeure t’attend depuis '+start+'. Rejoins la visioconférence maintenant.');
    if(globalMode){
     banner.style.display='block';
     action.innerHTML='<a href="eleve-visio.html" style="display:inline-block;background:#8066dc;color:#fff;text-decoration:none;padding:10px 15px;border-radius:12px;font-weight:900;font-size:12px">Ouvrir mon invitation →</a>';
    }else{
     action.innerHTML='<button class="btn" id="nsLiveJoin" style="font-size:14px;padding:14px 22px">Rejoindre le cours →</button>';
     $('#nsLiveJoin')?.addEventListener('click',()=>join(data));
    }
   }else if(data.status==='expired'){
    closeRoom();say('Le délai de 10 minutes est dépassé. Tu ne peux plus rejoindre cette séance. Contacte ta professeure.');
    if(globalMode)banner.style.display='none';else action.innerHTML='<span class="pill">Accès fermé</span>';
   }else if(data.status==='ended'){
    closeRoom();say('La professeure a terminé cette séance. À bientôt !');
    if(globalMode)banner.style.display='none';else action.innerHTML='<span class="pill">Cours terminé</span>';
   }else{
    if(!joinedSession){say('Aucun cours en direct pour le moment. Dès que ta professeure lancera une séance, tu recevras une invitation ici.');if(globalMode)banner.style.display='none';else action.innerHTML='<span class="pill">En attente d’un cours</span>'}
   }
  }catch(e){console.error('NOUR LIVE poll:',e);if(!joinedSession)say('Impossible de vérifier les invitations pour le moment. Réessaie dans un instant.')}
 }
 await poll();pollHandle=setInterval(poll,4000);
 window.addEventListener('beforeunload',()=>{if(pollHandle)clearInterval(pollHandle)});
})();