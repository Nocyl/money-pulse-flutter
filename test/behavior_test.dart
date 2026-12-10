// Comportement des méthodes qui existaient déjà en 2.0.3 (faux serveur HTTP, aucun appel réseau).
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:moneypulse/moneypulse.dart';
import 'package:test/test.dart';

const sk = 'mp_test_sk_aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';

void main() {
  late List<http.BaseRequest> calls;
  late List<String> bodies;

  MoneyPulse client(List<http.Response> replies) {
    calls = [];
    bodies = [];
    return MoneyPulse(
      apiKey: sk,
      httpClient: MockClient((req) async {
        calls.add(req);
        bodies.add(req.body);
        return replies.length > 1 ? replies.removeAt(0) : replies.first;
      }),
    );
  }

  http.Response json(int status, Object body) =>
      http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

  test('paiement : identifiant lu sur transactionId (réponse réelle de l\'API)', () async {
    final mp = client([
      json(201, {
        'success': true,
        'data': {
          'transactionId': 'tx_1',
          'status': 'pending',
          'amount': 1000,
          'currency': 'XOF',
          'checkoutUrl': 'https://pay.example/x'
        }
      })
    ]);
    final p =
        await mp.payments.create(amount: 1000, currency: 'XOF', country: 'CI', customer: Customer(email: 'a@b.co'));
    expect(p.id, 'tx_1');
    expect(p.checkoutUrl, 'https://pay.example/x');
  });

  test('paiement : clé d\'idempotence générée automatiquement', () async {
    final mp = client([
      json(201, {
        'success': true,
        'data': {'transactionId': 'tx_1'}
      })
    ]);
    await mp.payments.create(amount: 1000, currency: 'XOF', country: 'CI', customer: Customer(email: 'a@b.co'));
    expect(calls.single.headers['Idempotency-Key'], isNotEmpty);
  });

  test('virement : clé d\'idempotence générée automatiquement', () async {
    final mp = client([
      json(201, {
        'success': true,
        'data': {'transactionId': 'po_1'}
      })
    ]);
    await mp.payouts.create(
        amount: 1000, currency: 'XOF', country: 'CI', recipient: Recipient(phone: '+2250700000000', country: 'CI'));
    expect(calls.single.headers['Idempotency-Key'], isNotEmpty);
  });

  test('client : prénom et nom envoyés en firstName / lastName (champs lus par l\'API)', () async {
    final mp = client([
      json(201, {
        'success': true,
        'data': {'transactionId': 'tx_1'}
      })
    ]);
    await mp.payments.create(
        amount: 1000,
        currency: 'XOF',
        country: 'CI',
        customer: Customer(email: 'a@b.co', firstName: 'Awa', lastName: 'Diallo'));
    final sent = jsonDecode(bodies.single)['customer'];
    expect(sent['firstName'], 'Awa');
    expect(sent['lastName'], 'Diallo');
    expect(sent.containsKey('first_name'), isFalse);
  });

  test('réponse non JSON : MoneyPulseException avec le statut', () async {
    final mp = client([http.Response('<html>Bad gateway</html>', 502)]);
    await expectLater(mp.payments.getStatus('tx_1'),
        throwsA(isA<MoneyPulseException>().having((e) => e.statusCode, 'statusCode', 502)));
  });

  test('identifiant encodé dans l\'adresse', () async {
    final mp = client([
      json(200, {
        'success': true,
        'data': {'transactionId': 'x'}
      })
    ]);
    await mp.payments.getStatus('../admin');
    expect(calls.single.url.path.contains('/../'), isFalse);
  });
}
