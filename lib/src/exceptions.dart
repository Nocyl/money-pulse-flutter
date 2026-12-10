/// Exception levée quand l'API Money-Pulse renvoie une erreur, ou quand le SDK
/// refuse une requête (clé publique, réseau, réponse invalide…).
class MoneyPulseException implements Exception {
  final String message;
  final int? statusCode;
  final Map<String, dynamic>? details;

  /// Code renvoyé par l'API (`errorCode`, ex. `EMAIL_NOT_VERIFIED`) ou par le
  /// SDK (`network_error`, `invalid_response`, `secret_key_required`…).
  final String? code;

  MoneyPulseException(this.message, {this.statusCode, this.details, this.code});

  /// Alias de [statusCode].
  int? get httpStatus => statusCode;

  @override
  String toString() => 'MoneyPulseException($statusCode${code != null ? ', $code' : ''}): $message';
}

/// Exception thrown when authentication fails.
class MoneyPulseAuthException extends MoneyPulseException {
  MoneyPulseAuthException(super.message, {String? code, super.details})
      : super(statusCode: 401, code: code ?? 'authentication_error');
}

/// Exception thrown when a resource is not found.
class MoneyPulseNotFoundException extends MoneyPulseException {
  MoneyPulseNotFoundException(super.message, {String? code, super.details})
      : super(statusCode: 404, code: code ?? 'not_found');
}
