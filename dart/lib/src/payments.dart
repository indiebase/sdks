import 'transport.dart';

class PaymentsApi {
  PaymentsApi(RuntimeTransport transport)
      : paddle = PaddlePaymentsApi(transport);

  final PaddlePaymentsApi paddle;
}

class PaddlePaymentsApi {
  PaddlePaymentsApi(this._transport);

  final RuntimeTransport _transport;

  Future<PaddleClientConfig> config() async => PaddleClientConfig.fromJson(
        parseMap(await _transport.json('/v1/payments/paddle/config')),
      );
}

class PaddleClientConfig {
  const PaddleClientConfig(this.environment, this.clientToken);

  factory PaddleClientConfig.fromJson(Map<String, Object?> json) {
    if (json['provider'] != 'paddle') throw const FormatException();
    return PaddleClientConfig(
      parseString(json['environment']),
      parseString(json['clientToken']),
    );
  }

  final String environment;
  final String clientToken;
}
