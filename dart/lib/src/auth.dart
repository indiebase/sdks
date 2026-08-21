import 'transport.dart';

class AuthApi {
  AuthApi(this._transport);

  final RuntimeTransport _transport;

  String? get sessionToken => _transport.sessionToken;
  set sessionToken(String? value) => _transport.sessionToken = value;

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

  Future<AppUserResponse> me() async => AppUserResponse.fromJson(
        parseMap(await _transport.json('/v1/auth/me')),
      );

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

  Uri authorizationUrl(SocialAuthProvider provider) =>
      _transport.url('/v1/auth/${provider.name}/authorize');

  Future<SocialAuthStatus> status(SocialAuthProvider provider) async =>
      SocialAuthStatus.fromJson(
        parseMap(await _transport.json('/v1/auth/${provider.name}/status')),
      );

  Future<Uri> nativeAuthorization(
    SocialAuthProvider provider,
    String codeChallenge,
  ) async {
    final result = parseMap(
      await _transport.json(
        '/v1/auth/${provider.name}/native/authorize',
        method: 'POST',
        body: {'codeChallenge': codeChallenge},
      ),
    );
    return Uri.parse(parseString(result['authorizationUrl']));
  }

  Future<AppUserResponse> exchangeNative(
    SocialAuthProvider provider, {
    required String code,
    required String state,
    required String codeVerifier,
  }) =>
      _session('/v1/auth/${provider.name}/native/session', {
        'code': code,
        'state': state,
        'codeVerifier': codeVerifier,
      });

  Future<AppUserResponse> exchangeHandoff(
    SocialAuthProvider provider,
    String code,
  ) =>
      _session('/v1/auth/${provider.name}/session', {
        'code': code,
        'sessionTransport': 'bearer',
      });

  Future<void> logout() async {
    await _transport.request('/v1/auth/logout', method: 'POST');
    _transport.sessionToken = null;
  }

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
    final result = AppUserResponse.fromJson(
      parseMap(await _transport.json(path, method: 'POST', body: body)),
    );
    _transport.sessionToken = result.sessionToken ?? _transport.sessionToken;
    return result;
  }
}

enum SocialAuthProvider { apple, github, google, x }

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

class SocialAuthStatus {
  const SocialAuthStatus({
    required this.provider,
    required this.enabled,
    required this.configured,
    required this.callbackUrl,
    required this.authenticated,
  });

  factory SocialAuthStatus.fromJson(Map<String, Object?> json) =>
      SocialAuthStatus(
        provider:
            SocialAuthProvider.values.byName(parseString(json['provider'])),
        enabled: parseBool(json['enabled']),
        configured: parseBool(json['configured']),
        callbackUrl: parseString(json['callbackUrl']),
        authenticated: parseBool(json['authenticated']),
      );

  final SocialAuthProvider provider;
  final bool enabled;
  final bool configured;
  final String callbackUrl;
  final bool authenticated;
}
