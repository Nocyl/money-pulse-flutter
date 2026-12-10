import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'exceptions.dart';

/// Vérification des webhooks Money-Pulse — à utiliser sur un SERVEUR Dart.
///
/// En-tête `X-MoneyPulse-Signature` = HMAC-SHA256 hexadécimal du corps BRUT,
/// avec le secret du webhook. Pour ignorer une livraison déjà traitée,
/// mémorisez l'en-tête `X-MoneyPulse-Delivery-Id`.
class MoneyPulseWebhooks {
  MoneyPulseWebhooks._();

  static final RegExp _hex64 = RegExp(r'^[0-9a-fA-F]{64}$');

  /// [rawBody] : `String` ou `List<int>` (octets reçus, sans re-sérialisation).
  static bool verifySignature(Object rawBody, String? signature, String secret) {
    if (secret.isEmpty || signature == null) return false;
    final sig = signature.trim().toLowerCase();
    if (!_hex64.hasMatch(sig)) return false;
    final bytes = rawBody is String ? utf8.encode(rawBody) : List<int>.from(rawBody as List<int>);
    final expected = Hmac(sha256, utf8.encode(secret)).convert(bytes).toString();
    // Comparaison à temps constant.
    var diff = 0;
    for (var i = 0; i < expected.length; i++) {
      diff |= expected.codeUnitAt(i) ^ sig.codeUnitAt(i);
    }
    return diff == 0;
  }

  /// Vérifie la signature puis renvoie l'événement `{event, created, data}`.
  static Map<String, dynamic> constructEvent(Object rawBody, String? signature, String secret) {
    if (!verifySignature(rawBody, signature, secret)) {
      throw MoneyPulseException('Invalid webhook signature', statusCode: 400, code: 'invalid_signature');
    }
    final text = rawBody is String ? rawBody : utf8.decode(rawBody as List<int>);
    final Object? event;
    try {
      event = jsonDecode(text);
    } on FormatException {
      throw MoneyPulseException('Invalid webhook payload', statusCode: 400, code: 'invalid_payload');
    }
    if (event is! Map<String, dynamic>) {
      throw MoneyPulseException('Invalid webhook payload', statusCode: 400, code: 'invalid_payload');
    }
    return event;
  }
}
