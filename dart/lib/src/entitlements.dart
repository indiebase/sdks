import 'transport.dart';

class EntitlementsApi {
  EntitlementsApi(this._transport);

  final RuntimeTransport _transport;

  Future<AccountAccess> access() async => AccountAccess.fromJson(
      parseMap(await _transport.json('/v1/entitlements/access')));

  Future<AccountMemberships> memberships() async => AccountMemberships.fromJson(
      parseMap(await _transport.json('/v1/entitlements/memberships')));

  Future<int> startTrial(String key) async =>
      parseInt(parseMap(await _transport.json(
          '/v1/entitlements/${Uri.encodeComponent(key)}/trial',
          method: 'POST'))['expiresAt']);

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

  factory AccountEntitlement.fromJson(Map<String, Object?> json) =>
      AccountEntitlement(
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

class AccountMemberships {
  AccountMemberships.fromJson(Map<String, Object?> json)
      : memberships = parseList(json['memberships'])
            .map((item) => Membership.fromJson(parseMap(item)))
            .toList(growable: false),
        availableTrials = parseList(json['availableTrials'])
            .map((item) => AvailableTrial.fromJson(parseMap(item)))
            .toList(growable: false);

  final List<Membership> memberships;
  final List<AvailableTrial> availableTrials;
}

class AvailableTrial {
  AvailableTrial.fromJson(Map<String, Object?> json)
      : entitlementKey = parseString(json['entitlementKey']),
        durationMinutes = parseInt(json['durationMinutes']);
  final String entitlementKey;
  final int durationMinutes;
}

class Membership {
  Membership.fromJson(Map<String, Object?> json)
      : entitlementKey = parseString(json['entitlementKey']),
        source = parseString(json['source']),
        active = parseBool(json['active']),
        status = parseString(json['status']),
        expiresAt = parseOptionalInt(json['expiresAt']),
        billingStatus = parseOptionalString(json['billingStatus']),
        autoRenews = json['autoRenews'] as bool?,
        managementUrl = parseOptionalString(json['managementUrl']),
        paddleCheckoutId = parseOptionalString(json['paddleCheckoutId']);
  final String entitlementKey;
  final String source;
  final bool active;
  final String status;
  final int? expiresAt;
  final String? billingStatus;
  final bool? autoRenews;
  final String? managementUrl;
  final String? paddleCheckoutId;
}
