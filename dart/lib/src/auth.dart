import 'transport.dart';

class AuthApi {
  AuthApi(this._transport);

  final RuntimeTransport _transport;
  int _sessionRevision = 0;

  String? get sessionToken => _transport.sessionToken;
  set sessionToken(String? value) {
    _sessionRevision++;
    _transport.sessionToken = value;
  }

  Future<AppUserResponse> register({
    required String email,
    required String password,
  }) =>
      _session('/v1/auth/register', {
        'email': email,
        'password': password,
        'sessionTransport': 'bearer',
      });

  Future<AppUserResponse> login({
    required String email,
    required String password,
  }) =>
      _session('/v1/auth/login', {
        'email': email,
        'password': password,
        'sessionTransport': 'bearer',
      });

  Future<AppUserResponse> me() async {
    final result = AppUserResponse.fromJson(
      parseMap(await _transport.json('/v1/auth/me')),
    );
    _transport.recordClientContext();
    return result;
  }

  Future<AppUserResponse> verifyEmail(String code) async =>
      AppUserResponse.fromJson(
        parseMap(
          await _transport.json(
            '/v1/auth/verify-email',
            method: 'POST',
            body: {'code': code},
          ),
        ),
      );

  Future<void> requestMagicLink(String email) =>
      _accepted('/v1/auth/magic-link/request', email);

  Future<AppUserResponse> resendVerificationEmail() async =>
      AppUserResponse.fromJson(
        parseMap(await _transport.json('/v1/auth/verify-email/resend',
            method: 'POST')),
      );

  Future<AppUserResponse> exchangeMagicLink(String code) =>
      _session('/v1/auth/magic-link/session', {
        'code': code,
        'sessionTransport': 'bearer',
      });

  Future<void> requestPasswordReset(String email) =>
      _accepted('/v1/auth/password-reset/request', email);

  Future<AppUserResponse> confirmPasswordReset({
    required String token,
    required String password,
  }) =>
      _session('/v1/auth/password-reset/confirm', {
        'token': token,
        'password': password,
        'sessionTransport': 'bearer',
      });

  Uri authorizationUrl(
    AuthProvider provider, {
    TeslaRegion? region,
  }) {
    final url = _transport.url('/v1/auth/${provider.name}/authorize');
    return provider == AuthProvider.tesla && region != null
        ? url.replace(queryParameters: {'region': region.value})
        : url;
  }

  Future<AuthStatus> status(AuthProvider provider) async => AuthStatus.fromJson(
        parseMap(await _transport.json('/v1/auth/${provider.name}/status')),
      );

  Future<AppUserResponse> exchangeAuthorizationCode(
    AuthProvider provider, {
    required String code,
    required String codeVerifier,
    String? nonce,
    String? region,
  }) =>
      _session('/v1/auth/${provider.name}/native/session', {
        'code': code,
        'codeVerifier': codeVerifier,
        if (nonce != null) 'nonce': nonce,
        if (region != null) 'region': region,
      });

  Future<AppUserResponse> exchangeHandoff(
    AuthProvider provider,
    String code,
  ) =>
      _session('/v1/auth/${provider.name}/session', {
        'code': code,
        'sessionTransport': 'bearer',
      });

  Future<void> logout() async {
    final revision = ++_sessionRevision;
    await _transport.request('/v1/auth/logout', method: 'POST');
    if (revision == _sessionRevision) _transport.sessionToken = null;
  }

  Future<ProviderTokenRefreshResponse> refreshProviderTokens(
          AuthProvider provider) async =>
      ProviderTokenRefreshResponse.fromJson(
        parseMap(await _transport.json('/v1/auth/${provider.name}/refresh',
            method: 'POST')),
      );

  Future<void> _accepted(String path, String email) async {
    final result = parseMap(
      await _transport.json(path, method: 'POST', body: {'email': email}),
    );
    if (result['accepted'] != true) {
      throw const IndiebaseError(
        'Indiebase returned an invalid response',
        'invalid_response',
        200,
      );
    }
  }

  Future<AppUserResponse> _session(
    String path,
    Map<String, Object?> body,
  ) async {
    final revision = ++_sessionRevision;
    final result = AppUserResponse.fromJson(
      parseMap(await _transport.json(path, method: 'POST', body: body)),
    );
    if (revision != _sessionRevision) return result;
    _transport.sessionToken = result.sessionToken ?? _transport.sessionToken;
    _transport.recordClientContext();
    return result;
  }
}

class ProviderTokenRefreshResponse {
  const ProviderTokenRefreshResponse({
    required this.refreshed,
    this.providerAccessToken,
    this.providerRefreshToken,
  });

  factory ProviderTokenRefreshResponse.fromJson(Map<String, Object?> json) =>
      ProviderTokenRefreshResponse(
        refreshed: parseBool(json['refreshed']),
        providerAccessToken: parseOptionalString(json['providerAccessToken']),
        providerRefreshToken: parseOptionalString(json['providerRefreshToken']),
      );

  final bool refreshed;
  final String? providerAccessToken;
  final String? providerRefreshToken;
}

enum AuthProvider { apple, github, google, x, tesla }

enum TeslaRegion {
  northAmerica('north_america'),
  europe('europe'),
  china('china');

  const TeslaRegion(this.value);

  final String value;

  static TeslaRegion fromValue(String value) =>
      TeslaRegion.values.firstWhere((region) => region.value == value);
}

class AppUser {
  const AppUser({
    required this.id,
    required this.email,
    required this.emailVerified,
  });

  factory AppUser.fromJson(Map<String, Object?> json) => AppUser(
        id: parseString(json['id']),
        email: parseOptionalString(json['email']),
        emailVerified: parseBool(json['emailVerified']),
      );

  final String id;
  final String? email;
  final bool emailVerified;
}

class EmailVerificationDelivery {
  const EmailVerificationDelivery(this.deliveryId, this.status);

  factory EmailVerificationDelivery.fromJson(Map<String, Object?> json) =>
      EmailVerificationDelivery(
        parseString(json['deliveryId']),
        parseString(json['status']),
      );

  final String deliveryId;
  final String status;
}

class AppUserResponse {
  const AppUserResponse({
    required this.user,
    this.sessionToken,
    this.emailVerification,
    this.providerAccessToken,
    this.providerRefreshToken,
  });

  factory AppUserResponse.fromJson(Map<String, Object?> json) =>
      AppUserResponse(
        user: AppUser.fromJson(parseMap(json['user'])),
        sessionToken: parseOptionalString(json['sessionToken']),
        providerAccessToken: parseOptionalString(json['providerAccessToken']),
        providerRefreshToken: parseOptionalString(json['providerRefreshToken']),
        emailVerification: json['emailVerification'] == null
            ? null
            : EmailVerificationDelivery.fromJson(
                parseMap(json['emailVerification'])),
      );

  final AppUser user;
  final String? sessionToken;
  final EmailVerificationDelivery? emailVerification;
  final String? providerAccessToken;
  final String? providerRefreshToken;
}

class AuthStatus {
  const AuthStatus({
    required this.provider,
    required this.enabled,
    required this.configured,
    required this.callbackUrl,
    required this.authenticated,
    required this.regions,
    required this.scopesByRegion,
  });

  factory AuthStatus.fromJson(Map<String, Object?> json) => AuthStatus(
        provider: AuthProvider.values.byName(parseString(json['provider'])),
        enabled: parseBool(json['enabled']),
        configured: parseBool(json['configured']),
        callbackUrl: parseString(json['callbackUrl']),
        authenticated: parseBool(json['authenticated']),
        regions: json['regions'] == null
            ? null
            : parseList(json['regions'])
                .map((value) => TeslaRegion.fromValue(parseString(value)))
                .toList(growable: false),
        scopesByRegion: json['scopesByRegion'] == null
            ? null
            : parseMap(json['scopesByRegion']).map(
                (key, value) => MapEntry(
                  TeslaRegion.fromValue(key),
                  parseList(value).map(parseString).toList(growable: false),
                ),
              ),
      );

  final AuthProvider provider;
  final bool enabled;
  final bool configured;
  final String callbackUrl;
  final bool authenticated;
  final List<TeslaRegion>? regions;
  final Map<TeslaRegion, List<String>>? scopesByRegion;
}
