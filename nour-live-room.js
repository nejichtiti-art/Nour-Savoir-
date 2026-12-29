/* NOUR LIVE — salle de visioconférence LiveKit.
   Les jetons sont créés uniquement par la fonction Supabase côté serveur. */
(async function () {
  const $ = (selector) => document.querySelector(selector);
  const params = new URLSearchParams(location.search);
  const role = params.get("role") === "teacher" ? "teacher" : "student";
  const sessionId = params.get("session_id") || "";
  const studentSession = (() => {
    try { return JSON.parse(sessionStorage.getItem("ns_session") || "null"); }
    catch (_) { return null; }
  })();

  const state = $("#roomState");
  const area = $("#videoArea");
  const people = $("#participantList");
  const loading = $("#loadingCard");
  const micButton = $("#micButton");
  const cameraButton = $("#cameraButton");
  const screenButton = $("#screenButton");
  const leaveButton = $("#leaveButton");
  const endButton = $("#endButton");
  const timer = $("#callTimer");
  let room = null;
  let connectedAt = 0;
  let timerHandle = null;
  let statusHandle = null;
  let micOn = true;
  let cameraOn = true;
  let screenOn = false;
  const tiles = new Map();

  function say(message, isError) {
    state.textContent = message;
    state.classList.toggle("error", !!isError);
  }

  function participantIcon(participant) {
    return participant.isLocal ? (role === "teacher" ? "👩‍🏫" : "🧑‍🎓") : "👤";
  }

  function ensureTile(participant) {
    const key = participant.identity || (participant.isLocal ? "local" : "remote");
    if (tiles.has(key)) return tiles.get(key);
    const tile = document.createElement("article");
    tile.className = "tile";
    tile.dataset.participant = key;
    const placeholder = document.createElement("div");
    placeholder.className = "tile-placeholder";
    const avatar = document.createElement("div");
    avatar.className = "avatar";
    avatar.textContent = participantIcon(participant);
    const text = document.createElement("span");
    text.textContent = participant.name || (participant.isLocal ? "Vous" : "Participant");
    placeholder.append(avatar, text);
    const name = document.createElement("div");
    name.className = "tile-name";
    name.textContent = (participant.name || (participant.isLocal ? "Vous" : "Participant")) + (participant.isLocal ? " · Vous" : "");
    tile.append(placeholder, name);
    area.appendChild(tile);
    const record = { tile, placeholder, name };
    tiles.set(key, record);
    loading?.remove();
    refreshPeople();
    return record;
  }

  function attachTrack(track, participant) {
    const item = ensureTile(participant);
    if (track.kind === "video") {
      const element = track.attach();
      element.className = "live-video";
      element.autoplay = true;
      element.playsInline = true;
      element.muted = !!participant.isLocal;
      item.tile.insertBefore(element, item.name);
      item.placeholder.style.display = "none";
      element.play?.().catch(() => {});
    } else if (track.kind === "audio" && !participant.isLocal) {
      const element = track.attach();
      element.autoplay = true;
      $("#remoteAudio").appendChild(element);
      element.play?.().catch(() => {});
    }
  }

  function detachTrack(track) {
    try { track.detach().forEach((element) => element.remove()); } catch (_) {}
  }

  function refreshPeople() {
    people.innerHTML = "";
    const participants = room ? [room.localParticipant, ...room.remoteParticipants.values()] : [];
    participants.forEach((participant) => {
      const item = document.createElement("div");
      item.className = "person";
      const ico = document.createElement("span");
      ico.className = "person-ico";
      ico.textContent = participantIcon(participant);
      const label = document.createElement("span");
      const name = document.createElement("b");
      name.textContent = participant.name || (participant.isLocal ? "Vous" : "Participant");
      const detail = document.createElement("small");
      detail.textContent = participant.isLocal ? "Votre appareil" : "Connecté à la classe";
      label.append(name, detail);
      item.append(ico, label);
      people.appendChild(item);
    });
    const count = document.querySelector("#participantCount");
    if (count) count.textContent = participants.length ? participants.length + (participants.length > 1 ? " CONNECTÉS" : " CONNECTÉ") : "EN ATTENTE";
    if (!participants.length) {
      people.innerHTML = '<div class="person"><span class="person-ico">⌛</span><span><b>Connexion en cours</b><small>En attente des participants</small></span></div>';
    }
  }

  function removeParticipant(participant) {
    const key = participant.identity;
    const item = tiles.get(key);
    if (item) item.tile.remove();
    tiles.delete(key);
    refreshPeople();
  }

  const chatMessages = $("#chatMessages");
  const chatInput = $("#chatInput");
  const chatSend = $("#chatSend");
  function addChatMessage(name, message, mine) {
    if (!chatMessages) return;
    chatMessages.querySelector(".chat-empty")?.remove();
    const item = document.createElement("div");
    item.className = "chat-message" + (mine ? " mine" : "");
    const author = document.createElement("b");
    author.textContent = name || "Participant";
    const content = document.createElement("span");
    content.textContent = message;
    item.append(author, content);
    chatMessages.appendChild(item);
    chatMessages.scrollTop = chatMessages.scrollHeight;
  }

  function startTimer() {
    connectedAt = Date.now();
    timerHandle = setInterval(() => {
      const seconds = Math.floor((Date.now() - connectedAt) / 1000);
      timer.textContent = String(Math.floor(seconds / 60)).padStart(2, "0") + ":" + String(seconds % 60).padStart(2, "0");
    }, 1000);
  }

  function setButtonsEnabled(enabled) {
    [micButton, cameraButton, screenButton, leaveButton].forEach((button) => { button.disabled = !enabled; });
    if (role === "teacher") endButton.disabled = !enabled;
    if (chatInput) chatInput.disabled = !enabled;
    if (chatSend) chatSend.disabled = !enabled;
  }

  async function getAccess() {
    if (!window.nsSupabase) throw new Error("La connexion à la base de données n’a pas démarré.");
    if (!sessionId) throw new Error("Cette invitation ne contient pas de numéro de séance.");
    if (role === "student" && (!studentSession || studentSession.role !== "student" || !studentSession.student_id || !studentSession.upload_token)) {
      throw new Error("Reconnecte-toi avec ton code élève pour accéder à la classe.");
    }
    if (role === "teacher") {
      try {
        const pending = JSON.parse(sessionStorage.getItem("ns_livekit_preissued") || "null");
        if (pending && pending.role === "teacher" && pending.session_id === sessionId &&
            pending.token && pending.url && Date.now() - Number(pending.created_at || 0) < 5 * 60 * 1000) {
          sessionStorage.removeItem("ns_livekit_preissued");
          return pending;
        }
      } catch (_) {
        sessionStorage.removeItem("ns_livekit_preissued");
      }
    }
    const body = role === "teacher"
      ? { action: "teacher", session_id: sessionId }
      : { action: "student", session_id: sessionId, student_id: studentSession.student_id, upload_token: studentSession.upload_token };
    const { data, error } = await window.nsSupabase.functions.invoke("nour-livekit", { body });
    if (error) throw new Error(error.message || "Impossible de vérifier l’invitation.");
    if (!data || data.ok !== true || !data.url || !data.token) {
      throw new Error(data?.error || "Accès refusé ou service vidéo non configuré.");
    }
    return data;
  }

  async function connect() {
    try {
      say("Vérification de votre invitation…");
      endButton.hidden = role !== "teacher";
      leaveButton.hidden = role === "teacher";
      $("#backLink").href = role === "teacher" ? "prof-codes.html" : "eleve-visio.html";
      $("#roomTitle").textContent = role === "teacher" ? "Ta salle de cours est prête" : "Bienvenue dans ta classe !";
      $("#roomSubtitle").textContent = role === "teacher" ? "Espace professeure · pilote ta séance en direct." : "Installe-toi, ta professeure va te rejoindre.";
      $("#panelTitle").textContent = role === "teacher" ? "Tableau de contrôle" : "Les personnes du cours";
      $("#panelCaption").textContent = role === "teacher" ? "Surveille les présences et garde le contrôle de ta séance." : "Tu retrouveras ici ta professeure et les personnes présentes dans la salle.";
      if (params.get("preview") === "1") {
        endButton.hidden = true;
        loading?.remove();
        const previewLocal = role === "teacher"
          ? { identity: "teacher-preview", name: "Professeure", isLocal: true }
          : { identity: "student-preview", name: "Élève", isLocal: true };
        const previewRemote = role === "teacher"
          ? { identity: "student-preview", name: "Élève", isLocal: false }
          : { identity: "teacher-preview", name: "Professeure", isLocal: false };
        room = {
          localParticipant: previewLocal,
          remoteParticipants: new Map([[previewRemote.identity, previewRemote]])
        };
        ensureTile(previewLocal);
        ensureTile(previewRemote);
        refreshPeople();
        setButtonsEnabled(false);
        say("Aperçu de l’interface uniquement : aucune caméra ni connexion réelle n’est activée.");
        return;
      }
      const access = await getAccess();
      say("Connexion au serveur vidéo…");
      const sdk = await import("https://esm.sh/livekit-client@2.26.3");
      const { Room, RoomEvent } = sdk;
      room = new Room({ adaptiveStream: true, dynacast: true });

      room.on(RoomEvent.DataReceived, (payload, participant) => {
        try {
          const packet = JSON.parse(new TextDecoder().decode(payload));
          if (packet?.type === "chat" && typeof packet.text === "string") {
            const message = packet.text.trim().slice(0, 500);
            if (message) addChatMessage(participant?.name || "Participant", message, false);
          }
        } catch (_) {}
      });
      room.on(RoomEvent.TrackSubscribed, (track, publication, participant) => attachTrack(track, participant));
      room.on(RoomEvent.TrackUnsubscribed, (track) => detachTrack(track));
      room.on(RoomEvent.ParticipantConnected, (participant) => { ensureTile(participant); refreshPeople(); });
      room.on(RoomEvent.ParticipantDisconnected, (participant) => removeParticipant(participant));
      room.on(RoomEvent.LocalTrackPublished, (publication, participant) => {
        if (publication.track) attachTrack(publication.track, participant || room.localParticipant);
      });
      room.on(RoomEvent.Disconnected, () => {
        say("La connexion à la classe est terminée.");
        setButtonsEnabled(false);
      });
      room.on(RoomEvent.Reconnecting, () => say("Connexion interrompue. Tentative de reconnexion…"));
      room.on(RoomEvent.Reconnected, () => say("Connexion rétablie."));
      await room.connect(access.url, access.token);
      ensureTile(room.localParticipant);
      for (const participant of room.remoteParticipants.values()) ensureTile(participant);
      refreshPeople();
      const mediaWarnings = [];
      try {
        await room.localParticipant.setCameraEnabled(true);
        cameraOn = true;
      } catch (_) {
        cameraOn = false;
        mediaWarnings.push("caméra non autorisée");
      }
      try {
        await room.localParticipant.setMicrophoneEnabled(true);
        micOn = true;
      } catch (_) {
        micOn = false;
        mediaWarnings.push("micro non autorisé");
      }
      cameraButton.textContent = cameraOn ? "📷 Caméra active" : "🚫 Caméra coupée";
      cameraButton.classList.toggle("off", !cameraOn);
      micButton.textContent = micOn ? "🎙️ Micro actif" : "🔇 Micro coupé";
      micButton.classList.toggle("off", !micOn);
      say(mediaWarnings.length
        ? "Connecté à NOUR LIVE, mais " + mediaWarnings.join(" et ") + ". Vous pouvez autoriser les appareils dans le navigateur."
        : "Vous êtes connecté à NOUR LIVE.");
      setButtonsEnabled(true);
      startTimer();
      statusHandle = setInterval(async () => {
        if (role !== "student" || !room) return;
        try {
          const { data } = await window.nsSupabase.rpc("ns_livekit_student_invitation", {
            p_student_id: studentSession.student_id,
            p_upload_token: studentSession.upload_token
          });
          if (data?.status === "ended" || data?.status === "expired") {
            await leave(false);
            say(data.status === "ended" ? "La professeure a terminé cette séance." : "Le délai d’accès à cette séance est dépassé.", false);
          }
        } catch (_) {}
      }, 8000);
    } catch (error) {
      console.error("NOUR LIVE:", error);
      say(error.message || "Impossible de rejoindre la classe. Réessaie.", true);
      loading?.remove();
      const retry = document.createElement("button");
      retry.className = "control primary";
      retry.textContent = "Réessayer";
      retry.addEventListener("click", () => { retry.remove(); connect(); });
      area.appendChild(retry);
    }
  }

  async function leave(showMessage = true) {
    if (statusHandle) clearInterval(statusHandle);
    if (timerHandle) clearInterval(timerHandle);
    if (room) {
      try { await room.disconnect(); } catch (_) {}
      room = null;
    }
    setButtonsEnabled(false);
    if (showMessage) say("Vous avez quitté la classe.");
    window.setTimeout(() => {
      if (role === "teacher") location.href = "prof-codes.html";
      else location.href = "eleve-visio.html";
    }, showMessage ? 700 : 0);
  }

  micButton.addEventListener("click", async () => {
    if (!room) return;
    micOn = !micOn;
    await room.localParticipant.setMicrophoneEnabled(micOn);
    micButton.textContent = micOn ? "🎙️ Micro actif" : "🔇 Micro coupé";
    micButton.classList.toggle("off", !micOn);
  });

  cameraButton.addEventListener("click", async () => {
    if (!room) return;
    cameraOn = !cameraOn;
    await room.localParticipant.setCameraEnabled(cameraOn);
    cameraButton.textContent = cameraOn ? "📷 Caméra active" : "🚫 Caméra coupée";
    cameraButton.classList.toggle("off", !cameraOn);
  });

  screenButton.addEventListener("click", async () => {
    if (!room) return;
    try {
      screenOn = !screenOn;
      await room.localParticipant.setScreenShareEnabled(screenOn);
      screenButton.textContent = screenOn ? "Arrêter le partage" : "🖥️ Partager écran";
      screenButton.classList.toggle("off", screenOn);
    } catch (error) {
      screenOn = false;
      say("Le partage d’écran n’a pas pu démarrer : " + (error.message || "permission refusée"), true);
    }
  });

  $("#chatForm")?.addEventListener("submit", async (event) => {
    event.preventDefault();
    if (!room || !chatInput) return;
    const message = chatInput.value.trim().slice(0, 500);
    if (!message) return;
    chatSend.disabled = true;
    try {
      await room.localParticipant.publishData(
        new TextEncoder().encode(JSON.stringify({ type: "chat", text: message })),
        { reliable: true }
      );
      addChatMessage(role === "teacher" ? "Professeure · Vous" : "Vous", message, true);
      chatInput.value = "";
    } catch (error) {
      say("Le message n’a pas pu être envoyé.", true);
    } finally {
      chatSend.disabled = !room;
    }
  });

  leaveButton.addEventListener("click", () => leave(true));

  endButton.addEventListener("click", async () => {
    if (!room || !confirm("Terminer ce cours pour tous les participants ?")) return;
    endButton.disabled = true;
    say("Fermeture de la séance pour tous…");
    try {
      const { data, error } = await window.nsSupabase.functions.invoke("nour-livekit", {
        body: { action: "end", session_id: sessionId }
      });
      if (error || !data?.ok) throw new Error(data?.error || error?.message || "La fermeture n’a pas été confirmée.");
      await leave(false);
    } catch (error) {
      say(error.message || "Impossible de terminer la séance.", true);
      endButton.disabled = false;
    }
  });

  await connect();
  window.addEventListener("beforeunload", () => {
    if (statusHandle) clearInterval(statusHandle);
    if (timerHandle) clearInterval(timerHandle);
    try { room?.disconnect(); } catch (_) {}
  });
})();