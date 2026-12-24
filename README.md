# NOUR & SAVOIR

Plateforme d'apprentissage de l'arabe et du Coran : espaces élève, parent et professeure.

## Mise en service

Lire **[MISE_EN_SERVICE.md](MISE_EN_SERVICE.md)** avant toute ouverture aux familles. Il contient l'ordre des migrations Supabase et le protocole de test.

## Développement

- Site statique déployé via Vercel.
- Supabase pour l'authentification, les données et le stockage.
- La clé `publishable` du navigateur est publique ; ne jamais ajouter de clé secrète ou `service_role` au dépôt.

## État du projet

Le dépôt contient les pages et plusieurs modules connectés à Supabase. Cela ne signifie pas que chaque parcours a été testé en production. Réservations, devoirs, accès parent, audio, finances, visioconférence et paiements doivent être validés séparément. La visioconférence et les paiements Stripe nécessitent encore leurs intégrations externes.
