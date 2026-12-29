/* NOUR LIVE — contrôle d'invitation et accès côté élève. */
(async function () {
  const $ = (selector) => document.querySelector(selector);
  const session = (() => {
    try { return JSON.parse(sessionStorage.getItem("ns_session") || "null"); }
    catch (_) { return null; }
  })();
  let notice = $("#nsLiveStudentNotice");
  let action = $("#nsLiveStudentAction");
  const globalMode = !notice;
  let banner = null;

  if (globalMode) {
    banner = document.createElement("div");
    banner.style.cssText = "display:none;position:fixed;z-index:9999;left:16px;right:16px;bottom:16px;max-width:560px;margin:auto;padding:16px 18px;background:#fff;border:2px solid #8b70e9;border-radius:18px;box-shadow:0 16px 45px #30264f30;color:#30264f;font-family:Nunito,sans-serif";
    notice = document.createElement("div");
    notice.style.cssText = "font-weight:900;font-size:13px;line-height:1.5";
    action = document.createElement("div");
    action.style.cssText = "margin-top:10px";
    banner.append(notice, action);
    document.body.appendChild(banner);
  }

  if (!session || session.role !== "student" || !session.student_id || !session.upload_token) {
    if (notice) notice.textContent = "Reconnecte-toi avec ton code élève pour vérifier tes invitations.";
    return;
  }
  if (!action || !window.nsSupabase) return;

  const say = (message) => { notice.textContent = message; };
  function join(invite) {
    if (!invite?.session_id) return;
    window.location.href = "nour-live.html?role=student&session_id=" + encodeURIComponent(invite.session_id);
  }

  async function poll() {
    try {
      const { data, error } = await window.nsSupabase.rpc("ns_livekit_student_invitation", {
        p_student_id: session.student_id,
        p_upload_token: session.upload_token,
      });
      if (error) throw error;
      if (!data?.ok) {
        say(data?.message || "Invitation indisponible.");
        return;
      }

      if (data.status === "active") {
        const start = data.started_at
          ? new Date(data.started_at).toLocaleTimeString("fr-FR", { hour: "2-digit", minute: "2-digit" })
          : "";
        say("🔔 Ton cours commence ! Ta professeure t’attend" + (start ? " depuis " + start : "") + ". Rejoins la classe virtuelle.");
        if (globalMode) {
          banner.style.display = "block";
          action.innerHTML = '<a href="eleve-visio.html" style="display:inline-block;background:#8066dc;color:#fff;text-decoration:none;padding:10px 15px;border-radius:12px;font-weight:900;font-size:12px">Ouvrir mon invitation →</a>';
        } else {
          action.innerHTML = '<button class="btn" id="nsLiveJoin" style="font-size:14px;padding:14px 22px">Rejoindre le cours →</button>';
          $("#nsLiveJoin")?.addEventListener("click", () => join(data));
        }
      } else if (data.status === "expired") {
        say("Le délai de 10 minutes est dépassé. Tu ne peux plus rejoindre cette séance. Contacte ta professeure.");
        if (globalMode) banner.style.display = "none";
        else action.innerHTML = '<span class="pill">Accès fermé</span>';
      } else if (data.status === "ended") {
        say("La professeure a terminé cette séance. À bientôt !");
        if (globalMode) banner.style.display = "none";
        else action.innerHTML = '<span class="pill">Cours terminé</span>';
      } else {
        say("Aucun cours en direct pour le moment. Dès que ta professeure lancera une séance, tu recevras une invitation ici.");
        if (globalMode) banner.style.display = "none";
        else action.innerHTML = '<span class="pill">En attente d’un cours</span>';
      }
    } catch (error) {
      console.error("NOUR LIVE invitation:", error);
      say("Impossible de vérifier les invitations pour le moment. Réessaie dans un instant.");
    }
  }

  await poll();
  const pollHandle = setInterval(poll, 5000);
  window.addEventListener("beforeunload", () => clearInterval(pollHandle));
})();