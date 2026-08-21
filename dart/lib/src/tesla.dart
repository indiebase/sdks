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
  TeslaApi(this._transport);

  final RuntimeTransport _transport;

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

  Future<Uri> nativeAuthorization(
    String codeChallenge, [
    TeslaRegion? region,
  ]) async {
    final result = parseMap(
      await _transport.json(
        '/v1/auth/tesla/native/authorize',
        method: 'POST',
        body: {
          'codeChallenge': codeChallenge,
          if (region != null) 'region': region.value,
        },
      ),
    );
    return Uri.parse(parseString(result['authorizationUrl']));
  }

  Future<AppUserResponse> exchangeNative({
    required String code,
    required String state,
    required String codeVerifier,
  }) async {
    final result = AppUserResponse.fromJson(
      parseMap(
        await _transport.json(
          '/v1/auth/tesla/native/session',
          method: 'POST',
          body: {
            'code': code,
            'state': state,
            'codeVerifier': codeVerifier,
          },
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
