# NOUR LIVE — LiveKit (branche de préparation)

Cette branche prépare une nouvelle salle vidéo sans désactiver Digital Samba sur `main`.

## Ce qui est ajouté
- `nour-live.html` et `nour-live-room.js` : interface de salle, vidéo/audio, micro, caméra, partage d’écran, minuterie et sortie.
- `supabase/functions/nour-livekit/index.ts` : émission serveur des jetons LiveKit après validation par les RPC existantes NOUR & SAVOIR ; fermeture de la salle par la professeure.
- Le parcours élève conserve la validation `ns_student_live_join`, donc le contrôle de l’invitation et du délai de 10 minutes reste côté base de données.
- Digital Samba reste présent sur `main` et peut servir de solution de secours.

## Base de données\n\nLa migration `supabase/migrations/20261229125000_nour_livekit_access.sql` ajoute les RPC `ns_livekit_student_invitation` et `ns_livekit_student_join`. Elles ont été créées dans le projet Supabase de développement pour cette préversion. Elles ne remplacent pas les RPC Digital Samba existantes.\n\n## Configuration nécessaire avant tout vrai appel
Ajouter ces secrets dans Supabase > Edge Functions > Secrets :
- `LIVEKIT_URL` : URL WebSocket du projet LiveKit (commence généralement par `wss://`).
- `LIVEKIT_API_KEY` : clé API LiveKit.
- `LIVEKIT_API_SECRET` : secret API LiveKit.

Ne jamais placer le secret LiveKit dans `config.js`, dans le navigateur ou dans GitHub.
La fonction `nour-livekit` est déjà déployée en parallèle de l’ancienne fonction `nour-live`. Lorsqu’on reproduira ce projet dans un autre environnement, déployer la migration puis la fonction Edge.

## Vérifications avant remplacement de Digital Samba
1. Ouvrir la salle dans deux navigateurs/appareils différents.
2. Vérifier autorisations caméra/micro, audio bidirectionnel et reconnexion.
3. Vérifier que le parent/élève non invité ne peut pas obtenir de jeton.
4. Vérifier le refus d’accès après le délai de 10 minutes.
5. Vérifier que « Terminer pour tous » ferme réellement la salle.
6. Tester Chrome/Edge, Safari mobile et une connexion réseau restrictive.
7. Vérifier coûts et limites du fournisseur vidéo avant ouverture aux familles.

La page et le code ne constituent pas encore une visioconférence de production : les secrets, le déploiement de la fonction et les essais réels restent nécessaires.
\n\n## État de cette préversion\n\nLa branche Vercel sert uniquement de prévisualisation. Aucun appel audio/vidéo réel n’est possible tant que les trois secrets LiveKit ne sont pas définis côté Supabase. Ne pas fusionner cette branche sur `main` avant les tests professeur/élève sur deux appareils et la validation de la solution vidéo par l’adulte responsable.