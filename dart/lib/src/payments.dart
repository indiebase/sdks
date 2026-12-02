import 'entitlements.dart';
import 'transport.dart';

class PaymentsApi {
  PaymentsApi(this._transport);

  final RuntimeTransport _transport;

  Future<PaymentStorefront> storefront() async => PaymentStorefront.fromJson(
        parseMap(await _transport.json('/v1/payments/storefront')),
      );

  Future<PaymentRestoreResult> restorePurchases() async {
    final generation = _transport.sessionGeneration;
    var paymentProcessing = false;
    String? cursor;
    do {
      final path = '/v1/payments/restore' +
          (cursor == null ? '' : '?cursor=${Uri.encodeQueryComponent(cursor)}');
      final data = parseMap(await _transport.json(path, method: 'POST'));
      if (generation != _transport.sessionGeneration) {
        throw StateError('The purchase account changed during restore');
      }
      if (!data.containsKey('nextCursor')) throw const FormatException();
      final next = data['nextCursor'];
      if (next != null && (next is! String || next.isEmpty || next == cursor)) {
        throw const FormatException('Invalid purchase restore cursor');
      }
      final processing = data['paymentProcessing'];
      if (processing is! bool)
        throw const FormatException('Invalid purchase restore response');
      paymentProcessing = paymentProcessing || processing;
      cursor = next as String?;
    } while (cursor != null);
    final access = await EntitlementsApi(_transport).access();
    if (generation != _transport.sessionGeneration) {
      throw StateError('The purchase account changed during restore');
    }
    return PaymentRestoreResult(access, paymentProcessing);
  }

  Future<Uri> openBillingPortal(String checkoutId) async {
    final data = parseMap(await _transport.json(
        '/v1/payments/checkouts/${Uri.encodeComponent(checkoutId)}/portal',
        method: 'POST'));
    return Uri.parse(parseString(data['url']));
  }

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

class PaymentRestoreResult extends AccountAccess {
  PaymentRestoreResult(AccountAccess access, this.paymentProcessing)
      : super(access.entitlements, access.consumableBalances);

  final bool paymentProcessing;
}

class PaymentOffer {
  const PaymentOffer({
    required this.key,
    required this.priceId,
    this.entitlementKey,
  });

  factory PaymentOffer.fromJson(Map<String, Object?> json) => PaymentOffer(
        key: parseString(json['key']),
        priceId: parseString(json['priceId']),
        entitlementKey: parseOptionalString(json['entitlementKey']),
      );

  final String key;
  final String priceId;
  final String? entitlementKey;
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
  const PaymentCheckout({
    required this.provider,
    required this.transactionId,
    this.checkoutUrl,
  });

  factory PaymentCheckout.fromJson(Map<String, Object?> json) {
    if (json['provider'] != 'paddle') throw const FormatException();
    return PaymentCheckout(
      provider: 'paddle',
      transactionId: parseString(json['transactionId']),
      checkoutUrl: parseOptionalString(json['checkoutUrl']),
    );
  }

  final String provider;
  final String transactionId;
  final String? checkoutUrl;
}
