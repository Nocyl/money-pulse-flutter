import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import 'exceptions.dart';
import 'models.dart';
import 'version.dart';

/// Client Money-Pulse — SERVEUR UNIQUEMENT.
///
/// Il s'authentifie avec votre clé SECRÈTE (`mp_live_sk_…` / `mp_test_sk_…`).
/// Ne l'embarquez JAMAIS dans une application mobile ou web : n'importe qui
/// peut l'extraire du paquet installé. Dans l'application, ouvrez une session
/// créée par votre serveur avec [MoneyPulseCheckout.sessionUri].
///
/// ```dart
/// // Sur votre serveur Dart :
/// final mp = MoneyPulse(apiKey: Platform.environment['MONEYPULSE_SECRET_KEY']!);
/// final session = await mp.checkoutSessions.create(
///   amount: 5000, currency: 'XOF', reference: 'CMD-1234',
///   returnUrl: 'https://votre-site.com/merci',
/// );
/// // renvoyer session.id (cs_…) à l'application
/// ```
class MoneyPulse {
  final String apiKey;
  final String baseUrl;
  final Duration timeout;

  /// Nouvelles tentatives sur erreur réseau ou 5xx : lectures, et écritures
  /// portant une clé d'idempotence (paiements, virements) seulement.
  final int maxRetries;
  final Duration retryDelay;
  final http.Client _httpClient;

  late final PaymentResource payments;
  late final PayoutResource payouts;
  late final BillingResource billing;
  late final CheckoutSessionResource checkoutSessions;
  late final RefundResource refunds;

  MoneyPulse({
    required this.apiKey,
    this.baseUrl = 'https://api.money-pulse.org/api/v1',
    http.Client? httpClient,
    this.timeout = const Duration(seconds: 30),
    this.maxRetries = 2,
    this.retryDelay = const Duration(seconds: 1),
  }) : _httpClient = httpClient ?? http.Client() {
    if (apiKey.isEmpty) {
      throw MoneyPulseAuthException('apiKey is required');
    }
    if (RegExp(r'^mp_(live|test)_pk_').hasMatch(apiKey)) {
      throw MoneyPulseAuthException(
        'This client needs your SECRET key (mp_live_sk_… / mp_test_sk_…), on a server. '
        'The public key is only for the hosted checkout page.',
        code: 'secret_key_required',
      );
    }
    final u = Uri.tryParse(baseUrl);
    final local = u != null && const ['localhost', '127.0.0.1', '::1'].contains(u.host);
    if (u == null || !(u.scheme == 'https' || (u.scheme == 'http' && local))) {
      throw MoneyPulseException('baseUrl must use https (http only for localhost)', code: 'invalid_base_url');
    }
    payments = PaymentResource(this);
    payouts = PayoutResource(this);
    billing = BillingResource(this);
    checkoutSessions = CheckoutSessionResource(this);
    refunds = RefundResource(this);
  }

  @override
  String toString() => 'MoneyPulse(baseUrl: $baseUrl)'; // jamais la clé

  /// Sends an authenticated request to the Money-Pulse API.
  ///
  /// [idempotencyKey], si fourni, est transmis dans le header
  /// `Idempotency-Key` : une nouvelle tentative avec la même clé ne créera
  /// pas d'opération en double côté serveur.
  Future<Map<String, dynamic>> request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? queryParams,
    String? idempotencyKey,
  }) async {
    final verb = method.toUpperCase();
    if (!const ['GET', 'POST', 'PUT', 'DELETE'].contains(verb)) {
      throw MoneyPulseException('Unsupported HTTP method: $method');
    }
    final base = Uri.parse('$baseUrl$path');
    final uri = (queryParams == null || queryParams.isEmpty) ? base : base.replace(queryParameters: queryParams);
    final headers = {
      'X-Api-Key': apiKey,
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      'X-SDK': 'moneypulse-dart/$moneyPulseSdkVersion',
      if (idempotencyKey != null) 'Idempotency-Key': idempotencyKey,
    };
    final attempts = 1 + ((verb == 'GET' || idempotencyKey != null) ? max(0, maxRetries) : 0);

    MoneyPulseException? last;
    for (var attempt = 0; attempt < attempts; attempt++) {
      if (attempt > 0 && retryDelay > Duration.zero) {
        await Future<void>.delayed(retryDelay * pow(2, attempt - 1).toInt());
      }
      http.Response response;
      try {
        final req = http.Request(verb, uri)
          ..headers.addAll(headers)
          // Jamais de redirection : la clé partirait vers l'hôte de destination.
          ..followRedirects = false;
        if (body != null && verb != 'GET') req.body = jsonEncode(body);
        response = await http.Response.fromStream(await _httpClient.send(req).timeout(timeout));
      } on TimeoutException {
        last = MoneyPulseException('Request timed out', code: 'network_error');
        continue;
      } catch (_) {
        // Message générique : l'erreur d'origine peut contenir l'adresse ou des en-têtes.
        last = MoneyPulseException('Network error while calling Money-Pulse', code: 'network_error');
        continue;
      }

      Object? decoded;
      if (response.body.isNotEmpty) {
        try {
          decoded = jsonDecode(response.body);
        } on FormatException {
          decoded = null;
        }
      } else {
        // Corps vide = pas de JSON : un succès vide est refusé plus bas.
        decoded = null;
      }
      final data = decoded is Map<String, dynamic> ? decoded : null;
      final status = response.statusCode;

      if (status >= 500) {
        last = MoneyPulseException(_message(data) ?? 'HTTP $status',
            statusCode: status,
            details: data,
            code: _code(data) ?? (data == null ? 'invalid_response' : 'server_error'));
        continue;
      }
      if (status >= 300 && status < 400) {
        throw MoneyPulseException('Unexpected redirect (HTTP $status)',
            statusCode: status, code: 'unexpected_redirect');
      }
      if (status == 401) {
        throw MoneyPulseAuthException(_message(data) ?? 'Unauthorized', code: _code(data), details: data);
      }
      if (status == 404) {
        throw MoneyPulseNotFoundException(_message(data) ?? 'Not found', code: _code(data), details: data);
      }
      if (status >= 400) {
        throw MoneyPulseException(_message(data) ?? 'Request failed',
            statusCode: status, details: data, code: _code(data) ?? 'unknown');
      }
      if (data == null) {
        throw MoneyPulseException('Invalid JSON response from Money-Pulse',
            statusCode: status, code: 'invalid_response');
      }
      return data;
    }
    throw last ?? MoneyPulseException('Request failed', code: 'network_error');
  }

  /// Closes the HTTP client.
  void close() => _httpClient.close();
}

/// Nom utilisé dans d'anciennes documentations.
typedef MoneyPulseClient = MoneyPulse;

String? _message(Map<String, dynamic>? data) {
  if (data == null) return null;
  final err = data['error'];
  if (err is String) return err;
  if (err is Map && err['message'] is String) return err['message'] as String;
  final msg = data['message'];
  return msg is String ? msg : null;
}

String? _code(Map<String, dynamic>? data) {
  if (data == null) return null;
  if (data['errorCode'] is String) return data['errorCode'] as String;
  final err = data['error'];
  if (err is Map && err['code'] is String) return err['code'] as String;
  return data['code'] is String ? data['code'] as String : null;
}

Map<String, dynamic> _dataOf(Map<String, dynamic> response) {
  final d = response['data'];
  return d is Map<String, dynamic> ? d : <String, dynamic>{};
}

final Random _random = Random.secure();

/// UUID v4 aléatoire (générateur cryptographique), utilisé comme clé d'idempotence.
String generateIdempotencyKey() {
  final b = List<int>.generate(16, (_) => _random.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

/// Encode un identifiant placé dans une adresse. Vide, « . » et « .. » sont
/// refusés : l'adresse les retire et l'appel viserait une autre route.
String _seg(String id) {
  if (id.isEmpty || id == '.' || id == '..') {
    throw MoneyPulseException('Invalid identifier', code: 'validation_error');
  }
  return Uri.encodeComponent(id);
}

/// Manages payment operations.
class PaymentResource {
  final MoneyPulse _client;
  PaymentResource(this._client);

  /// Initializes a new payment. Une clé d'idempotence est générée
  /// automatiquement si [idempotencyKey] n'est pas fourni.
  ///
  /// [country] est facultatif si `customer.phone` est un numéro E.164 valide.
  Future<PaymentTransaction> create({
    required double amount,
    required String currency,
    String? country,
    required Customer customer,
    String? callbackUrl,
    String? returnUrl,
    String? description,
    String? reference,
    String? methodCode,
    Map<String, dynamic>? metadata,
    String? idempotencyKey,
  }) async {
    final data = await _client.request(
      'POST',
      '/payments/initiate',
      body: {
        'amount': amount,
        'currency': currency,
        if (country != null) 'country': country,
        'customer': customer.toJson(),
        if (callbackUrl != null) 'callbackUrl': callbackUrl,
        if (returnUrl != null) 'returnUrl': returnUrl,
        if (description != null) 'description': description,
        if (reference != null) 'reference': reference,
        if (methodCode != null) 'methodCode': methodCode,
        if (metadata != null) 'metadata': metadata,
      },
      idempotencyKey: idempotencyKey ?? generateIdempotencyKey(),
    );
    return PaymentTransaction.fromJson(_dataOf(data));
  }

  /// Récupère le statut d'un paiement.
  Future<PaymentTransaction> getStatus(String transactionId) async {
    final data = await _client.request('GET', '/payments/${_seg(transactionId)}/status');
    return PaymentTransaction.fromJson(_dataOf(data));
  }
}

/// Manages payout operations.
class PayoutResource {
  final MoneyPulse _client;
  PayoutResource(this._client);

  /// Initializes a new payout (POST /payments/payouts/initiate, route qui lit
  /// bien `recipient`). Une clé d'idempotence est générée automatiquement si
  /// [idempotencyKey] n'est pas fourni.
  Future<PayoutTransaction> create({
    required double amount,
    required String currency,
    String? country,
    required Recipient recipient,
    String? methodCode,
    String? description,
    String? reference,
    Map<String, dynamic>? metadata,
    String? idempotencyKey,
  }) async {
    final data = await _client.request(
      'POST',
      '/payments/payouts/initiate',
      body: {
        'amount': amount,
        'currency': currency,
        if (country != null) 'country': country,
        'recipient': recipient.toJson(),
        if (methodCode != null) 'methodCode': methodCode,
        if (description != null) 'description': description,
        if (reference != null) 'reference': reference,
        if (metadata != null) 'metadata': metadata,
      },
      idempotencyKey: idempotencyKey ?? generateIdempotencyKey(),
    );
    return PayoutTransaction.fromJson(_dataOf(data));
  }

  /// Statut d'un virement (GET /payouts/{id}/status).
  Future<PayoutTransaction> retrieve(String payoutId) async {
    final data = await _client.request('GET', '/payouts/${_seg(payoutId)}/status');
    return PayoutTransaction.fromJson(_dataOf(data));
  }
}

/// Sessions de paiement hébergées (POST /checkout-sessions, clé secrète).
class CheckoutSessionResource {
  final MoneyPulse _client;
  CheckoutSessionResource(this._client);

  /// Crée une session. Le montant reste sur votre serveur : l'adresse
  /// renvoyée ne contient que l'identifiant `cs_…`. Jamais relancée automatiquement.
  Future<CheckoutSession> create({
    required double amount,
    required String currency,
    String? country,
    String? reference,
    String? description,
    String? customerEmail,
    String? customerPhone,
    String? merchantName,
    String? merchantLogo,
    String? returnUrl,
    int? expiresInMinutes,
  }) async {
    final data = await _client.request('POST', '/checkout-sessions', body: {
      'amount': amount,
      'currency': currency,
      if (country != null) 'country': country,
      if (reference != null) 'reference': reference,
      if (description != null) 'description': description,
      if (customerEmail != null || customerPhone != null)
        'customer': {
          if (customerEmail != null) 'email': customerEmail,
          if (customerPhone != null) 'phone': customerPhone,
        },
      if (merchantName != null) 'merchantName': merchantName,
      if (merchantLogo != null) 'merchantLogo': merchantLogo,
      if (returnUrl != null) 'returnUrl': returnUrl,
      if (expiresInMinutes != null) 'expiresInMinutes': expiresInMinutes,
    });
    return CheckoutSession.fromJson(_dataOf(data));
  }
}

/// Remboursements. Jamais relancés automatiquement (pas d'idempotence côté API).
class RefundResource {
  final MoneyPulse _client;
  RefundResource(this._client);

  Future<Map<String, dynamic>> create({required String paymentId, double? amount, String? reason}) async {
    final data = await _client.request('POST', '/refunds', body: {
      'paymentId': paymentId,
      if (amount != null) 'amount': amount,
      if (reason != null) 'reason': reason,
    });
    return _dataOf(data);
  }

  Future<Map<String, dynamic>> retrieve(String id) async =>
      _dataOf(await _client.request('GET', '/refunds/${_seg(id)}'));

  Future<List<dynamic>> list() async {
    final data = await _client.request('GET', '/refunds');
    final d = data['data'];
    return d is List ? d : const [];
  }
}

/// Facturation récurrente : abonnements + usage pour les utilisateurs
/// finaux de votre propre application (ex. les vendeurs qui utilisent
/// votre plateforme) -- pas pour Money-Pulse lui-même.
class BillingResource {
  final MoneyPulse _client;
  BillingResource(this._client) {
    plans = BillingPlansResource(_client);
    customers = BillingCustomersResource(_client);
    subscriptions = BillingSubscriptionsResource(_client);
    usage = BillingUsageResource(_client);
  }

  late final BillingPlansResource plans;
  late final BillingCustomersResource customers;
  late final BillingSubscriptionsResource subscriptions;
  late final BillingUsageResource usage;
}

class BillingPlansResource {
  final MoneyPulse _client;
  BillingPlansResource(this._client);

  Future<Map<String, dynamic>> create({
    required String code,
    required String name,
    String? description,
    required double priceAmount,
    required String priceCurrency,
    required String billingInterval, // 'monthly' | 'yearly'
    int? trialDays,
    double? usageFeePercent,
  }) async {
    final data = await _client.request('POST', '/billing/plans', body: {
      'code': code,
      'name': name,
      if (description != null) 'description': description,
      'priceAmount': priceAmount,
      'priceCurrency': priceCurrency,
      'billingInterval': billingInterval,
      if (trialDays != null) 'trialDays': trialDays,
      if (usageFeePercent != null) 'usageFeePercent': usageFeePercent,
    });
    return data['data'] as Map<String, dynamic>;
  }

  Future<List<dynamic>> list({bool includeInactive = false}) async {
    final data = await _client.request('GET', '/billing/plans', queryParams: {
      if (includeInactive) 'includeInactive': 'true',
    });
    return data['data'] as List<dynamic>;
  }

  Future<void> deactivate(String id) async {
    await _client.request('DELETE', '/billing/plans/${_seg(id)}');
  }
}

class BillingCustomersResource {
  final MoneyPulse _client;
  BillingCustomersResource(this._client);

  Future<Map<String, dynamic>> upsert({
    required String externalCustomerId,
    String? email,
    String? phone,
    String? name,
    required String country,
  }) async {
    final data = await _client.request('POST', '/billing/customers', body: {
      'externalCustomerId': externalCustomerId,
      if (email != null) 'email': email,
      if (phone != null) 'phone': phone,
      if (name != null) 'name': name,
      'country': country,
    });
    return data['data'] as Map<String, dynamic>;
  }
}

class BillingSubscriptionsResource {
  final MoneyPulse _client;
  BillingSubscriptionsResource(this._client);

  /// Retourne { subscription, invoice, checkoutUrl } -- checkoutUrl est le
  /// lien de paiement hébergé à présenter à l'utilisateur final (aucun
  /// débit automatique n'existe côté Money-Pulse).
  Future<Map<String, dynamic>> create({
    required String billingCustomerId,
    required String planCode,
  }) async {
    final data = await _client.request('POST', '/billing/subscriptions', body: {
      'billingCustomerId': billingCustomerId,
      'planCode': planCode,
    });
    return data['data'] as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> cancel(
    String id, {
    bool atPeriodEnd = true,
    String? reason,
  }) async {
    final data = await _client.request('POST', '/billing/subscriptions/${_seg(id)}/cancel', body: {
      'atPeriodEnd': atPeriodEnd,
      if (reason != null) 'reason': reason,
    });
    return data['data'] as Map<String, dynamic>;
  }
}

class BillingUsageResource {
  final MoneyPulse _client;
  BillingUsageResource(this._client);

  /// Enregistre un relevé d'usage (ex. commission sur une vente), agrégé à
  /// la prochaine facture de l'abonnement concerné.
  Future<Map<String, dynamic>> record({
    required String billingCustomerId,
    String? subscriptionId,
    required double quantity,
    required double unitAmount,
    required String currency,
    String? description,
  }) async {
    final data = await _client.request('POST', '/billing/usage', body: {
      'billingCustomerId': billingCustomerId,
      if (subscriptionId != null) 'subscriptionId': subscriptionId,
      'quantity': quantity,
      'unitAmount': unitAmount,
      'currency': currency,
      if (description != null) 'description': description,
    });
    return data['data'] as Map<String, dynamic>;
  }
}
