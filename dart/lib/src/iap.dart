import 'transport.dart';

class IapApi {
  IapApi(this._transport);

  final RuntimeTransport _transport;

  Future<IapAccount> account() async =>
      IapAccount.fromJson(parseMap(await _transport.json('/v1/iap/account')));

  Future<IapAccess> access() async =>
      IapAccess.fromJson(parseMap(await _transport.json('/v1/iap/access')));

  Future<String> redeemLicenseKey(String code) async => parseString(
        parseMap(await _transport.json(
          '/v1/iap/license-keys/redeem',
          method: 'POST',
          body: {'code': code},
        ))['entitlementKey'],
      );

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

class IapEntitlement {
  const IapEntitlement({
    required this.key,
    required this.source,
    required this.sourceReference,
    required this.expiresAt,
    required this.grantedAt,
    required this.updatedAt,
  });

  factory IapEntitlement.fromJson(Map<String, Object?> json) => IapEntitlement(
        key: parseString(json['key']),
        source: parseString(json['source']),
        sourceReference: parseOptionalString(json['sourceReference']),
        expiresAt: parseOptionalInt(json['expiresAt']),
        grantedAt: parseInt(json['grantedAt']),
        updatedAt: parseInt(json['updatedAt']),
      );

  final String key;
  final String source;
  final String? sourceReference;
  final int? expiresAt;
  final int grantedAt;
  final int updatedAt;
}

class ConsumableBalance {
  const ConsumableBalance({
    required this.productKey,
    required this.balance,
    this.updatedAt,
  });

  factory ConsumableBalance.fromJson(Map<String, Object?> json) =>
      ConsumableBalance(
        productKey: parseString(json['productKey']),
        balance: parseInt(json['balance']),
        updatedAt: parseOptionalInt(json['updatedAt']),
      );

  final String productKey;
  final int balance;
  final int? updatedAt;
}

class IapAccess {
  const IapAccess(this.entitlements, this.consumableBalances);

  factory IapAccess.fromJson(Map<String, Object?> json) => IapAccess(
        parseList(json['entitlements'])
            .map((item) => IapEntitlement.fromJson(parseMap(item)))
            .toList(growable: false),
        parseList(json['consumableBalances'])
            .map((item) => ConsumableBalance.fromJson(parseMap(item)))
            .toList(growable: false),
      );

  final List<IapEntitlement> entitlements;
  final List<ConsumableBalance> consumableBalances;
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
