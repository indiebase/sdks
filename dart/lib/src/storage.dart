import 'package:http/http.dart' as http;

import 'transport.dart';

class StorageApi {
  StorageApi(this._transport);

  final RuntimeTransport _transport;

  Future<List<StorageObject>> list() async => parseList(
        parseMap(await _transport.json('/v1/files'))['files'],
      )
          .map((item) => StorageObject.fromJson(parseMap(item)))
          .toList(growable: false);

  Future<StorageObject> upload({
    required String filename,
    required List<int> bytes,
    String contentType = 'application/octet-stream',
  }) async {
    final response = await _transport.request(
      '/v1/files',
      method: 'POST',
      headers: {
        'Content-Type': contentType,
        'X-Indiebase-Filename': "UTF-8''${Uri.encodeComponent(filename)}",
      },
      bodyBytes: bytes,
    );
    return StorageObject.fromJson(
      parseMap(parseMap(_transport.decodeJson(response))['file']),
    );
  }

  Future<http.Response> download(String fileId) =>
      _transport.request('/v1/files/${Uri.encodeComponent(fileId)}');

  Future<void> delete(String fileId) async {
    await _transport.request(
      '/v1/files/${Uri.encodeComponent(fileId)}',
      method: 'DELETE',
    );
  }
}

class StorageObject {
  const StorageObject({
    required this.id,
    required this.filename,
    required this.contentType,
    required this.size,
    required this.createdAt,
  });

  factory StorageObject.fromJson(Map<String, Object?> json) => StorageObject(
        id: parseString(json['id']),
        filename: parseString(json['filename']),
        contentType: parseString(json['contentType']),
        size: parseInt(json['size']),
        createdAt: parseInt(json['createdAt']),
      );

  final String id;
  final String filename;
  final String contentType;
  final int size;
  final int createdAt;
}
