# Indiebase Flutter SDK

Flutter client for Indiebase Project Runtime APIs. It uses opaque Bearer
sessions and keeps the current token in memory.

Install directly from the private GitHub repository. The developer running
`flutter pub get` must have Git access to the repository.

```yaml
dependencies:
  indiebase:
    git:
      url: https://github.com/han9088/indiebase3.git
      ref: worker
      path: sdks/dart
```

For local monorepo development, replace `git` with
`path: ../indiebase/sdks/dart`.

```dart
import 'package:indiebase/indiebase.dart';

final indiebase = IndiebaseClient(
  baseUrl: 'https://api.example.com',
  apiKey: 'ib_project_key',
);

final result = await indiebase.auth.login(
  email: 'you@example.com',
  password: 'a-strong-password',
);

// Persist this opaque value with your platform secure-storage solution.
final token = result.sessionToken;
final currentUser = await indiebase.auth.me();

final githubAuthorization = indiebase.auth.authorizationUrl(
  AuthProvider.github,
);

// Select the user's Tesla Fleet API region before opening OAuth.
final teslaAuthorization = indiebase.auth.authorizationUrl(
  AuthProvider.tesla,
  region: TeslaRegion.europe,
);

// Native flow: the app creates and completes the Provider authorization
// transaction with PKCE, then sends the returned code to Indiebase.
final nativeSession = await indiebase.auth.exchangeAuthorizationCode(
  AuthProvider.google,
  code: providerCode,
  codeVerifier: codeVerifier,
  nonce: nonce,
);

final nativeTeslaSession = await indiebase.auth.exchangeAuthorizationCode(
  AuthProvider.tesla,
  code: providerCode,
  codeVerifier: codeVerifier,
  nonce: nonce,
  region: TeslaRegion.europe.value,
);
```

Hosted sign-in uses `authorizationUrl` and `exchangeHandoff`; Runtime owns its
state, nonce, PKCE verifier, Provider callback, and one-time handoff. Native
sign-in has no Indiebase authorization-start call: the app owns the Provider
authorization transaction and submits only `code`, `codeVerifier`, the OIDC
`nonce` when required, and Tesla `region` when selected. The SDK automatically
saves the returned Indiebase Bearer session in memory.

All five Provider authentication flows live under `auth`. The `tesla`
namespace contains only Tesla Fleet API calls.

Pass a restored token as `sessionToken` when creating the client. Call
`client.close()` when the client is no longer needed.
