# NOUR LIVE — LiveKit (branche de préparation)

Cette branche prépare une nouvelle salle vidéo sans désactiver Digital Samba sur `main`.

## Ce qui est ajouté
- `nour-live.html` et `nour-live-room.js` : interface de salle, vidéo/audio, micro, caméra, partage d’écran, minuterie et sortie.
- `supabase/functions/nour-livekit/index.ts` : émission serveur des jetons LiveKit après validation par les RPC existantes NOUR & SAVOIR ; fermeture de la salle par la professeure.
- Le parcours élève conserve la validation `ns_student_live_join`, donc le contrôle de l’invitation et du délai de 10 minutes reste côté base de données.
- Digital Samba reste présent sur `main` et peut servir de solution de secours.

## Configuration nécessaire avant tout vrai appel
Ajouter ces secrets dans Supabase > Edge Functions > Secrets :
- `LIVEKIT_URL` : URL WebSocket du projet LiveKit (commence généralement par `wss://`).
- `LIVEKIT_API_KEY` : clé API LiveKit.
- `LIVEKIT_API_SECRET` : secret API LiveKit.

Ne jamais placer le secret LiveKit dans `config.js`, dans le navigateur ou dans GitHub.
Déployer ensuite la fonction `nour-livekit` sur le projet Supabase.

## Vérifications avant remplacement de Digital Samba
1. Ouvrir la salle dans deux navigateurs/appareils différents.
2. Vérifier autorisations caméra/micro, audio bidirectionnel et reconnexion.
3. Vérifier que le parent/élève non invité ne peut pas obtenir de jeton.
4. Vérifier le refus d’accès après le délai de 10 minutes.
5. Vérifier que « Terminer pour tous » ferme réellement la salle.
6. Tester Chrome/Edge, Safari mobile et une connexion réseau restrictive.
7. Vérifier coûts et limites du fournisseur vidéo avant ouverture aux familles.

La page et le code ne constituent pas encore une visioconférence de production : les secrets, le déploiement de la fonction et les essais réels restent nécessaires.
