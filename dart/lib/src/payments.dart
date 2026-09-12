import 'transport.dart';

class PaymentsApi {
  PaymentsApi(this._transport);

  final RuntimeTransport _transport;

  Future<PaymentStorefront> storefront() async => PaymentStorefront.fromJson(
        parseMap(await _transport.json('/v1/payments/storefront')),
      );

  Future<PaymentCheckout> createCheckout({
    required String offerKey,
    required String idempotencyKey,
  }) async =>
      PaymentCheckout.fromJson(
        parseMap(
          await _transport.json(
            '/v1/payments/checkouts',
            method: 'POST',
            body: {
              'offerKey': offerKey,
              'idempotencyKey': idempotencyKey,
            },
          ),
        ),
      );
}

class PaymentOffer {
  const PaymentOffer({required this.key, required this.priceId});

  factory PaymentOffer.fromJson(Map<String, Object?> json) => PaymentOffer(
        key: parseString(json['key']),
        priceId: parseString(json['priceId']),
      );

  final String key;
  final String priceId;
}

class PaymentStorefront {
  const PaymentStorefront({
    required this.provider,
    required this.environment,
    required this.clientToken,
    required this.offers,
  });

  factory PaymentStorefront.fromJson(Map<String, Object?> json) {
    if (json['provider'] != 'paddle') throw const FormatException();
    final environment = parseString(json['environment']);
    if (environment != 'sandbox' && environment != 'production') {
      throw const FormatException('Unknown payment environment');
    }
    return PaymentStorefront(
      provider: 'paddle',
      environment: environment,
      clientToken: parseString(json['clientToken']),
      offers: parseList(json['offers'])
          .map((offer) => PaymentOffer.fromJson(parseMap(offer)))
          .toList(growable: false),
    );
  }

  final String provider;
  final String environment;
  final String clientToken;
  final List<PaymentOffer> offers;
}

class PaymentCheckout {
  const PaymentCheckout({required this.provider, required this.transactionId});

  factory PaymentCheckout.fromJson(Map<String, Object?> json) {
    if (json['provider'] != 'paddle') throw const FormatException();
    return PaymentCheckout(
      provider: 'paddle',
      transactionId: parseString(json['transactionId']),
    );
  }

  final String provider;
  final String transactionId;
}
