import 'package:http/http.dart' as http;

import 'auth.dart';
import 'transport.dart';

class TeslaApi {
  TeslaApi(this._transport);

  final RuntimeTransport _transport;

  Uri authorizationUrl() => _transport.url('/v1/auth/tesla/authorize');

  Future<AppUserResponse> exchangeHandoff(String code) async {
    final result = AppUserResponse.fromJson(
      parseMap(
        await _transport.json(
          '/v1/auth/tesla/session',
          method: 'POST',
          body: {'code': code, 'sessionTransport': 'bearer'},
        ),
      ),
    );
    _transport.sessionToken = result.sessionToken ?? _transport.sessionToken;
    return result;
  }

  Future<http.Response> fleet(
    String path, {
    String method = 'GET',
    Map<String, String>? headers,
    List<int>? bodyBytes,
  }) {
    if (!path.startsWith('/api/1/')) {
      throw ArgumentError.value(
        path,
        'path',
        'Tesla Fleet path must start with /api/1/',
      );
    }
    return _transport.request(
      '/v1/auth/tesla/fleet$path',
      method: method,
      headers: headers,
      bodyBytes: bodyBytes,
    );
  }
}
