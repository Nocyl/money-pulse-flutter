/// Money-Pulse SDK pour Dart et Flutter.
///
/// `MoneyPulse` (clé secrète) est destiné à un SERVEUR Dart. Dans une
/// application mobile, n'embarquez jamais la clé secrète : utilisez
/// `MoneyPulseCheckout.sessionUri` avec une session créée par votre serveur.
library;

export 'src/checkout.dart';
export 'src/client.dart';
export 'src/exceptions.dart';
export 'src/models.dart';
export 'src/version.dart';
export 'src/webhooks.dart';
