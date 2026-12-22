/* Accès NOUR & SAVOIR via Supabase Auth et fonctions SQL. */
(function(){
  const client=window.nsSupabase;
  if(!client) throw new Error("Supabase n'est pas initialisé. Vérifie config.js et le script Supabase.");

  window.NSAccess={
    async teacherSignIn(email,password){
      const {data,error}=await client.auth.signInWithPassword({email,password});
      if(error) throw new Error("Connexion Supabase : "+error.message);
      if(!data.user) throw new Error("Aucun utilisateur retourné par Supabase.");

      const {data:profile,error:profileError}=await client
        .from("profiles")
        .select("role")
        .eq("user_id",data.user.id)
        .maybeSingle();

      if(profileError) throw new Error("Lecture du profil : "+profileError.message);
      if(!profile || profile.role!=="teacher"){
        await client.auth.signOut();
        throw new Error("Le compte est connecté, mais son profil n'a pas le rôle teacher. Vérifie public.profiles.");
      }
      return data.user;
    },

    async find(code){
      const normalized=String(code||"").trim().toUpperCase();
      if(normalized.length<10) return null;
      const {data,error}=await client.rpc("verify_access_code",{p_code:normalized});
      if(error) throw new Error("Vérification du code : "+error.message);
      if(!data || data.ok!==true) return null;
      return data;
    },

    async save(item){
      const {data,error}=await client.rpc("create_student_access",{
        p_parent_name:item.parentName,
        p_child_name:item.childName,
        p_track:item.track,
        p_student_code:item.studentCode,
        p_parent_code:item.parentCode
      });
      if(error) throw new Error("Enregistrement Supabase : "+error.message);
      if(!data || data.ok!==true) throw new Error("Supabase n'a pas confirmé la création des accès.");
      return data;
    },

    async signOut(){
      const {error}=await client.auth.signOut();
      if(error) throw error;
    }
  };
})();