import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:indiebase/indiebase.dart';
import 'package:test/test.dart';

void main() {
  test(
      'uses the prepared store account during an outage only for its bearer session',
      () async {
    var requests = 0;
    final client = IndiebaseClient(
      baseUrl: 'https://app.example',
      sessionToken: 'first',
      httpClient: MockClient((request) async {
        requests++;
        if (requests > 1) throw http.ClientException('Runtime unavailable');
        return http.Response(
            '{"appleAppAccountToken":"71e86d34-4848-4121-b91a-3c10ec836499","googleObfuscatedAccountId":"a"}',
            200);
      }),
    );
    final prepared = await client.iap.account();
    expect((await client.iap.account()).appleAppAccountToken,
        prepared.appleAppAccountToken);
    expect(requests, 1);
    await expectLater(client.iap.verifyApple('transaction'),
        throwsA(isA<http.ClientException>()));
    client.auth.sessionToken = 'second';
    await expectLater(
        client.iap.account(), throwsA(isA<http.ClientException>()));
    client.close();
  });

  test('discards a pending store account response after a session switch',
      () async {
    final response = Completer<http.Response>();
    final client = IndiebaseClient(
      baseUrl: 'https://app.example',
      sessionToken: 'first',
      httpClient: MockClient((_) => response.future),
    );
    final pending = client.iap.account();
    client.auth.sessionToken = 'second';
    response.complete(http.Response(
        '{"appleAppAccountToken":"old","googleObfuscatedAccountId":"old"}',
        200));
    await expectLater(pending, throwsStateError);
    client.close();
  });

  test(
      'reads account access separately from renewal and starts a configured trial',
      () async {
    final client = IndiebaseClient(
        baseUrl: 'https://app.example',
        sessionToken: 'session',
        httpClient: MockClient((request) async {
          final payload = switch (request.url.path) {
            '/v1/entitlements/memberships' =>
              '{"memberships":[{"entitlementKey":"pro","source":"paddle","active":false,"status":"refunded","billingStatus":"active","autoRenews":true,"paddleCheckoutId":"check"}],"availableTrials":[{"entitlementKey":"basic","durationMinutes":47}]}',
            '/v1/entitlements/basic/trial' => '{"expiresAt":123}',
            '/v1/payments/checkouts/check/portal' =>
              '{"url":"https://customer-portal.paddle.com/example"}',
            _ => throw StateError('Unknown route')
          };
          expect(request.method,
              request.url.path.endsWith('/memberships') ? 'GET' : 'POST');
          return http.Response(payload, 200);
        }));
    final account = await client.entitlements.memberships();
    expect(account.memberships.single.active, isFalse);
    expect(account.memberships.single.autoRenews, isTrue);
    expect(account.availableTrials.single.durationMinutes, 47);
    expect(await client.entitlements.startTrial('basic'), 123);
    expect(
        (await client.payments.openBillingPortal(
                account.memberships.single.paddleCheckoutId!))
            .host,
        'customer-portal.paddle.com');
    client.close();
  });
  test('resends the verification email for the current session', () async {
    final client = IndiebaseClient(
      baseUrl: 'https://app.example',
      sessionToken: 'unverified',
      httpClient: MockClient((request) async {
        expect(request.url.path, '/v1/auth/verify-email/resend');
        expect(request.method, 'POST');
        expect(request.headers['Authorization'], 'Bearer unverified');
        return http.Response(
            '{"user":{"id":"u","emailVerified":false},'
            '"emailVerification":{"deliveryId":"d","status":"queued"}}',
            200);
      }),
    );
    expect(
        (await client.auth.resendVerificationEmail())
            .emailVerification
            ?.deliveryId,
        'd');
    client.close();
  });

  test('a previous logout cannot clear a newer session', () async {
    final pending = Completer<http.Response>();
    final client = IndiebaseClient(
        baseUrl: 'https://app.example',
        sessionToken: 'first',
        httpClient: MockClient((_) => pending.future));
    final logout = client.auth.logout();
    client.auth.sessionToken = 'second';
    pending.complete(http.Response('', 204));
    await logout;
    expect(client.auth.sessionToken, 'second');
    client.close();
  });

  test('reads shared membership and redeems with the current session',
      () async {
    final client = IndiebaseClient(
      baseUrl: 'https://app.example',
      sessionToken: 'member',
      httpClient: MockClient((request) async {
        expect(request.headers['Authorization'], 'Bearer member');
        expect(request.followRedirects, isFalse);
        if (request.url.path == '/v1/entitlements/access') {
          return http.Response(
              '{"entitlements":[],"consumableBalances":[]}', 200);
        }
        expect(request.url.path, '/v1/entitlements/redeem');
        expect(jsonDecode(request.body), {'code': 'code'});
        return http.Response('{"entitlementKey":"pro"}', 200);
      }),
    );
    expect((await client.entitlements.access()).entitlements, isEmpty);
    expect(await client.entitlements.redeem('code'), 'pro');
    client.close();
  });

  test('keeps pending client context isolated when the session changes',
      () async {
    final pending = Completer<http.Response>();
    final reports = <http.Request>[];
    final client = IndiebaseClient(
      baseUrl: 'https://app.example',
      sessionToken: 'first-session',
      httpClient: MockClient((request) async {
        if (request.url.path == '/v1/auth/client-context') {
          reports.add(request);
          if (reports.length == 1) return pending.future;
          return http.Response('', 204);
        }
        return http.Response(
          jsonEncode({
            'user': {'id': 'user-1', 'email': null, 'emailVerified': true}
          }),
          200,
        );
      }),
    );
    await client.auth.me();
    await Future<void>.delayed(Duration.zero);
    client.auth.sessionToken = 'second-session';
    await client.auth.me();
    await Future<void>.delayed(Duration.zero);
    expect(reports, hasLength(2));
    expect(reports.last.headers['Authorization'], 'Bearer second-session');
    pending.complete(http.Response('', 204));
    await Future<void>.delayed(Duration.zero);
    await client.auth.me();
    expect(reports, hasLength(2));
    client.close();
  });

  test('scopes plugin requests to a validated plugin slug', () async {
    late http.Request captured;
    final client = IndiebaseClient(
      baseUrl: 'https://app.example',
      apiKey: 'ib_pk_public',
      httpClient: MockClient((request) async {
        captured = request;
        return http.Response(jsonEncode({'update': null}), 200);
      }),
    );

    expect(
      await client.plugin('expo-updates').json<Map<String, Object?>>(
            'manifest?platform=ios',
          ),
      {'update': null},
    );
    expect(
      captured.url.toString(),
      'https://app.example/v1/plugins/expo-updates/manifest?platform=ios',
    );
    expect(() => client.plugin('../admin'), throwsArgumentError);
    expect(
      () => client.plugin('expo-updates').fetch('../admin'),
      throwsArgumentError,
    );
    expect(
      () => client.plugin('expo-updates').fetch('/%2e%2e/%2e%2e/health'),
      throwsArgumentError,
    );
    expect(
      () => client.plugin('expo-updates').fetch('/assets/%2Fadmin'),
      throwsArgumentError,
    );
  });

  for (final provider in AuthProvider.values) {
    test('refreshes ${provider.name} tokens with the current opaque session',
        () async {
      var calls = 0;
      final client = IndiebaseClient(
        baseUrl: 'https://app.example',
        sessionToken: 'opaque-session',
        httpClient: MockClient((request) async {
          expect(request.url.path, '/v1/auth/${provider.name}/refresh');
          expect(request.method, 'POST');
          expect(request.headers['authorization'], 'Bearer opaque-session');
          calls++;
          if (calls == 3) {
            return http.Response(
                jsonEncode({
                  'error': {
                    'code': 'tesla_reauthorization_required',
                    'message': 'Tesla authorization must be renewed',
                  },
                }),
                401);
          }
          return http.Response(
              jsonEncode({
                'refreshed': true,
                if (calls == 1) 'providerAccessToken': 'new-access',
                if (calls == 1) 'providerRefreshToken': 'new-refresh',
              }),
              200);
        }),
      );

      final result = await client.auth.refreshProviderTokens(provider);
      expect(result.refreshed, isTrue);
      expect(result.providerAccessToken, 'new-access');
      expect(result.providerRefreshToken, 'new-refresh');
      final hidden = await client.auth.refreshProviderTokens(provider);
      expect(hidden.refreshed, isTrue);
      expect(hidden.providerAccessToken, isNull);
      expect(hidden.providerRefreshToken, isNull);
      await expectLater(
          client.auth.refreshProviderTokens(provider),
          throwsA(
            isA<IndiebaseError>()
                .having((error) => error.code, 'code',
                    'tesla_reauthorization_required')
                .having((error) => error.status, 'status', 401),
          ));
      expect(client.auth.sessionToken, 'opaque-session');
    });
  }

  test('keeps the opaque session and sends both credentials', () async {
    final requests = <http.Request>[];
    final client = IndiebaseClient(
      baseUrl: 'https://app.example/',
      apiKey: 'ib_pk_public',
      httpClient: MockClient((request) async {
        requests.add(request);
        return http.Response(
          jsonEncode({
            if (request.url.path == '/v1/auth/login')
              'sessionToken': 'opaque-session',
            'user': {
              'id': 'user-1',
              'email': 'dev@example.com',
              'emailVerified': true,
            },
          }),
          200,
        );
      }),
    );

    await client.auth.login(
      email: 'dev@example.com',
      password: 'long-enough-password',
    );
    await client.auth.me();

    expect(requests.first.url.toString(), 'https://app.example/v1/auth/login');
    expect(requests.first.headers['x-indiebase-key'], 'ib_pk_public');
    expect(jsonDecode(requests.first.body), {
      'email': 'dev@example.com',
      'password': 'long-enough-password',
      'sessionTransport': 'bearer',
    });
    expect(requests.last.headers['authorization'], 'Bearer opaque-session');
  });

  test('encodes Unicode filenames and returns structured errors', () async {
    final requests = <http.Request>[];
    final client = IndiebaseClient(
      baseUrl: 'https://app.example',
      httpClient: MockClient((request) async {
        requests.add(request);
        if (request.url.path == '/v1/files') {
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'file': {
                  'id': 'file-1',
                  'filename': '设计图 🧪.txt',
                  'contentType': 'text/plain',
                  'size': 5,
                  'createdAt': 1,
                },
              }),
            ),
            201,
          );
        }
        return http.Response(
          jsonEncode({
            'error': {
              'code': 'invalid_credentials',
              'message': 'Invalid email or password',
            },
          }),
          401,
        );
      }),
    );

    final object = await client.storage.upload(
      filename: '设计图 🧪.txt',
      bytes: utf8.encode('hello'),
      contentType: 'text/plain',
    );
    expect(object.id, 'file-1');
    expect(
      requests.first.headers['x-indiebase-filename'],
      "UTF-8''%E8%AE%BE%E8%AE%A1%E5%9B%BE%20%F0%9F%A7%AA.txt",
    );

    await expectLater(
      client.auth.login(email: 'dev@example.com', password: 'wrong-password'),
      throwsA(
        isA<IndiebaseError>()
            .having((error) => error.code, 'code', 'invalid_credentials')
            .having((error) => error.status, 'status', 401),
      ),
    );
  });

  test('routes all Provider authentication through auth', () async {
    final client = IndiebaseClient(
      baseUrl: 'https://app.example',
      httpClient: MockClient((request) async => http.Response(
            jsonEncode({
              'provider': 'tesla',
              'enabled': true,
              'configured': true,
              'callbackUrl': 'https://app.example/v1/auth/tesla/callback',
              'authenticated': false,
              'regions': ['europe'],
              'scopesByRegion': {
                'europe': ['openid', 'offline_access'],
              },
            }),
            200,
          )),
    );

    expect(() => client.extension.fetch('v1/app/example'), throwsArgumentError);
    expect(() => client.tesla.fleet('/vehicles'), throwsArgumentError);
    expect(
      client.auth
          .authorizationUrl(
            AuthProvider.tesla,
            region: TeslaRegion.europe,
          )
          .toString(),
      'https://app.example/v1/auth/tesla/authorize?region=europe',
    );
    expect(
      client.auth.authorizationUrl(AuthProvider.github).toString(),
      'https://app.example/v1/auth/github/authorize',
    );
    expect(
      client.auth.authorizationUrl(AuthProvider.x).toString(),
      'https://app.example/v1/auth/x/authorize',
    );
    final status = await client.auth.status(AuthProvider.tesla);
    expect(status.provider, AuthProvider.tesla);
    expect(status.regions, [TeslaRegion.europe]);
    expect(status.scopesByRegion?[TeslaRegion.europe], [
      'openid',
      'offline_access',
    ]);
  });

  test('exchanges app-handled authorization codes and saves the session',
      () async {
    final requests = <http.Request>[];
    final githubVerifier = List.filled(43, 'v').join();
    final teslaVerifier = List.filled(43, 't').join();
    final client = IndiebaseClient(
      baseUrl: 'https://app.example',
      apiKey: 'ib_pk_public',
      collectClientContext: false,
      httpClient: MockClient((request) async {
        requests.add(request);
        return http.Response(
          jsonEncode({
            'sessionToken':
                requests.length == 1 ? 'github-session' : 'tesla-session',
            'providerAccessToken': 'provider-access',
            'user': {
              'id': 'user-1',
              'email': 'native@example.com',
              'emailVerified': true,
            },
          }),
          200,
        );
      }),
    );

    final session = await client.auth.exchangeAuthorizationCode(
      AuthProvider.github,
      code: 'provider-code',
      codeVerifier: githubVerifier,
    );
    expect(client.auth.sessionToken, 'github-session');
    await client.auth.exchangeAuthorizationCode(
      AuthProvider.tesla,
      code: 'tesla-code',
      codeVerifier: teslaVerifier,
      nonce: 'client-nonce',
      region: TeslaRegion.europe.value,
    );

    expect(session.providerAccessToken, 'provider-access');
    expect(requests.first.url.path, '/v1/auth/github/native/session');
    expect(jsonDecode(requests.first.body), {
      'code': 'provider-code',
      'codeVerifier': githubVerifier,
    });
    expect(requests[1].url.path, '/v1/auth/tesla/native/session');
    expect(jsonDecode(requests[1].body), {
      'code': 'tesla-code',
      'codeVerifier': teslaVerifier,
      'nonce': 'client-nonce',
      'region': 'europe',
    });
    expect(client.auth.sessionToken, 'tesla-session');
  });

  test('reports client context after authentication and supports opting out',
      () async {
    final requests = <http.Request>[];
    final client = IndiebaseClient(
      baseUrl: 'https://app.example',
      httpClient: MockClient((request) async {
        requests.add(request);
        if (request.url.path == '/v1/auth/client-context') {
          return http.Response('', 204);
        }
        return http.Response(
          jsonEncode({
            'sessionToken': 'opaque-session',
            'user': {
              'id': 'user-1',
              'email': 'dev@example.com',
              'emailVerified': true,
            },
          }),
          200,
        );
      }),
    );

    await client.auth.login(
      email: 'dev@example.com',
      password: 'long-enough-password',
    );
    await Future<void>.delayed(Duration.zero);

    await client.auth.me();
    await client.auth.me();
    await Future<void>.delayed(Duration.zero);
    expect(
      requests
          .where((request) => request.url.path == '/v1/auth/client-context'),
      hasLength(1),
    );

    final context = requests.singleWhere(
      (request) => request.url.path == '/v1/auth/client-context',
    );
    expect(context.method, 'PUT');
    expect(jsonDecode(context.body), containsPair('sdk', 'flutter'));
    expect(jsonDecode(context.body), containsPair('deviceType', isA<String>()));
    expect(jsonDecode(context.body),
        containsPair('operatingSystem', isA<String>()));

    final optedOutRequests = <http.Request>[];
    final optedOut = IndiebaseClient(
      baseUrl: 'https://app.example',
      collectClientContext: false,
      httpClient: MockClient((request) async {
        optedOutRequests.add(request);
        return http.Response(
          jsonEncode({
            'sessionToken': 'opaque-session',
            'user': {
              'id': 'user-1',
              'email': null,
              'emailVerified': true,
            },
          }),
          200,
        );
      }),
    );
    await optedOut.auth.login(
      email: 'dev@example.com',
      password: 'long-enough-password',
    );
    await Future<void>.delayed(Duration.zero);
    expect(optedOutRequests, hasLength(1));
  });

  test('reconciles every purchase page before returning account access',
      () async {
    final paths = <String>[];
    final client = IndiebaseClient(
        baseUrl: 'https://app.example',
        sessionToken: 'user',
        httpClient: MockClient((request) async {
          paths.add(
              '${request.method} ${request.url.toString().substring(request.url.origin.length)}');
          return http.Response(
              switch (paths.length) {
                1 => '{"nextCursor":"page2","paymentProcessing":true}',
                2 => '{"nextCursor":null,"paymentProcessing":false}',
                3 => '{"entitlements":[],"consumableBalances":[]}',
                _ => throw StateError('Unexpected request'),
              },
              200);
        }));
    final restored = await client.payments.restorePurchases();
    expect(restored.entitlements, isEmpty);
    expect(restored.paymentProcessing, isTrue);
    expect(paths, [
      'POST /v1/payments/restore',
      'POST /v1/payments/restore?cursor=page2',
      'GET /v1/entitlements/access'
    ]);
  });

  test('loads the payment storefront and creates a checkout', () async {
    final requests = <http.Request>[];
    final transactionId = 'txn_${List.filled(26, 'b').join()}';
    final checkoutUrl = 'https://app.example/pay?_ptxn=$transactionId';
    final client = IndiebaseClient(
      baseUrl: 'https://app.example',
      apiKey: 'ib_pk_public',
      sessionToken: 'opaque-session',
      httpClient: MockClient((request) async {
        requests.add(request);
        if (request.url.path == '/v1/payments/storefront') {
          return http.Response(
            jsonEncode({
              'provider': 'paddle',
              'environment': 'sandbox',
              'clientToken': 'test_client_token',
              'offers': [
                {
                  'key': 'indiebase.monthly',
                  'priceId': 'pri_${List.filled(26, 'a').join()}',
                  'entitlementKey': 'pro',
                },
              ],
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'provider': 'paddle',
            'transactionId': transactionId,
            'checkoutUrl': checkoutUrl,
          }),
          201,
        );
      }),
    );

    final storefront = await client.payments.storefront();
    final checkout = await client.payments.createCheckout(
      offerKey: 'indiebase.monthly',
      idempotencyKey: 'checkout-request-1',
    );

    expect(storefront.environment, 'sandbox');
    expect(storefront.offers.single.key, 'indiebase.monthly');
    expect(storefront.offers.single.entitlementKey, 'pro');
    expect(checkout.transactionId, transactionId);
    expect(checkout.checkoutUrl, checkoutUrl);
    expect(requests.first.url.path, '/v1/payments/storefront');
    expect(requests.last.url.path, '/v1/payments/checkouts');
    expect(requests.last.method, 'POST');
    expect(jsonDecode(requests.last.body), {
      'offerKey': 'indiebase.monthly',
      'idempotencyKey': 'checkout-request-1',
    });
    expect(requests.last.headers['x-indiebase-key'], 'ib_pk_public');
    expect(requests.last.headers['authorization'], 'Bearer opaque-session');
  });
}
