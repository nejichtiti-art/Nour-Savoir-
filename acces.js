/* Accès NOUR & SAVOIR via Supabase Auth et fonctions SQL. */
(function(){
  const client=window.nsSupabase;
  if(!client) throw new Error("Supabase n'est pas initialisé. Vérifie config.js et le script Supabase.");

  window.NSAccess={
    async staffSignIn(email,password,expectedRole){
      const {data,error}=await client.auth.signInWithPassword({email,password});
      if(error) throw new Error("Connexion Supabase : "+error.message);
      if(!data.user) throw new Error("Aucun utilisateur retourné par Supabase.");

      const {data:profile,error:profileError}=await client
        .from("profiles")
        .select("role,is_admin,status")
        .eq("user_id",data.user.id)
        .maybeSingle();

      if(profileError) throw new Error("Lecture du profil : "+profileError.message);
      const active=profile?.status==="active";
      const allowed=expectedRole==="admin"
        ? (profile?.is_admin===true || profile?.role==="admin")
        : profile?.role===expectedRole;
      if(!profile || !active || !allowed){
        await client.auth.signOut();
        throw new Error(!active ? "Ce compte est suspendu ou inactif." : "Ce compte ne possède pas le rôle demandé.");
      }
      return data.user;
    },

    async teacherSignIn(email,password){
      return this.staffSignIn(email,password,"teacher");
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
