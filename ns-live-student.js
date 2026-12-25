// NOUR LIVE — notifications de séance et accès vidéo de l'élève.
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
 if(!session||session.role!=='student'||!session.student_id||!session.upload_token){if(notice)notice.textContent='Reconnecte-toi avec ton code élève pour vérifier tes invitations.';return}
 if(!action)return;
 let joinedSession=null,api=null,pollHandle=null,joining=false;
 const say=(t)=>{notice.textContent=t};
 function loadApi(){return new Promise((resolve,reject)=>{if(window.JitsiMeetExternalAPI)return resolve();const s=document.createElement('script');s.src='https://meet.jit.si/external_api.js';s.onload=resolve;s.onerror=()=>reject(new Error('Le service vidéo Jitsi ne répond pas.'));document.head.appendChild(s)})}
 async function join(invite){
  if(joining)return;joining=true;action.innerHTML='<span class="pill">Connexion à la salle…</span>';
  try{
   const {data,error}=await window.nsSupabase.rpc('ns_student_live_join',{p_session_id:invite.session_id,p_student_id:session.student_id,p_upload_token:session.upload_token});
   if(error)throw error;if(!data?.ok||!data?.room_name)throw new Error(data?.message||'Invitation invalide ou délai dépassé.');
   await loadApi();video.style.display='block';action.innerHTML='';
   api=new JitsiMeetExternalAPI('meet.jit.si',{roomName:data.room_name,parentNode:video,width:'100%',height:'100%',userInfo:{displayName:data.student_name||'Élève'},configOverwrite:{prejoinPageEnabled:true,startWithAudioMuted:false,startWithVideoMuted:false,disableDeepLinking:true},interfaceConfigOverwrite:{TOOLBAR_BUTTONS:['microphone','camera','chat','tileview','fullscreen','hangup']}});
   joinedSession=invite.session_id;say('Tu es dans la classe virtuelle. Bienvenue !');
   api.addListener('readyToClose',()=>{if(api){api.dispose();api=null}video.style.display='none';say('Tu as quitté la visioconférence.')});
  }catch(e){say(e.message||'Impossible de rejoindre la salle.');action.innerHTML='<button class="btn" id="nsLiveRetry">Réessayer</button>';$('#nsLiveRetry')?.addEventListener('click',()=>join(invite))}
  finally{joining=false}
 }
 async function poll(){
  try{
   const {data,error}=await window.nsSupabase.rpc('ns_student_live_invitation',{p_student_id:session.student_id,p_upload_token:session.upload_token});
   if(error)throw error;
   if(!data?.ok){say(data?.message||'Invitation indisponible.');return}
   if(data.status==='active'){
    if(joinedSession===data.session_id){return}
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
    if(api){api.executeCommand('hangup');api.dispose();api=null;if(video)video.style.display='none'}
    say('Le délai de 10 minutes est dépassé. Tu ne peux plus rejoindre cette séance. Contacte ta professeure.');
    if(globalMode){banner.style.display='none'}else{action.innerHTML='<span class="pill">Accès fermé</span>'}
   }else if(data.status==='ended'){
    if(api){api.executeCommand('hangup');api.dispose();api=null;if(video)video.style.display='none'}
    say('La professeure a terminé cette séance. À bientôt !');
    if(globalMode){banner.style.display='none'}else{action.innerHTML='<span class="pill">Cours terminé</span>'}
   }else{
    if(!joinedSession){say('Aucun cours en direct pour le moment. Dès que ta professeure lancera une séance, tu recevras une invitation ici.');if(globalMode){banner.style.display='none'}else{action.innerHTML='<span class="pill">En attente d’un cours</span>'}}
   }
  }catch(e){console.error('NOUR LIVE poll:',e);if(!joinedSession)say('Impossible de vérifier les invitations pour le moment. Réessaie dans un instant.')}
 }
 await poll();pollHandle=setInterval(poll,4000);
 window.addEventListener('beforeunload',()=>{if(pollHandle)clearInterval(pollHandle);if(api)api.dispose()});
})();
