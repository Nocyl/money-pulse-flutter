# Changelog

## 2.2.0 — 2026-12-10

Version alignée sur les autres SDK Money-Pulse. La 2.1.0 n'a jamais été publiée : son contenu (ci-dessous) est inclus.

### Sécurité
- **Clé secrète et application mobile** : la documentation proposait de compiler la clé secrète dans l'application (`String.fromEnvironment('MP_API_KEY')`) ; n'importe qui peut l'extraire d'un APK/IPA. Nouvelle méthode : votre serveur crée une session de paiement, l'application ouvre `MoneyPulseCheckout.sessionUri(sessionId)`. `MoneyPulse(apiKey: …)` est documenté « serveur uniquement ».
- Clé publique (`mp_…_pk_…`) refusée par `MoneyPulse` (code `secret_key_required`).
- `baseUrl` en HTTPS obligatoire (http seulement pour localhost) ; redirections jamais suivies ; délai d'attente (30 s par défaut).
- Identifiants encodés dans les adresses ; la clé n'apparaît plus dans `toString()` ni dans les erreurs réseau.

### Corrigé
- Un identifiant vide, `.` ou `..` est refusé (`validation_error`) sans appel : l'adresse retirait ces segments et l'appel visait une autre route.
- Un succès au corps vide lève `invalid_response` au lieu de renvoyer un objet vide.
- **Identifiant vide** : `PaymentTransaction.id` lisait `id`, l'API renvoie `transactionId` → `getStatus(payment.id)` était impossible. (Idem `checkoutUrl`.)
- **Idempotence promise mais absente** : la documentation annonçait une clé générée automatiquement, le code n'en envoyait aucune. Paiements et virements reçoivent maintenant une clé (générateur cryptographique), réutilisée à chaque nouvelle tentative.
- `Customer` envoyait `first_name` / `last_name`, ignorés par l'API : envoyés en `firstName` / `lastName`.
- `Recipient.name` était ignoré (le bénéficiaire apparaissait « N/A ») : découpé en `firstName` / `lastName`, ou passez-les directement.
- Réponse non JSON (page 502 d'un proxy) : `MoneyPulseException` avec le statut, au lieu d'une `FormatException`.
- Le code d'erreur de l'API (`errorCode`, ex. `EMAIL_NOT_VERIFIED`) est disponible dans `e.code`.
- Le dossier `.dart_tool/` (chemins de la machine de développement) n'est plus dans le dépôt.

### Changements de types (à vérifier à la compilation)
- `Customer.email` devient facultatif (`String?`) : l'API accepte un e-mail **ou** un téléphone. Un code qui lit `customer.email` comme `String` doit ajouter `!` ou `??`.
- `Recipient.country` devient facultatif (`String?`) : il n'a jamais été lu par l'API (le pays est le paramètre `country` de `payouts.create`).
- `country` devient facultatif dans `payments.create` et `payouts.create` (déduit du téléphone E.164 par l'API).

### Ajouté
- `checkoutSessions.create()` (clé secrète, serveur) et `MoneyPulseCheckout.sessionUri()` (application).
- `payouts.retrieve()` (GET /payouts/{id}/status), `refunds.create / retrieve / list`.
- `MoneyPulseWebhooks.verifySignature()` / `constructEvent()` pour un serveur Dart (comparaison à temps constant).
- `payments.create` : paramètres `reference` et `methodCode`.
- Nouvelles tentatives automatiques (réseau, 5xx) seulement pour les lectures et les écritures avec clé d'idempotence ; options `timeout`, `maxRetries`, `retryDelay`.
- `typedef MoneyPulseClient = MoneyPulse`, `MoneyPulseException.code` et `httpStatus`, constante `moneyPulseSdkVersion`.
- Paquet Dart pur (fonctionne dans Flutter et sur un serveur Dart) ; 18 tests (`dart test`), `dart analyze` sans remarque.
- Publication automatique : analyse et tests obligatoires avant `pub publish`.

## 2.1.0 — non publiée (contenu inclus dans 2.2.0)

- Ajout de `mp.billing.{plans,customers,subscriptions,usage}` (facturation récurrente : abonnements + usage pour les utilisateurs finaux de votre application).
- **Correctif critique** : `payouts.create()` appelait `POST /payouts`, une route qui attend un corps différent (`destinationDetails`) de celui envoyé (`recipient`) — le destinataire du virement était silencieusement remplacé par des valeurs vides, sans erreur. Utilise désormais `POST /payments/payouts/initiate`, qui lit correctement `recipient`.
- Correctif : `methodCode` du payout était envoyé en `method_code` (non reconnu côté backend pour cette route) — corrigé en `methodCode`.

## 2.0.3 — 2026-07-01

- Harmonisation de version avec les autres SDKs Money-Pulse.


## 2.0.0 — 2026-06-30

- Synchronisation depuis le monorepo Money-Pulse.
- Corrections et mises à jour du client HTTP et des modèles.


## 1.0.0 — 2026-04-23

- Première release publique du SDK Flutter Money-Pulse.
- Client HTTP pour initier des paiements et payouts.
- Modèles typés (Payment, Payout, Customer, ApiException).
- Support multi-passerelles via l'orchestrateur Money-Pulse.
- Compatible Flutter >= 3.10 et Dart >= 3.0.
