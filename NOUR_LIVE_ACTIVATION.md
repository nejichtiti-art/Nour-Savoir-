# NOUR LIVE — état de mise en service Digital Samba

## Déjà réalisé
- Migration SQL exécutée directement sur le projet Supabase `rlgadazpbbvjcdrfqsob`.
- Colonnes de stockage de l'identifiant et du slug Digital Samba ajoutées à `ns_live_sessions`.
- RPC mises à jour pour associer les salles privées et vérifier l'accès des élèves.
- Edge Function `nour-live` déployée et active (version 1), avec vérification des droits intégrée au code et `verify_jwt=false` à la passerelle afin que les élèves utilisant leur code élève puissent l'appeler.
- Pages professeur et élève mises à jour pour utiliser le SDK officiel `@digitalsamba/embedded-sdk`.
- Les fichiers concernés ne chargent plus Jitsi.

## Dernière configuration requise
Dans Supabase > Edge Functions > Secrets, ajouter ces deux valeurs :

- `DS_TEAM_ID` : Team ID affiché dans Digital Samba, rubrique Team.
- `DS_DEVELOPER_KEY` : Developer Key affichée dans la même rubrique.

Lien direct : https://supabase.com/dashboard/project/rlgadazpbbvjcdrfqsob/functions/secrets

Cliquer sur **Save**. Ne jamais copier la Developer Key dans GitHub, dans `config.js`, ni dans une conversation. Les Edge Functions lisent les secrets immédiatement, sans nouveau déploiement.

## Test de bout en bout
Une fois les secrets enregistrés :
1. Se connecter comme professeure.
2. Sélectionner un élève de test et démarrer une séance.
3. Vérifier la caméra, le micro et les commandes intégrées.
4. Se connecter comme élève sur un autre appareil et rejoindre la même séance.
5. Vérifier le refus après 10 minutes pour un nouvel arrivant, et la fermeture après terminaison par la professeure.

Ne pas utiliser avec de vrais enfants tant que ce test de bout en bout et les conditions du compte Digital Samba n'ont pas été vérifiés.

## Sécurité
- La Developer Key reste exclusivement côté serveur.
- Les salles sont privées et les jetons sont signés côté serveur avec une durée de validité de deux heures.
- Les élèves doivent être invités à la séance et fournir leur code d'accès.
- La règle de 10 minutes est contrôlée par Supabase.
- Les avertissements SECURITY DEFINER de Supabase doivent être examinés périodiquement ; les RPC de visioconférence pour les élèves valident leur upload token avant de retourner les données de séance.
