import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:indiebase/indiebase.dart';
import 'package:test/test.dart';

void main() {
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

  test('validates extension and Tesla paths locally', () {
    final client = IndiebaseClient(
      baseUrl: 'https://app.example',
      httpClient: MockClient((request) async => http.Response('{}', 200)),
    );

    expect(() => client.extension.fetch('v1/app/example'), throwsArgumentError);
    expect(() => client.tesla.fleet('/vehicles'), throwsArgumentError);
    expect(
      client.tesla.authorizationUrl(TeslaRegion.europe).toString(),
      'https://app.example/v1/auth/tesla/authorize?region=europe',
    );
    expect(
      client.auth.authorizationUrl(SocialAuthProvider.github).toString(),
      'https://app.example/v1/auth/github/authorize',
    );
    expect(
      client.auth.authorizationUrl(SocialAuthProvider.x).toString(),
      'https://app.example/v1/auth/x/authorize',
    );
  });

  test('starts and completes app-handled Provider authorization', () async {
    final requests = <http.Request>[];
    final client = IndiebaseClient(
      baseUrl: 'https://app.example',
      apiKey: 'ib_pk_public',
      httpClient: MockClient((request) async {
        requests.add(request);
        if (request.url.path.endsWith('/native/authorize')) {
          return http.Response(
            jsonEncode(
                {'authorizationUrl': 'cyberdash://auth/callback?state=state'}),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'sessionToken': 'native-session',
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

    final authorization = await client.auth.nativeAuthorization(
      SocialAuthProvider.github,
      'challenge',
    );
    final session = await client.auth.exchangeNative(
      SocialAuthProvider.github,
      code: 'provider-code',
      state: 'state',
      codeVerifier: 'verifier',
    );
    await client.tesla.nativeAuthorization('challenge', TeslaRegion.europe);

    expect(authorization.toString(), 'cyberdash://auth/callback?state=state');
    expect(session.providerAccessToken, 'provider-access');
    expect(client.auth.sessionToken, 'native-session');
    expect(requests.first.url.path, '/v1/auth/github/native/authorize');
    expect(jsonDecode(requests.first.body), {'codeChallenge': 'challenge'});
    expect(requests[1].url.path, '/v1/auth/github/native/session');
    expect(jsonDecode(requests[1].body), {
      'code': 'provider-code',
      'state': 'state',
      'codeVerifier': 'verifier',
    });
    expect(jsonDecode(requests[2].body), {
      'codeChallenge': 'challenge',
      'region': 'europe',
    });
  });
}
