import 'package:http/http.dart' as http;

import 'extension.dart';

class PluginApi {
  PluginApi(this._extension, this.slug) {
    if (!RegExp(r'^[a-z0-9](?:[a-z0-9-]{0,46}[a-z0-9])?$').hasMatch(slug)) {
      throw ArgumentError.value(slug, 'slug', 'Invalid plugin slug');
    }
  }

  final ExtensionApi _extension;
  final String slug;

  String _path(String path) {
    final suffix = path.startsWith('/') ? path : '/$path';
    if (suffix.contains('#')) {
      throw ArgumentError.value(path, 'path', 'Plugin path cannot contain a fragment');
    }
    try {
      for (final segment in suffix.split('?').first.split('/')) {
        final decoded = Uri.decodeComponent(segment);
        if (decoded == '.' ||
            decoded == '..' ||
            decoded.contains('/') ||
            decoded.contains(r'\')) {
          throw const FormatException('unsafe segment');
        }
      }
    } on FormatException {
      throw ArgumentError.value(path, 'path', 'Plugin path contains an unsafe segment');
    }
    return '/v1/plugins/${Uri.encodeComponent(slug)}$suffix';
  }

  Future<T> json<T>(
    String path, {
    String method = 'GET',
    Map<String, String>? headers,
    Object? body,
  }) =>
      _extension.json<T>(
        _path(path),
        method: method,
        headers: headers,
        body: body,
      );

  Future<http.Response> fetch(
    String path, {
    String method = 'GET',
    Map<String, String>? headers,
    List<int>? bodyBytes,
  }) =>
      _extension.fetch(
        _path(path),
        method: method,
        headers: headers,
        bodyBytes: bodyBytes,
      );
}
