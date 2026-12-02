import 'entitlements.dart' show ConsumableBalance;
import 'transport.dart';

class IapApi {
  IapApi(this._transport);

  final RuntimeTransport _transport;
  IapAccount? _account;
  int? _accountGeneration;

  Future<IapAccount> account() async {
    final generation = _transport.sessionGeneration;
    final cached = _account;
    if (_transport.sessionToken != null &&
        _accountGeneration == generation &&
        cached != null) {
      return cached;
    }
    final account =
        IapAccount.fromJson(parseMap(await _transport.json('/v1/iap/account')));
    if (_transport.sessionGeneration != generation) {
      throw StateError('The purchase account changed during the request');
    }
    if (_transport.sessionToken != null) {
      _account = account;
      _accountGeneration = generation;
    }
    return account;
  }

  Future<IapVerificationResult> verifyApple(
    String transactionId, {
    String? signedAppTransaction,
  }) async =>
      IapVerificationResult.fromJson(
        parseMap(
          await _transport.json(
            '/v1/iap/purchases/apple',
            method: 'POST',
            body: {
              'transactionId': transactionId,
              if (signedAppTransaction != null)
                'signedAppTransaction': signedAppTransaction,
            },
          ),
        ),
      );

  Future<IapVerificationResult> verifyGoogle({
    required String applicationId,
    required String storeProductId,
    required String purchaseToken,
  }) async =>
      IapVerificationResult.fromJson(
        parseMap(
          await _transport.json(
            '/v1/iap/purchases/google',
            method: 'POST',
            body: {
              'applicationId': applicationId,
              'storeProductId': storeProductId,
              'purchaseToken': purchaseToken,
            },
          ),
        ),
      );

  Future<ConsumableBalance> consume({
    required String productKey,
    required int amount,
    required String idempotencyKey,
  }) async =>
      ConsumableBalance.fromJson(
        parseMap(
          await _transport.json(
            '/v1/iap/consumables/${Uri.encodeComponent(productKey)}/consume',
            method: 'POST',
            body: {'amount': amount, 'idempotencyKey': idempotencyKey},
          ),
        ),
      );

  Future<IapVerificationResult> verifyMock({
    required String productKey,
    String? transactionId,
    String? originalTransactionId,
    String? status,
    int? expiresAt,
    int? quantity,
  }) async =>
      IapVerificationResult.fromJson(
        parseMap(
          await _transport.json(
            '/v1/iap/purchases/mock',
            method: 'POST',
            body: {
              'productKey': productKey,
              if (transactionId != null) 'transactionId': transactionId,
              if (originalTransactionId != null)
                'originalTransactionId': originalTransactionId,
              if (status != null) 'status': status,
              if (expiresAt != null) 'expiresAt': expiresAt,
              if (quantity != null) 'quantity': quantity,
            },
          ),
        ),
      );
}

class IapAccount {
  const IapAccount(this.appleAppAccountToken, this.googleObfuscatedAccountId);

  factory IapAccount.fromJson(Map<String, Object?> json) => IapAccount(
        parseString(json['appleAppAccountToken']),
        parseString(json['googleObfuscatedAccountId']),
      );

  final String appleAppAccountToken;
  final String googleObfuscatedAccountId;
}

class IapVerificationResult {
  const IapVerificationResult(this.verified, this.transactionId, this.granted);

  factory IapVerificationResult.fromJson(Map<String, Object?> json) =>
      IapVerificationResult(
        parseBool(json['verified']),
        parseString(json['transactionId']),
        parseBool(json['granted']),
      );

  final bool verified;
  final String transactionId;
  final bool granted;
}
