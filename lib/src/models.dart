/// Represents a Money-Pulse API response.
class ApiResponse<T> {
  final bool success;
  final String? message;
  final T? data;

  ApiResponse({required this.success, this.message, this.data});

  factory ApiResponse.fromJson(
    Map<String, dynamic> json,
    T Function(Map<String, dynamic>)? fromData,
  ) {
    return ApiResponse(
      success: json['success'] ?? false,
      message: json['message'],
      data: json['data'] != null && fromData != null ? fromData(json['data']) : json['data'],
    );
  }
}

/// Represents a payment transaction.
class PaymentTransaction {
  final String id;
  final String status;
  final double amount;
  final String currency;
  final String? checkoutUrl;
  final String? reference;
  final Map<String, dynamic>? metadata;

  PaymentTransaction({
    required this.id,
    required this.status,
    required this.amount,
    required this.currency,
    this.checkoutUrl,
    this.reference,
    this.metadata,
  });

  factory PaymentTransaction.fromJson(Map<String, dynamic> json) {
    return PaymentTransaction(
      // L'API renvoie transactionId (et non id) : sans ceci l'identifiant restait vide.
      id: (json['transactionId'] ?? json['id'] ?? '').toString(),
      status: json['status'] ?? 'pending',
      amount: _toDouble(json['amount']),
      currency: json['currency'] ?? 'XOF',
      checkoutUrl: json['checkoutUrl'] ?? json['checkout_url'],
      reference: json['reference'],
      metadata: json['metadata'],
    );
  }
}

/// Represents a payout transaction.
class PayoutTransaction {
  final String id;
  final String status;
  final double amount;
  final String currency;
  final String? reference;
  final String? failureReason;

  PayoutTransaction({
    required this.id,
    required this.status,
    required this.amount,
    required this.currency,
    this.reference,
    this.failureReason,
  });

  factory PayoutTransaction.fromJson(Map<String, dynamic> json) {
    return PayoutTransaction(
      id: (json['transactionId'] ?? json['payoutId'] ?? json['id'] ?? '').toString(),
      status: json['status'] ?? 'pending',
      amount: _toDouble(json['amount']),
      currency: json['currency'] ?? 'XOF',
      reference: json['reference'],
      failureReason: json['failureReason'] ?? json['failure_reason'],
    );
  }
}

/// Customer information for a payment. Au moins [email] ou [phone].
class Customer {
  final String? email;
  final String? firstName;
  final String? lastName;
  final String? phone;

  Customer({
    this.email,
    this.firstName,
    this.lastName,
    this.phone,
  }) : assert(email != null || phone != null, 'Customer needs an email or a phone');

  Map<String, dynamic> toJson() => {
        if (email != null) 'email': email,
        // Noms des champs lus par l'API (first_name / last_name étaient ignorés).
        if (firstName != null) 'firstName': firstName,
        if (lastName != null) 'lastName': lastName,
        if (phone != null) 'phone': phone,
      };
}

/// Recipient information for a payout.
class Recipient {
  final String phone;

  /// Nom complet ; découpé en prénom / nom si [firstName] et [lastName] sont absents.
  final String? name;
  final String? firstName;
  final String? lastName;
  final String? email;
  final String? accountNumber;
  final String? bankCode;

  /// Ignoré par l'API (le pays du virement est le paramètre `country` de
  /// `payouts.create`). Gardé pour compatibilité.
  final String? country;

  Recipient({
    required this.phone,
    this.country,
    this.name,
    this.firstName,
    this.lastName,
    this.email,
    this.accountNumber,
    this.bankCode,
  });

  Map<String, dynamic> toJson() {
    var first = firstName;
    var last = lastName;
    if (first == null && last == null && name != null && name!.trim().isNotEmpty) {
      final parts = name!.trim().split(RegExp(r'\s+'));
      first = parts.first;
      if (parts.length > 1) last = parts.sublist(1).join(' ');
    }
    return {
      'phone': phone,
      if (first != null) 'firstName': first,
      if (last != null) 'lastName': last,
      if (email != null) 'email': email,
      if (accountNumber != null) 'accountNumber': accountNumber,
      if (bankCode != null) 'bankCode': bankCode,
    };
  }
}

/// Session de paiement hébergée (créée côté serveur avec la clé secrète).
class CheckoutSession {
  final String id;
  final String url;
  final String? expiresAt;
  final String? environment;

  CheckoutSession({required this.id, required this.url, this.expiresAt, this.environment});

  factory CheckoutSession.fromJson(Map<String, dynamic> json) => CheckoutSession(
        id: (json['id'] ?? '').toString(),
        url: (json['url'] ?? '').toString(),
        expiresAt: json['expiresAt']?.toString(),
        environment: json['environment']?.toString(),
      );
}

double _toDouble(Object? v) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v) ?? 0;
  return 0;
}
