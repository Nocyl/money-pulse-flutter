# Money-Pulse — SDK Dart et Flutter

SDK officiel pour [Money-Pulse](https://money-pulse.org) : paiements Mobile Money et cartes, virements, sessions de paiement hébergées. Paquet Dart pur : fonctionne dans une application Flutter (iOS, Android, Web) et sur un serveur Dart.

## Deux usages, deux clés

| Où | Quoi | Clé |
|---|---|---|
| **Votre serveur** (Dart, Node, PHP, Python…) | Créer paiements, sessions, virements, remboursements | **Secrète** `mp_live_sk_…` (`mp_test_sk_…` en test) |
| **L'application Flutter** | Ouvrir la page de paiement d'une session créée par le serveur | **Aucune** |

> ⚠️ Ne compilez **jamais** la clé secrète dans une application (`--dart-define`, fichier `.env`, code) : n'importe qui peut l'extraire de l'APK ou de l'IPA et vider votre compte. `MoneyPulse(apiKey: …)` est réservé au serveur.

## Installation

```bash
dart pub add moneypulse      # ou : flutter pub add moneypulse
```

## 1. Sur votre serveur : créer une session de paiement

```dart
import 'dart:io';
import 'package:moneypulse/moneypulse.dart';

final mp = MoneyPulse(apiKey: Platform.environment['MONEYPULSE_SECRET_KEY']!);

final session = await mp.checkoutSessions.create(
  amount: 25000,
  currency: 'XOF',
  reference: 'CMD-12345',
  returnUrl: 'https://votre-site.com/merci', // domaine déclaré dans votre application Money-Pulse
);
// Renvoyez session.id (cs_…) à l'application. Le montant ne quitte jamais votre serveur.
```

Les SDK serveur Node, PHP et Python ont la même méthode (`checkoutSessions.create` / `checkout_sessions.create`).

## 2. Dans l'application : ouvrir la page de paiement

```dart
import 'package:moneypulse/moneypulse.dart';
import 'package:url_launcher/url_launcher.dart';

// sessionId reçu de VOTRE serveur (jamais de clé dans l'application)
final uri = MoneyPulseCheckout.sessionUri(sessionId);
await launchUrl(uri, mode: LaunchMode.externalApplication); // ou une WebView
```

Au retour, demandez à **votre serveur** si la commande est payée. La seule preuve de paiement est le webhook signé reçu par le serveur, jamais un paramètre d'adresse ou un retour d'écran, qu'un utilisateur peut modifier.

## 3. Sur votre serveur : webhook signé

```dart
import 'dart:io';
import 'package:moneypulse/moneypulse.dart';

Future<void> handleWebhook(HttpRequest req) async {
  final body = await req.fold<List<int>>(<int>[], (a, b) => a..addAll(b)); // corps BRUT
  try {
    final event = MoneyPulseWebhooks.constructEvent(
      body, req.headers.value('x-moneypulse-signature'), Platform.environment['MP_WEBHOOK_SECRET']!);
    // Ignorez une livraison déjà traitée : req.headers.value('x-moneypulse-delivery-id')
    if (event['event'] == 'payment.succeeded') {
      // vérifiez montant + devise par rapport à la commande, puis livrez
    }
    req.response.statusCode = 200;
  } on MoneyPulseException {
    req.response.statusCode = 401;
  }
  await req.response.close();
}
```

## Autres opérations (serveur)

```dart
// Paiement direct
final payment = await mp.payments.create(
  amount: 10000,
  currency: 'XOF',
  customer: Customer(phone: '+2250700000000'),
  methodCode: 'orange_ci',
  callbackUrl: 'https://votre-serveur.com/webhook',
);
final status = await mp.payments.getStatus(payment.id);

// Virement
final payout = await mp.payouts.create(
  amount: 50000,
  currency: 'XOF',
  country: 'CI',
  recipient: Recipient(phone: '+2250700000000', firstName: 'Jean', lastName: 'Kouassi'),
  methodCode: 'orange_ci',
);
await mp.payouts.retrieve(payout.id);

// Remboursement (jamais relancé automatiquement)
await mp.refunds.create(paymentId: payment.id, amount: 5000, reason: 'Article retourné');
```

Paiements et virements reçoivent automatiquement une clé `Idempotency-Key`, réutilisée si le SDK refait la requête après une coupure : pas de double débit.

## Tests sans argent réel

Utilisez vos clés de test (`mp_test_sk_…`). Il n'existe pas de paramètre `simulate` dans ce SDK.

## Erreurs

```dart
try {
  await mp.payments.create(...);
} on MoneyPulseException catch (e) {
  print(e.message);    // description lisible
  print(e.code);       // ex. 'EMAIL_NOT_VERIFIED', 'network_error'
  print(e.statusCode); // 400, 401, 403…
}
```

| Code | Cause |
|---|---|
| `secret_key_required` | Clé publique donnée au client serveur |
| `EMAIL_NOT_VERIFIED` | E-mail du compte propriétaire de la clé non vérifié |
| `network_error` | Pas de réponse (réseau, délai) |
| `invalid_response` | Réponse illisible (ex. page d'erreur d'un proxy) |
| `invalid_signature` | Webhook mal signé (vérifier le secret) |

## Apparence

Le SDK ne transporte aucune couleur : la page de paiement applique la charte Money-Pulse (bleu et noir) ou la couleur de votre marque, réglée dans le tableau de bord.

## Développement

```bash
dart pub get
dart analyze
dart test     # aucun appel réseau
```

## Liens

- Documentation : <https://money-pulse.org/documentation>
- pub.dev : <https://pub.dev/packages/moneypulse>
- Support : <support@money-pulse.org>

## Licence

MIT © NOCYL-PULSE
