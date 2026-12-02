import 'dart:convert';

import 'package:http/http.dart' as http;

import 'client_context.dart';

class IndiebaseError implements Exception {
  const IndiebaseError(
    this.message,
    this.code,
    this.status, {
    this.retryAfterSeconds,
  });

  final String message;
  final String code;
  final int status;
  final int? retryAfterSeconds;

  @override
  String toString() => 'IndiebaseError($status, $code): $message';
}

class RuntimeTransport {
  RuntimeTransport({
    required String baseUrl,
    required this.apiKey,
    required String? sessionToken,
    http.Client? client,
    this.collectClientContext = true,
  })  : baseUrl = _normalizeBaseUrl(baseUrl),
        _sessionToken = sessionToken,
        _client = client ?? http.Client(),
        _ownsClient = client == null;

  final String baseUrl;
  final String? apiKey;
  final bool collectClientContext;
  final http.Client _client;
  final bool _ownsClient;
  String? _sessionToken;
  bool _clientContextRecorded = false;
  Future<void>? _clientContextRequest;
  int _sessionGeneration = 0;

  String? get sessionToken => _sessionToken;
  int get sessionGeneration => _sessionGeneration;

  set sessionToken(String? value) {
    if (value != _sessionToken) {
      _clientContextRecorded = false;
      _clientContextRequest = null;
      _sessionGeneration += 1;
    }
    _sessionToken = value;
  }

  void recordClientContext() {
    if (!collectClientContext ||
        _clientContextRecorded ||
        _clientContextRequest != null) {
      return;
    }
    final context = detectClientContext();
    if (context == null) return;
    _clientContextRequest = _sendClientContext(context);
  }

  Future<void> _sendClientContext(Map<String, Object?> context) async {
    final generation = _sessionGeneration;
    try {
      await request(
        '/v1/auth/client-context',
        method: 'PUT',
        headers: {'Content-Type': 'application/json'},
        bodyText: jsonEncode(context),
      );
      if (generation == _sessionGeneration) _clientContextRecorded = true;
    } on Object {
      // Analytics must never make an application request fail.
    } finally {
      if (generation == _sessionGeneration) _clientContextRequest = null;
    }
  }

  Uri url(String path) {
    if (!path.startsWith('/')) {
      throw ArgumentError.value(
        path,
        'path',
        'Indiebase request paths must start with /',
      );
    }
    return Uri.parse('$baseUrl$path');
  }

  Future<Object?> json(
    String path, {
    String method = 'GET',
    Map<String, String>? headers,
    Object? body,
  }) async {
    final requestHeaders = {...?headers};
    String? bodyText;
    if (body != null) {
      requestHeaders['Content-Type'] = 'application/json';
      bodyText = jsonEncode(body);
    }
    return decodeJson(
      await request(
        path,
        method: method,
        headers: requestHeaders,
        bodyText: bodyText,
      ),
    );
  }

  Future<http.Response> request(
    String path, {
    String method = 'GET',
    Map<String, String>? headers,
    String? bodyText,
    List<int>? bodyBytes,
  }) async {
    final request = http.Request(method, url(path));
    if (apiKey != null || sessionToken != null) request.followRedirects = false;
    request.headers.addAll({
      if (sessionToken != null) 'Authorization': 'Bearer $sessionToken',
      if (apiKey != null) 'X-Indiebase-Key': apiKey!,
      ...?headers,
    });
    if (bodyText != null) request.body = bodyText;
    if (bodyBytes != null) request.bodyBytes = bodyBytes;

    final response =
        await http.Response.fromStream(await _client.send(request));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw _toError(response);
    }
    return response;
  }

  Object? decodeJson(http.Response response) {
    try {
      return jsonDecode(utf8.decode(response.bodyBytes));
    } on Object {
      throw IndiebaseError(
        'Indiebase returned an invalid JSON response',
        'invalid_response',
        response.statusCode,
      );
    }
  }

  IndiebaseError _toError(http.Response response) {
    try {
      final error = parseMap(
        parseMap(jsonDecode(utf8.decode(response.bodyBytes)))['error'],
      );
      return IndiebaseError(
        parseString(error['message']),
        parseString(error['code']),
        response.statusCode,
        retryAfterSeconds: _retryAfterSeconds(response),
      );
    } on Object {
      return IndiebaseError(
        'Indiebase request failed with status ${response.statusCode}',
        'request_failed',
        response.statusCode,
        retryAfterSeconds: _retryAfterSeconds(response),
      );
    }
  }

  void close() {
    if (_ownsClient) _client.close();
  }
}

int? _retryAfterSeconds(http.Response response) {
  String? value;
  for (final header in response.headers.entries) {
    if (header.key.toLowerCase() == 'retry-after') {
      value = header.value;
      break;
    }
  }
  final seconds = value == null ? null : int.tryParse(value);
  return seconds != null && seconds >= 0 ? seconds : null;
}

String _normalizeBaseUrl(String value) {
  final uri = Uri.parse(value);
  if (uri.host.isEmpty || (uri.scheme != 'http' && uri.scheme != 'https')) {
    throw ArgumentError.value(
      value,
      'baseUrl',
      'Indiebase baseUrl must use http or https',
    );
  }
  if (uri.userInfo.isNotEmpty || uri.hasQuery || uri.hasFragment) {
    throw ArgumentError.value(value, 'baseUrl',
        'Indiebase baseUrl must be an origin and optional path');
  }
  return value.replaceFirst(RegExp(r'/+$'), '');
}

Map<String, Object?> parseMap(Object? value) {
  if (value is Map<String, Object?>) return value;
  throw const FormatException('Expected a JSON object');
}

List<Object?> parseList(Object? value) {
  if (value is List<Object?>) return value;
  throw const FormatException('Expected a JSON array');
}

String parseString(Object? value) {
  if (value is String) return value;
  throw const FormatException('Expected a string');
}

String? parseOptionalString(Object? value) =>
    value == null ? null : parseString(value);

int parseInt(Object? value) {
  if (value is int) return value;
  throw const FormatException('Expected an integer');
}

int? parseOptionalInt(Object? value) => value == null ? null : parseInt(value);

bool parseBool(Object? value) {
  if (value is bool) return value;
  throw const FormatException('Expected a boolean');
}
