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
  SocialAuthProvider.github,
);

// Select the user's Tesla Fleet API region before opening OAuth.
final teslaAuthorization = indiebase.tesla.authorizationUrl(TeslaRegion.europe);

// Native flow: generate the S256 verifier/challenge in the app.
final nativeAuthorization = await indiebase.auth.nativeAuthorization(
  SocialAuthProvider.google,
  codeChallenge,
);
final nativeSession = await indiebase.auth.exchangeNative(
  SocialAuthProvider.google,
  code: code,
  state: state,
  codeVerifier: codeVerifier,
);

final nativeTeslaAuthorization = await indiebase.tesla.nativeAuthorization(
  codeChallenge,
  TeslaRegion.europe,
);
final nativeTeslaSession = await indiebase.tesla.exchangeNative(
  code: code,
  state: state,
  codeVerifier: codeVerifier,
);
```

Pass a restored token as `sessionToken` when creating the client. Call
`client.close()` when the client is no longer needed.
