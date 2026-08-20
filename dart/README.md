# Indiebase Flutter SDK

Flutter client for Indiebase Project Runtime APIs. It uses opaque Bearer
sessions and keeps the current token in memory.

```yaml
dependencies:
  indiebase:
    path: ../indiebase/sdks/dart
```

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
```

Pass a restored token as `sessionToken` when creating the client. Call
`client.close()` when the client is no longer needed.
