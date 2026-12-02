# Indiebase TypeScript SDK

`@indiebase/sdk` calls the Indiebase Project Runtime `/v1` API from browsers, Node.js, and React Native.

## Install

The SDK is distributed as source. To use it in a pnpm application workspace, clone this repository
and include its `typescript/` and `contracts/` packages in your workspace. Add
`"@indiebase/sdk": "workspace:*"` to your application's dependencies, then run `pnpm install` from
the workspace root. Your build tool must support dependencies that export TypeScript source.

Use `client.entitlements.access()` to read membership from all purchase channels. Redeem a project code with `client.entitlements.redeem(code)`.

## Create a client

```ts
import { IndiebaseClient } from "@indiebase/sdk";

const indiebase = new IndiebaseClient({
  baseUrl: "https://your-project.example.com",
  apiKey: "ib_pk_…",
});

await indiebase.health();
```

After authentication in a browser, the SDK asynchronously reports the device's locale region,
device type, and operating system for built-in user reports. These are the only fields it collects
for those reports. Set `collectClientContext: false` to turn off reporting. Server-side Node.js
clients skip reporting.

Browsers use cookie sessions by default. For bearer sessions, set `sessionTransport: "bearer"` and
restore the opaque token from secure storage.

```ts
const indiebase = new IndiebaseClient({
  baseUrl: "https://your-project.example.com",
  apiKey: "ib_pk_…",
  sessionTransport: "bearer",
  sessionToken: (await secureStorage.get("indiebase_session")) ?? undefined,
});

const result = await indiebase.auth.login({ email, password });
if (result.sessionToken) {
  await secureStorage.set("indiebase_session", result.sessionToken);
}
```

## React Native

Use the same `@indiebase/sdk` package in React Native. The SDK relies on the host environment's web
APIs and has no `react-native` dependency. React Native defaults to bearer sessions. You can also
set the transport explicitly and persist the opaque token using your app's Keychain or Keystore
integration.

```ts
import { Platform } from "react-native";
import { IndiebaseClient } from "@indiebase/sdk";

const indiebase = new IndiebaseClient({
  baseUrl: "https://your-project.example.com",
  apiKey: "ib_pk_…",
  sessionTransport: "bearer",
  sessionToken: (await secureStorage.get("indiebase_session")) ?? undefined,
  clientContext: {
    deviceType: Platform.isPad ? "tablet" : "mobile",
    operatingSystem: Platform.OS,
  },
});
```

The SDK uses the global `fetch`, `Headers`, and `URL` APIs provided by React Native. If you supply the
optional `clientContext`, the SDK adds `sdk: "javascript"`. For hosted OAuth, open the authorization
URL with `Linking.openURL()` and read the Indiebase handoff code from the Universal Link or App
Link. If your app manages provider OAuth, PKCE, and state, call `auth.exchangeAuthorizationCode()`.

The Paddle.js overlay runs in the browser. In React Native, start Apple or Google purchases through
your app's StoreKit or Play Billing integration, then verify them with `iap.verifyApple()` or
`iap.verifyGoogle()`.

## Restore purchases

Call `payments.restorePurchases()` when a signed-in user wants to recover a Paddle purchase. It checks the account's orders, renewals and refunds with Paddle and returns current account access. If `paymentProcessing` is true, show the payment as processing and let the user refresh. The user can retry after a temporary failure without starting another checkout.

For Apple purchases, invoke StoreKit's `AppStore.sync()` from the restore button, submit verified transaction IDs with `iap.verifyApple()`, then refresh `entitlements.access()`.

## iOS purchases during a Runtime outage

Fetch `iap.account()` after signing in. A native client reuses this binding in the same bearer session. Save the Apple UUID in secure storage per project and user to cover a cold start. Pass the saved UUID to StoreKit when the user taps Buy. StoreKit can complete payment while Indiebase is unavailable. An account-linked first purchase needs a binding prepared online.

If Apple confirms payment while account delivery is pending, keep the transaction unfinished and retry `iap.verifyApple(transactionId)` for its original account when the Runtime returns. Finish after delivery. Use StoreKit’s verified current entitlements for device-local membership and Indiebase’s reconciled entitlements for server and cross-platform access.

## Refresh provider tokens

```ts
const result = await indiebase.auth.refreshProviderTokens("tesla");
if (result.providerAccessToken) {
  await secureStorage.set("tesla_access_token", result.providerAccessToken);
}
if (result.providerRefreshToken) {
  await secureStorage.set("tesla_refresh_token", result.providerRefreshToken);
}
```

Apple, Google, GitHub, X, and Tesla support token refresh. The SDK calls
`POST /v1/auth/:provider/refresh` using the current Indiebase session. The Runtime uses its stored
provider refresh token, saves the refreshed credentials, and returns token copies according to
the provider's `returnAccessToken` and `returnRefreshToken` settings. With both settings off, the
response contains only `{ refreshed: true }`. The Indiebase session keeps its original expiration.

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

The SDK exchanges changes with the Runtime. Your application manages its database and sync
schedule.

```ts
const response = await indiebase.sync.exchange("trips", {
  cursor: savedOpaqueCursor,
  mutations: [
    {
      mutationId: stableMutationId,
      recordId: trip.id,
      operation: "put",
      baseRevision: knownRemoteRevision,
      payload: trip.toSyncJson(),
    },
  ],
});

await localDatabase.transaction(async () => {
  await applyMutationResults(response.mutationResults);
  await applyRemoteChanges(response.changes);
  await saveOpaqueCursor(response.nextCursor);
});
```

- Start with `cursor: null`. Store `nextCursor` separately for each Project, end user, and collection.
  Pass the opaque cursor back exactly as returned.
- Upload at most six mutations per exchange. When `hasMore` is `true`, fetch the next page with the
  new cursor.
- Advance the cursor only after the entire local transaction succeeds.
- Keep the same `mutationId` when retrying a mutation. Keep the same `recordId` for the life of the
  record.
- Apply your application's conflict policy when a local mutation and a remote change affect the
  same record.
- Run location, date, full-text, and compound queries against your local business tables after
  syncing.
- `410 sync_collection_gone` means an administrator permanently deleted the collection. Stop
  automatic retries and clear or migrate the local outbox. Manage collections in the Console.

## Handle errors

```ts
import { IndiebaseError } from "@indiebase/sdk";

try {
  await indiebase.sync.exchange("trips", { cursor: null, mutations: [] });
} catch (error) {
if (error instanceof IndiebaseError) {
    console.error(error.code, error.status, error.retryAfterSeconds, error.message);
  }
}
```

`retryAfterSeconds` is the Runtime's `Retry-After` value in seconds. Limit retries to `429` and
retryable temporary errors. Treat `sync_collection_gone` as terminal.

The core APIs are `auth`, `iap`, `payments`, `storage`, `sync`, and `tesla`. Use `extension` to call
custom Code Project routes. Each Project Runtime serves the interactive API reference at `/docs`
and its OpenAPI 3.1 definition at `/openapi.json`.

## Plugin APIs

Call installed plugins through your Project Runtime gateway. The SDK uses your existing Project
endpoint.

```ts
const plugin = indiebase.plugin("expo-updates");
const response = await plugin.fetch("/manifest", {
  headers: {
    "expo-platform": "ios",
    "expo-runtime-version": "1.0.0",
    "expo-protocol-version": "1",
  },
});
```

Use `plugin.json<T>()` for JSON endpoints and `plugin.fetch()` for binary or custom responses. Both
reuse the client's API key, session, and error handling and reject invalid plugin slugs and parent
directory paths. Install and manage plugins in the Console.
