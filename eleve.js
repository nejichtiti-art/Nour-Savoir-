/* Fonctions communes de l'espace élève. Les données de démonstration ne sont pas présentées comme des résultats réels. */
(function(){
 const session=(()=>{try{return JSON.parse(sessionStorage.getItem('ns_session')||'null')}catch{return null}})();
 const page=location.pathname.split('/').pop();
 const publicStudentPages=['eleve.html','eleve-lecons.html','eleve-exercices.html','eleve-devoirs.html','eleve-progres.html','eleve-planning.html','eleve-visio.html','espace-coran.html','espace-arabe.html'];
 const parentPreviewPages=['espace-coran.html','espace-arabe.html'];
 if(publicStudentPages.includes(page)&&(!session||(session.role!=='student'&&!(session.role==='parent'&&parentPreviewPages.includes(page))))){
   location.replace('connexion.html');
   return;
 }
 document.querySelectorAll('.quizopt').forEach(b=>b.addEventListener('click',()=>{
   const group=b.parentElement;
   group.querySelectorAll('.quizopt').forEach(x=>x.classList.remove('correct','wrong'));
   b.classList.add(b.dataset.ok==='1'?'correct':'wrong');
   const msg=group.querySelector('.feedback');
   if(msg)msg.textContent=b.dataset.ok==='1'?'Bravo ! Tu as trouvé la bonne réponse ⭐':'Presque ! Réessaie, tu vas y arriver 💪';
 }));
 document.querySelectorAll('[data-check]').forEach(b=>b.addEventListener('click',()=>{
   b.textContent='✓ Terminé !';b.disabled=true;b.classList.add('soft');
 }));
 document.querySelectorAll('a[href="connexion.html"]').forEach(a=>a.addEventListener('click',()=>{
   sessionStorage.removeItem('ns_session');
 }));
 if(session?.role==='student'&&publicStudentPages.includes(page)){
   const live=document.createElement('script');live.src='ns-live-student.js';document.body.appendChild(live);
 }
})();
