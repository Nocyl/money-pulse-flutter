// Nouveautés 2.2.0 : sécurité, sessions, remboursements, webhooks.
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:moneypulse/moneypulse.dart';
import 'package:test/test.dart';

const sk = 'mp_test_sk_aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const pk = 'mp_test_pk_bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';

void main() {
  late List<http.Request> calls;

  MoneyPulse client(List<Object> replies, {int maxRetries = 2}) {
    calls = [];
    return MoneyPulse(
      apiKey: sk,
      maxRetries: maxRetries,
      retryDelay: Duration.zero,
      httpClient: MockClient((req) async {
        calls.add(req);
        final next = replies.removeAt(0);
        if (next is Exception) throw next;
        return next as http.Response;
      }),
    );
  }

  http.Response json(int status, Object body) =>
      http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

  test('version', () => expect(moneyPulseSdkVersion, '2.2.0'));

  test('clé publique refusée', () {
    expect(() => MoneyPulse(apiKey: pk),
        throwsA(isA<MoneyPulseAuthException>().having((e) => e.code, 'code', 'secret_key_required')));
  });

  test('HTTPS obligatoire sauf localhost', () {
    expect(() => MoneyPulse(apiKey: sk, baseUrl: 'http://api.example.com/api/v1'), throwsA(isA<MoneyPulseException>()));
    expect(MoneyPulse(apiKey: sk, baseUrl: 'http://localhost:3000/api/v1'), isA<MoneyPulse>());
  });

  test('en-têtes : version du SDK, redirections refusées', () async {
    final mp = client([
      json(200, {
        'success': true,
        'data': {'status': 'pending'}
      })
    ]);
    await mp.payments.getStatus('tx_1');
    expect(calls.single.headers['X-SDK'], 'moneypulse-dart/$moneyPulseSdkVersion');
    expect(calls.single.followRedirects, isFalse);
  });

  test('paiement : même clé d\'idempotence à la nouvelle tentative', () async {
    final mp = client([
      http.Response('down', 503),
      json(201, {
        'success': true,
        'data': {'transactionId': 'tx_1'}
      })
    ]);
    final p = await mp.payments.create(amount: 1000, currency: 'XOF', customer: Customer(phone: '+2250700000000'));
    expect(p.id, 'tx_1');
    expect(calls.length, 2);
    expect(calls[0].headers['Idempotency-Key'], calls[1].headers['Idempotency-Key']);
  });

  test('remboursement : jamais relancé, champ paymentId', () async {
    final mp = client([
      json(500, {'success': false, 'error': 'Internal error.'}),
      json(201, {})
    ]);
    await expectLater(mp.refunds.create(paymentId: 'tx_1', amount: 500), throwsA(isA<MoneyPulseException>()));
    expect(calls.length, 1);
    expect(jsonDecode(calls.single.body)['paymentId'], 'tx_1');
  });

  test('code d\'erreur de l\'API conservé', () async {
    final mp = client([
      json(403, {'success': false, 'error': 'Account email is not verified.', 'errorCode': 'EMAIL_NOT_VERIFIED'})
    ]);
    await expectLater(
        mp.payments.getStatus('tx_1'),
        throwsA(isA<MoneyPulseException>()
            .having((e) => e.code, 'code', 'EMAIL_NOT_VERIFIED')
            .having((e) => e.statusCode, 'statusCode', 403)));
  });

  test('erreur réseau : message sans la clé', () async {
    final mp = client([Exception('boom $sk')], maxRetries: 0);
    await expectLater(
        mp.payments.getStatus('tx_1'),
        throwsA(isA<MoneyPulseException>()
            .having((e) => e.message.contains(sk), 'contient la clé', isFalse)
            .having((e) => e.code, 'code', 'network_error')));
  });

  test('sessions de paiement', () async {
    final mp = client([
      json(201, {
        'success': true,
        'data': {
          'id': 'cs_aaaaaaaaaaaaaaaaaaaaaaaa',
          'url': 'https://checkout.money-pulse.org/?session=cs_aaaaaaaaaaaaaaaaaaaaaaaa',
          'expiresAt': 'x',
          'environment': 'sandbox'
        }
      })
    ]);
    final s = await mp.checkoutSessions
        .create(amount: 1000, currency: 'XOF', reference: 'CMD-1', returnUrl: 'https://shop.example/merci');
    expect(calls.single.url.path, '/api/v1/checkout-sessions');
    expect(jsonDecode(calls.single.body)['returnUrl'], 'https://shop.example/merci');
    expect(s.id, startsWith('cs_'));
    expect(s.url, contains('session='));
  });

  test('adresse de la page à partir d\'un identifiant de session (côté application)', () {
    final u = MoneyPulseCheckout.sessionUri('cs_aaaaaaaaaaaaaaaaaaaaaaaa');
    expect(u.toString(), 'https://checkout.money-pulse.org/?session=cs_aaaaaaaaaaaaaaaaaaaaaaaa');
    expect(() => MoneyPulseCheckout.sessionUri('cs_../evil'), throwsArgumentError);
  });

  test('statut d\'un virement', () async {
    final mp = client([
      json(200, {
        'success': true,
        'data': {'id': 'po_1', 'status': 'completed', 'amount': 1, 'currency': 'XOF'}
      })
    ]);
    final p = await mp.payouts.retrieve('po_1');
    expect(calls.single.url.path, '/api/v1/payouts/po_1/status');
    expect(p.status, 'completed');
  });

  test('webhooks : signature et événement', () {
    final body = '{"event":"payment.succeeded","created":1,"data":{"transactionId":"tx_1"}}';
    final sig = Hmac(sha256, utf8.encode('whsec')).convert(utf8.encode(body)).toString();
    expect(MoneyPulseWebhooks.verifySignature(body, sig, 'whsec'), isTrue);
    expect(MoneyPulseWebhooks.verifySignature(body, sig, 'autre'), isFalse);
    expect(MoneyPulseWebhooks.verifySignature(body, 'zz', 'whsec'), isFalse);
    expect(MoneyPulseWebhooks.verifySignature(body, sig, ''), isFalse);
    expect(MoneyPulseWebhooks.verifySignature(body, null, 'whsec'), isFalse);
    expect(MoneyPulseWebhooks.constructEvent(body, sig, 'whsec')['data']['transactionId'], 'tx_1');
    expect(() => MoneyPulseWebhooks.constructEvent(body, 'bad', 'whsec'),
        throwsA(isA<MoneyPulseException>().having((e) => e.code, 'code', 'invalid_signature')));
  });

  test('identifiant vide, « . » ou « .. » refusé sans appel', () async {
    final mp = client([]);
    for (final bad in ['.', '..', '']) {
      await expectLater(mp.payouts.retrieve(bad),
          throwsA(isA<MoneyPulseException>().having((e) => e.code, 'code', 'validation_error')));
    }
    expect(calls, isEmpty);
  });

  test('succès au corps vide refusé (invalid_response)', () async {
    final mp = client([http.Response('', 200)]);
    await expectLater(mp.payouts.retrieve('po_1'),
        throwsA(isA<MoneyPulseException>().having((e) => e.code, 'code', 'invalid_response')));
  });
}
