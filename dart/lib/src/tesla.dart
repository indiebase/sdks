import 'package:http/http.dart' as http;

import 'transport.dart';

class TeslaApi {
  TeslaApi(this._transport);

  final RuntimeTransport _transport;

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
