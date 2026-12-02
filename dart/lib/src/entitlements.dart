import 'transport.dart';

class EntitlementsApi {
  EntitlementsApi(this._transport);

  final RuntimeTransport _transport;

  Future<AccountAccess> access() async =>
      AccountAccess.fromJson(parseMap(await _transport.json('/v1/entitlements/access')));

  Future<String> redeem(String code) async => parseString(
        parseMap(await _transport.json(
          '/v1/entitlements/redeem',
          method: 'POST',
          body: {'code': code},
        ))['entitlementKey'],
      );
}

class AccountEntitlement {
  const AccountEntitlement({
    required this.key,
    required this.source,
    required this.sourceReference,
    required this.expiresAt,
    required this.grantedAt,
    required this.updatedAt,
  });

  factory AccountEntitlement.fromJson(Map<String, Object?> json) => AccountEntitlement(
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

class AccountAccess {
  const AccountAccess(this.entitlements, this.consumableBalances);

  factory AccountAccess.fromJson(Map<String, Object?> json) => AccountAccess(
        parseList(json['entitlements'])
            .map((item) => AccountEntitlement.fromJson(parseMap(item)))
            .toList(growable: false),
        parseList(json['consumableBalances'])
            .map((item) => ConsumableBalance.fromJson(parseMap(item)))
            .toList(growable: false),
      );

  final List<AccountEntitlement> entitlements;
  final List<ConsumableBalance> consumableBalances;
}
