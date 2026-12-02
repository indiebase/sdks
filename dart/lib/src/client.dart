import 'package:http/http.dart' as http;

import 'auth.dart';
import 'entitlements.dart';
import 'extension.dart';
import 'iap.dart';
import 'payments.dart';
import 'plugin.dart';
import 'storage.dart';
import 'sync.dart';
import 'tesla.dart';
import 'transport.dart';

class IndiebaseClient {
  IndiebaseClient({
    required String baseUrl,
    String? apiKey,
    String? sessionToken,
    http.Client? httpClient,
    bool collectClientContext = true,
  }) : _transport = RuntimeTransport(
          baseUrl: baseUrl,
          apiKey: apiKey,
          sessionToken: sessionToken,
          client: httpClient,
          collectClientContext: collectClientContext,
        ) {
    auth = AuthApi(_transport);
    extension = ExtensionApi(_transport);
    entitlements = EntitlementsApi(_transport);
    iap = IapApi(_transport);
    payments = PaymentsApi(_transport);
    storage = StorageApi(_transport);
    sync = SyncApi(_transport);
    tesla = TeslaApi(_transport);
  }

  final RuntimeTransport _transport;
  late final AuthApi auth;
  late final ExtensionApi extension;
  late final EntitlementsApi entitlements;
  late final IapApi iap;
  late final PaymentsApi payments;
  late final StorageApi storage;
  late final SyncApi sync;
  late final TeslaApi tesla;

  PluginApi plugin(String slug) => PluginApi(extension, slug);

  Future<HealthResponse> health() async {
    final value = await _transport.json('/v1/health');
    try {
      final result = HealthResponse.fromJson(parseMap(value));
      if (result.status != 'ok' || result.service != 'project') {
        throw const FormatException();
      }
      return result;
    } on Object {
      throw const IndiebaseError(
        'Indiebase returned an invalid health response',
        'invalid_response',
        200,
      );
    }
  }

  void close() => _transport.close();
}

class HealthResponse {
  const HealthResponse({
    required this.provider,
    required this.service,
    required this.status,
    this.projectId,
    this.runtimeVersion,
    this.runtimeApiVersion,
    this.runtimeOwner,
    this.artifactDigest,
  });

  factory HealthResponse.fromJson(Map<String, Object?> json) => HealthResponse(
        provider: parseString(json['provider']),
        service: parseString(json['service']),
        status: parseString(json['status']),
        projectId: parseOptionalString(json['projectId']),
        runtimeVersion: parseOptionalString(json['runtimeVersion']),
        runtimeApiVersion: parseOptionalInt(json['runtimeApiVersion']),
        runtimeOwner: parseOptionalString(json['runtimeOwner']),
        artifactDigest: parseOptionalString(json['artifactDigest']),
      );

  final String provider;
  final String service;
  final String status;
  final String? projectId;
  final String? runtimeVersion;
  final int? runtimeApiVersion;
  final String? runtimeOwner;
  final String? artifactDigest;
}
