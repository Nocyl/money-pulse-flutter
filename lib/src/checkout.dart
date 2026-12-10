/// Aide côté APPLICATION (Flutter) : ouvrir une session de paiement créée par
/// VOTRE serveur. L'application ne détient jamais la clé secrète.
///
/// 1. Votre serveur crée la session (`mp.checkoutSessions.create(...)`, clé secrète)
///    et renvoie son identifiant `cs_…` à l'application.
/// 2. L'application ouvre [sessionUri] (navigateur, `url_launcher`, WebView).
/// 3. Votre serveur confirme le paiement par le webhook signé, jamais l'application.
class MoneyPulseCheckout {
  MoneyPulseCheckout._();

  static final RegExp _sessionId = RegExp(r'^cs_[a-z0-9]{24}$');

  /// Adresse de la page de paiement hébergée pour [sessionId].
  static Uri sessionUri(String sessionId, {String baseUrl = 'https://checkout.money-pulse.org'}) {
    if (!_sessionId.hasMatch(sessionId)) {
      throw ArgumentError.value(sessionId, 'sessionId', 'expected cs_ followed by 24 lowercase letters or digits');
    }
    final base = Uri.parse(baseUrl);
    if (base.scheme != 'https') {
      throw ArgumentError.value(baseUrl, 'baseUrl', 'must use https');
    }
    return base.replace(path: base.path.isEmpty ? '/' : base.path, queryParameters: {'session': sessionId});
  }
}
