import 'package:http/http.dart' as http;

import 'auth.dart';
import 'transport.dart';

enum TeslaRegion {
  northAmerica('north_america'),
  europe('europe'),
  china('china');

  const TeslaRegion(this.value);

  final String value;
}

class TeslaApi {
  TeslaApi(this._transport, this._auth);

  final RuntimeTransport _transport;
  final AuthApi _auth;

  Uri authorizationUrl([TeslaRegion? region]) {
    final url = _transport.url('/v1/auth/tesla/authorize');
    return region == null
        ? url
        : url.replace(queryParameters: {'region': region.value});
  }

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

  Future<AppUserResponse> exchangeAuthorizationCode({
    required String code,
    required String codeVerifier,
    required String nonce,
    TeslaRegion? region,
  }) =>
      _auth.exchangeAuthorizationCode(
        AuthProvider.tesla,
        code: code,
        codeVerifier: codeVerifier,
        nonce: nonce,
        region: region?.value,
      );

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
