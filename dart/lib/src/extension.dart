import 'package:http/http.dart' as http;

import 'transport.dart';

class ExtensionApi {
  ExtensionApi(this._transport);

  final RuntimeTransport _transport;

  Future<T> json<T>(
    String path, {
    String method = 'GET',
    Map<String, String>? headers,
    Object? body,
  }) async =>
      await _transport.json(path, method: method, headers: headers, body: body)
          as T;

  Future<http.Response> fetch(
    String path, {
    String method = 'GET',
    Map<String, String>? headers,
    List<int>? bodyBytes,
  }) =>
      _transport.request(
        path,
        method: method,
        headers: headers,
        bodyBytes: bodyBytes,
      );
}
