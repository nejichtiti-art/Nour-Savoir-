# NOUR LIVE — architecture et mise en service

## Objectif
Construire une salle de classe virtuelle propriétaire côté interface et métier, intégrée au site NOUR & SAVOIR. La vidéo repose sur LiveKit (WebRTC/SFU) plutôt que sur l'interface d'un service de réunion externe.

## Architecture cible
- Interface web NOUR LIVE : salle professeure et salle élève, tuiles vidéo, barre de commandes, chat, réactions, lever la main et tableau blanc.
- Supabase Auth + PostgreSQL : comptes, élèves invités, séances, statut et délai d'accès de 10 minutes.
- Edge Function `nour-live-token` : vérifie l'identité et l'invitation via les RPC existantes, puis signe un jeton LiveKit à durée limitée. Les secrets vidéo restent exclusivement côté serveur.
- LiveKit SFU : transporte les flux audio/vidéo et les données de participants.
- TURN : relais réseau configuré avec LiveKit pour les réseaux restrictifs.
- Stockage Supabase : à ajouter ultérieurement pour les ressources de tableau blanc et les éventuels documents partagés.

## Phase 1 — socle sécurisé
Le dossier `supabase/functions/nour-live-token` contient le premier endpoint de génération de jetons. Il ne fonctionne pas avant la configuration des secrets LiveKit et son déploiement. Les pages actuelles utilisent encore Jitsi jusqu'à ce que le client LiveKit soit intégré et testé ; ne pas supprimer l'ancien parcours avant validation des deux rôles.

## Secrets à configurer dans Supabase
- `LIVEKIT_URL` : URL WebSocket du projet LiveKit (wss://...).
- `LIVEKIT_API_KEY` : clé API LiveKit.
- `LIVEKIT_API_SECRET` : secret API LiveKit. Ne jamais le mettre dans GitHub, dans config.js ou dans le navigateur.

## Déploiement de la fonction
Depuis le dossier du projet :
```bash
supabase functions deploy nour-live-token --no-verify-jwt
```
La fonction valide elle-même la session professeure avec Supabase Auth. Pour les élèves, elle vérifie l'identifiant et le jeton d'accès via la RPC sécurisée existante. Les RPC SQL doivent déjà être installées.

## Phase 2 — client temps réel
Intégrer le SDK LiveKit côté navigateur dans les deux espaces :
- connexion avec le jeton court généré par la fonction ;
- caméra/micro avec gestion des permissions et des périphériques ;
- grille vidéo adaptative et partage d'écran ;
- commandes de salle et événements de départ/arrivée ;
- nettoyage de la connexion à la fin de la séance.

## Phase 3 — outils pédagogiques
Chat temps réel, réactions, main levée, tableau blanc synchronisé, partage de documents et commandes de modération.

## Sécurité et limites
- Ne jamais exposer le secret LiveKit dans le navigateur ou dans le dépôt.
- Les jetons sont limités à une salle et à une durée courte.
- Le serveur doit valider chaque invitation ; masquer un bouton dans l'interface ne constitue pas un contrôle d'accès.
- Tester avec deux appareils et plusieurs navigateurs avant toute utilisation réelle avec des enfants.
- L'hébergement LiveKit et le trafic vidéo peuvent être payants. Le coût dépend du nombre de participants, de la durée et du volume vidéo ; aucun budget nul ou fonctionnement illimité n'est garanti.
- La génération de jetons seule ne constitue pas une visioconférence terminée. Les pages Jitsi ne seront remplacées qu'après intégration et tests du client.
