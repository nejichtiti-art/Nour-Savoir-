# Mise en service de NOUR & SAVOIR

Ce guide décrit le branchement des services nécessaires au site. Les scripts SQL doivent être exécutés dans le projet Supabase déjà référencé par `config.js`.

## 1. Préparer le compte professeure

1. Dans Supabase, ouvrir **Authentication → Users**.
2. Créer le compte de la professeure avec son adresse e-mail et un mot de passe choisi directement par elle.
3. Ouvrir **SQL Editor** et exécuter, après avoir remplacé l'adresse :
   ```sql
   update public.profiles p
   set role = 'teacher'
   from auth.users u
   where p.user_id = u.id
     and lower(u.email) = lower('ADRESSE_EMAIL_PROFESSEURE');
   ```
4. Ne jamais communiquer le mot de passe de la professeure dans le code ou dans un dépôt GitHub.

## 2. Exécuter les migrations dans cet ordre

Dans **Supabase → SQL Editor → New query**, ouvrir et exécuter chaque fichier du dépôt, un par un, dans cet ordre :

1. `SUPABASE_SCHEMA.sql` — profils, élèves et codes d'accès.
2. `PARENT_PORTAL_SETUP.sql` — disponibilités, cours, réservations et portail parent.
3. `HOMEWORK_SYSTEM_SETUP.sql` — devoirs PDF, copies et stockage privé.
4. `CODES_ET_CALENDRIER_SYNC_SETUP.sql` — affichage sécurisé des codes et synchronisation du planning.
5. `FINANCE_ACCESS_SETUP.sql` — espace gestionnaire protégé par code.
6. `PRONUNCIATION_AUDIO_SETUP.sql` — bibliothèque audio de prononciation.
7. `NOUR_LIVE_SETUP.sql` — invitations vidéo sécurisées, salles communes et limite de retard de 10 minutes.

Attendre le message de réussite après chaque script. En cas d'erreur, ne pas passer au suivant : conserver le message d'erreur complet et corriger d'abord le script concerné.

**Important :** le script devoirs remplace la fonction de vérification des codes. La version actuelle renvoie aussi le jeton du portail parent, afin que la connexion parent continue de fonctionner après l'installation des devoirs.

## 3. Vérifier les réglages Supabase

- Vérifier que l'adresse du projet et la clé publique `publishable` dans `config.js` correspondent au projet Supabase.
- La clé publiée dans le navigateur est une clé publique : ne jamais mettre de clé `service_role` ou `sb_secret` dans un fichier du site.
- Dans **Authentication → URL Configuration**, définir l'URL du site en production et les URL de redirection autorisées.
- Vérifier que les buckets et politiques Storage sont présents après l'exécution des scripts.

## 4. Premier test fonctionnel

1. Se connecter comme professeure.
2. Créer un élève test avec un parcours arabe ou coran.
3. Vérifier que les deux codes (élève et parent) sont affichés dans la tour de contrôle.
4. Se déconnecter, ouvrir une fenêtre privée et tester le code élève.
5. Tester le code parent séparément.
6. Publier une disponibilité, réserver un cours test, puis vérifier le planning des deux côtés.
7. Attribuer un devoir PDF et vérifier qu'il apparaît dans l'espace élève.
8. Supprimer les données de test une fois les vérifications terminées.

## 5. Fonctions qui demandent encore un service ou une configuration externe

- **Paiements en ligne :** Stripe n'est pas activé. La création et la vérification du compte de paiement doivent être faites par la responsable du projet. Ne saisir aucune donnée bancaire dans GitHub.
- **Visioconférence NOUR LIVE :** exécuter `NOUR_LIVE_SETUP.sql`, créer l'application JaaS, renseigner ses secrets dans Supabase et déployer `supabase/functions/jaas-token`. Suivre `NOUR_LIVE_ACTIVATION.md` avant tout test réel.
- **Cours d'essai :** vérifier le parcours de demande et son traitement par la professeure avant de le présenter comme une réservation confirmée.
- **Mise en production :** après les migrations, tester les parcours réels sur le domaine Vercel, sur ordinateur et mobile. Le déploiement automatique ne prouve pas que les connexions ou les réservations fonctionnent.

## 6. Capacité et sécurité

Le schéma est organisé autour de Supabase et de politiques d'accès, mais la capacité de 1 000 élèves n'est pas considérée comme validée tant qu'un test de charge et un audit des règles d'accès n'ont pas été réalisés. Utiliser des comptes et des données de test avant toute ouverture aux familles.
