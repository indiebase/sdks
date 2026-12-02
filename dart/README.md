# Indiebase Dart / Flutter SDK

`indiebase` calls the Indiebase Project Runtime `/v1` API for authentication, user data sync, in-app
purchases, online payments, private files, Tesla Fleet, and custom routes. Sessions use opaque
bearer tokens.

## Install

The SDK is distributed through GitHub. Add the following dependency to your app's `pubspec.yaml`.

```yaml
dependencies:
  indiebase:
    git:
      url: https://github.com/indiebase/sdks.git
      ref: main
      path: dart
```

If you clone this repository into a sibling `sdks/` directory, you can use a local path instead.

```yaml
dependencies:
  indiebase:
    path: ../sdks/dart
```

Run `flutter pub get` for a Flutter app or `dart pub get` for a Dart app.

Use `client.entitlements.access()` to read membership from all purchase channels. Redeem a project code with `client.entitlements.redeem(code)`.

## Restore purchases

Call `payments.restorePurchases()` when a signed-in user wants to recover a Paddle purchase. It checks the account's orders, renewals and refunds with Paddle and returns current account access. If `paymentProcessing` is true, show the payment as processing and let the user refresh. The user can retry after a temporary failure without starting another checkout.

For Apple purchases, invoke StoreKit's `AppStore.sync()` from the restore button, submit verified transaction IDs with `iap.verifyApple()`, then refresh `entitlements.access()`.

## iOS purchases during a Runtime outage

Fetch `iap.account()` after signing in. A native client reuses this binding in the same bearer session. Save the Apple UUID in secure storage per project and user to cover a cold start. Pass the saved UUID to StoreKit when the user taps Buy. StoreKit can complete payment while Indiebase is unavailable. An account-linked first purchase needs a binding prepared online.

If Apple confirms payment while account delivery is pending, keep the transaction unfinished and retry `iap.verifyApple(transactionId)` for its original account when the Runtime returns. Finish after delivery. Use StoreKit’s verified current entitlements for device-local membership and Indiebase’s reconciled entitlements for server and cross-platform access.

## Create a client

Copy the API endpoint from your Project overview and use it as `baseUrl`. Create a Project API Key
under **Settings → API Keys**. Keep the Control Plane's `PROJECT_ADMIN_TOKEN` on the server.

```dart
import 'package:indiebase/indiebase.dart';

final indiebase = IndiebaseClient(
  baseUrl: 'https://your-project.example.com',
  apiKey: 'ib_pk_…',
  sessionToken: await secureStorage.read(key: 'indiebase_session'),
);

final health = await indiebase.health();
```

After authentication, the SDK asynchronously reports the system locale region, device type, and
operating system for built-in user reports. The device fields are limited to those three values.
Set `collectClientContext: false` when creating the client to turn off reporting.

If you supply an `http.Client`, your app manages its lifecycle. If the SDK creates the HTTP client,
call `indiebase.close()` when you finish using it.

## Sign in and manage sessions

```dart
final result = await indiebase.auth.login(
  email: 'you@example.com',
  password: 'a-strong-password',
);

final token = result.sessionToken;
if (token != null) {
  await secureStorage.write(key: 'indiebase_session', value: token);
}

final currentUser = await indiebase.auth.me();
```

After successful registration, sign-in, magic link, password reset, or provider code exchange, the
SDK updates the client's in-memory session. Persist the token in platform secure storage, such as
Keychain or Keystore, and keep it out of logs and ordinary preferences.

On sign-out, revoke the remote session and clear the saved token.

```dart
await indiebase.auth.logout();
await secureStorage.delete(key: 'indiebase_session');
```

### Sign in with an identity provider

For hosted sign-in, the Runtime manages state, nonce, PKCE, and the provider callback.

```dart
final url = indiebase.auth.authorizationUrl(AuthProvider.google);
// Open url, then read the one-time code from the configured app return URL.
final session = await indiebase.auth.exchangeHandoff(
  AuthProvider.google,
  handoffCode,
);
```

For native sign-in, create and validate the provider authorization transaction in your app, then
exchange the returned authorization code.

```dart
final session = await indiebase.auth.exchangeAuthorizationCode(
  AuthProvider.google,
  code: providerCode,
  codeVerifier: codeVerifier,
  nonce: nonce,
);
```

For Tesla, also supply the selected Fleet API region. Use `auth` for provider sign-in and
`tesla` for Fleet API calls.

### Refresh provider tokens

```dart
final result = await indiebase.auth.refreshProviderTokens(AuthProvider.tesla);
if (result.providerAccessToken != null) {
  await secureStorage.write(key: 'tesla_access_token', value: result.providerAccessToken);
}
if (result.providerRefreshToken != null) {
  await secureStorage.write(key: 'tesla_refresh_token', value: result.providerRefreshToken);
}
```

Apple, Google, GitHub, X, and Tesla support token refresh. The SDK calls
`POST /v1/auth/:provider/refresh` using the current Indiebase session. The Runtime uses its stored
provider refresh token, saves the refreshed credentials, and returns token copies according to
the provider's `returnAccessToken` and `returnRefreshToken` settings. With both settings off,
`refreshed` is `true` and the token fields are `null`. The Indiebase session keeps its original
expiration.

If your app calls Fleet directly, schedule refreshes in the app and update the token in memory and
secure storage. Reauthorize the provider if a missing or invalid refresh token results in
`401 provider_reauthorization_required`. Tesla uses `tesla_reauthorization_required` or
`tesla_authorization_required`. A temporary social provider failure returns
`502 provider_refresh_failed` and preserves the existing grant for retry.

Google requires `access_type=offline` and X requires `offline.access`. Hosted OAuth requests these
automatically. Apps that manage OAuth themselves must request them. Configure GitHub to issue
refresh tokens. If an existing grant has no refresh token, request offline access again. Google may
require `prompt=consent`. Use a deployed Project Runtime that supports the refresh endpoint.

## Sync user data

Before syncing, enable the module on the Project's **Sync** page in the Console and create a
collection such as `trips` or `settings`. Collection names must match `[a-z][a-z0-9_-]{0,62}`.

- The Runtime syncs JSON objects, revisions, and tombstones for the signed-in end user.
- Store the opaque server cursor separately for each Project, end user, and collection.
- Run location, date, full-text, spatial, and compound queries against your app's local tables.
- Each exchange accepts up to six mutations. `SyncEngine` batches mutations and fetches all pages.
- A `recordId` identifies a record throughout its lifetime. A `mutationId` identifies a single
  idempotent write and must stay the same across retries.

### Use your existing database

`SyncEngine` works with any database through a `SyncStoreAdapter`. The adapter reads the outbox
and commits business table changes, mutation results, revisions, conflicts, and the cursor in one
local transaction.

```dart
final me = await indiebase.auth.me();
final scope = SyncScope(
  projectId: 'project-id-from-console',
  userId: me.user.id,
);

final engine = SyncEngine(
  api: indiebase.sync,
  store: mySyncStoreAdapter,
  scopeGuard: (candidate) =>
      activeUserId == candidate.userId &&
      candidate.projectId == scope.projectId,
);

final result = await engine.syncNow(scope, 'trips');
```

Concurrent `syncNow` calls for the same scope and collection share one in-flight operation. A call
made during sync also schedules a follow-up pass. By default, the engine makes up to three attempts
for `429` and `5xx` responses. If the Runtime returns `Retry-After`, the engine waits for the specified
number of seconds before retrying. Make `scopeGuard` return `false` as soon as the user signs out or
switches accounts. The engine then throws `SyncScopeInactive`.

Drift apps can use the optional [`indiebase_sync_drift`](../dart_sync_drift/README.md) adapter with
their existing database. For `sqflite`, native SQLite, Isar, or another local database, implement
the same two `SyncStoreAdapter` methods.

### Exchange changes directly

Call `exchange` directly to manage your own outbox and transactions.

```dart
final response = await indiebase.sync.exchange(
  'trips',
  cursor: savedOpaqueCursor,
  mutations: pendingMutations.take(6).toList(),
);

await localDatabase.transaction(() async {
  await applyMutationResults(response.mutationResults);
  await applyRemoteChanges(response.changes);
  await saveOpaqueCursor(response.nextCursor);
});

if (response.hasMore) {
  // Continue with response.nextCursor until hasMore is false.
}
```

Save `nextCursor` only after the full response is committed locally. If the transaction fails, keep
the previous cursor and original mutations, then retry with the same `mutationId` values.

## Handle errors

The SDK reports Runtime failures as `IndiebaseError`.

```dart
try {
  await engine.syncNow(scope, 'trips');
} on IndiebaseError catch (error) {
  if (error.code == 'module_disabled' ||
      error.code == 'sync_collection_not_found' ||
      error.code == 'sync_collection_gone') {
    // Configuration error: do not retry in a loop.
  } else {
    // Preserve error.code, error.status, and error.message for diagnosis.
  }
}
```

Resolve record conflicts in your application. Keep both the local data and the remote version until
the app decides to accept the remote change, merge and retry, or discard a rejected mutation.

`sync_collection_gone` means a Project administrator permanently deleted the collection. Stop
automatic sync for the collection and decide whether to clear or migrate its local data and outbox.
Manage collections in the Console.

## API groups

| API | Purpose |
| --- | --- |
| `auth` | Registration, sign-in, sessions, email verification, magic links, password resets, and provider sign-in |
| `sync` | Incremental user data exchange and a database-independent `SyncEngine` |
| `storage` | Upload, list, download, and delete private user files |
| `iap` | In-app purchase catalog and verification |
| `payments` | Online payments |
| `tesla` | Tesla Fleet API calls |
| `plugin(slug)` | Call `/v1/plugins/:slug/*` routes on installed plugins |
| `extension` | Call custom `/v1/app/*` routes on Code Projects |

Each Project Runtime serves the interactive API reference at `/docs` and its OpenAPI 3.1 definition
at `/openapi.json`.

## Plugin APIs

```dart
final plugin = indiebase.plugin('expo-updates');
final response = await plugin.fetch(
  '/manifest',
  headers: {
    'expo-platform': 'android',
    'expo-runtime-version': '1.0.0',
    'expo-protocol-version': '1',
  },
);
```

Use `plugin.json<T>()` for JSON endpoints and `plugin.fetch()` for binary or custom responses. The
SDK reuses the client's API key, session, and error handling and rejects invalid plugin slugs and
parent directory paths. Plugin requests go through the Project Runtime. Install and manage plugins
in the Console.
