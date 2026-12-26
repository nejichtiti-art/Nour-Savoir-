# Activation de NOUR LIVE — Digital Samba

Le code d'intégration est dans `supabase/functions/nour-live/index.ts`. La Developer Key ne doit jamais être publiée dans le dépôt ou le navigateur.

## Étapes à effectuer une seule fois
1. Dans Supabase > SQL Editor, exécuter le fichier `NOUR_LIVE_DIGITAL_SAMBA_MIGRATION.sql`.
2. Dans Supabase > Edge Functions > Secrets, ajouter :
   - `DS_TEAM_ID` : Team ID Digital Samba.
   - `DS_DEVELOPER_KEY` : Developer Key Digital Samba.
3. Depuis la racine du dépôt, déployer :
   `supabase functions deploy nour-live --no-verify-jwt`
4. Tester avec un compte professeur et un élève de test sur deux appareils différents.

## Fonctionnalités prévues
- Salles privées créées automatiquement pour chaque cours.
- Jetons d'accès signés côté serveur.
- Caméra, micro, partage d'écran, chat et tableau blanc selon les options du compte Digital Samba.
- Accès réservé aux élèves invités.
- Délai de 10 minutes après le début du cours.
- Fermeture de séance par la professeure.

Ne jamais copier la Developer Key dans GitHub, dans `config.js`, ni dans une conversation. Tester l'accès et les autorisations avant d'utiliser la plateforme avec de vrais élèves.
