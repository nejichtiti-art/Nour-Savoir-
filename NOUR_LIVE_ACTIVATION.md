# Activation de NOUR LIVE (JaaS)

La base de données, les invitations et les règles de retard sont dans NOUR_LIVE_SETUP.sql.
Le jeton vidéo sera signé côté serveur dans supabase/functions/jaas-token/index.ts. La clé privée ne doit jamais être publiée dans le dépôt ou le navigateur.

## 1. Créer le compte vidéo
Créer un compte développeur gratuit sur https://jaas.8x8.vc/. L'offre JaaS Dev affichée par 8x8 inclut 25 utilisateurs actifs mensuels.

## 2. Ajouter les secrets dans Supabase
Dans Supabase > Edge Functions > Secrets, définir :
- JAAS_APP_ID : identifiant de l'application JaaS (préfixe vpaas-magic-cookie-...)
- JAAS_API_KEY_ID : identifiant complet de clé (kid), au format vpaas-magic-cookie-APP_ID/KEY_ID
- JAAS_PRIVATE_KEY : contenu PEM complet de la clé privée, avec les retours à la ligne.

Ne jamais envoyer la clé privée dans un chat, ni l'ajouter à GitHub ou à config.js. Si elle est au format RSA PEM classique (BEGIN RSA PRIVATE KEY), la convertir au format PKCS#8 attendu par le serveur avec OpenSSL :\n\n    openssl pkcs8 -topk8 -nocrypt -in jaasauth.key -out jaasauth.pk8\n\nPuis copier le contenu de jaasauth.pk8 dans le secret JAAS_PRIVATE_KEY.

## 3. Déployer
1. Exécuter NOUR_LIVE_SETUP.sql dans Supabase SQL Editor.
2. Depuis le dossier du projet, déployer avec : supabase functions deploy jaas-token
3. Vérifier que les secrets Supabase sont présents.
4. Tester avec un élève de test et un appareil séparé. Autoriser caméra et micro dans le navigateur.

## Règles intégrées
- Seuls les élèves invités peuvent obtenir un jeton pour la salle.
- Le jeton de la professeure donne les droits de modération.
- L'accès élève expire 10 minutes après le démarrage de la séance.
- La professeure peut terminer la séance ; l'espace élève détecte alors la fermeture.
- Aucune clé secrète n'est exposée dans le JavaScript public.

Le tarif affiché par 8x8 prévoit 25 utilisateurs actifs mensuels gratuits sur JaaS Dev. La page tarif indique un possible dépassement facturé 0,99 USD par utilisateur actif mensuel supplémentaire : surveiller l'usage et vérifier la facturation avant de dépasser le quota.
