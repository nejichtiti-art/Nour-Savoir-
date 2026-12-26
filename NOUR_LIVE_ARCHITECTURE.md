# NOUR LIVE — intégration Digital Samba

## Objectif
Intégrer la salle de classe vidéo directement dans les espaces professeur et élève de NOUR & SAVOIR, avec invitations privées.

## Architecture actuelle
- Interface professeur : sélection des élèves, démarrage et fermeture de la séance.
- Interface élève : invitation et bouton pour rejoindre la salle.
- Supabase Auth + PostgreSQL : comptes, élèves invités, séances, statut et délai d'accès de 10 minutes.
- Edge Function `nour-live` : vérifie la session ou l'invitation, crée la salle Digital Samba privée et signe un jeton de salle de courte durée.
- Digital Samba Embedded : flux audio/vidéo, partage d'écran, chat et tableau blanc dans une iframe intégrée au site.

## Mise en service
1. Exécuter `NOUR_LIVE_DIGITAL_SAMBA_MIGRATION.sql` dans Supabase SQL Editor.
2. Ajouter `DS_TEAM_ID` et `DS_DEVELOPER_KEY` dans Supabase > Edge Functions > Secrets.
3. Déployer `supabase/functions/nour-live` avec Supabase CLI :
   `supabase functions deploy nour-live --no-verify-jwt`
4. Tester avec un compte professeur et un compte élève de test sur deux appareils.

## Sécurité
- La Developer Key n'est jamais envoyée au navigateur.
- Les salles sont privées et les jetons sont signés côté serveur avec une durée de validité de deux heures.
- Les élèves doivent être invités dans la séance et valider leur code d'accès.
- Le délai de 10 minutes après le démarrage est contrôlé par Supabase.
- La professeure peut terminer la séance pour tous ; les élèves détectent la fermeture par interrogation de l'état de séance.

## À valider avant usage réel
Le code est préparé mais l'intégration n'est pas considérée comme opérationnelle avant exécution de la migration, configuration des secrets, déploiement de la fonction et test réel de caméra, micro, partage d'écran et accès élève. Vérifier également les conditions de l'offre Digital Samba et la protection des données des mineurs.
