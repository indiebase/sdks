import { afterEach, describe, expect, it, vi } from "vitest";

import { IndiebaseClient, IndiebaseError } from "../src/index";

afterEach(() => vi.unstubAllGlobals());

it.each(["apple", "google", "github", "x", "tesla"] as const)(
  "refreshes %s token copies with the current opaque session",
  async (provider) => {
    const fetch = vi
      .fn<typeof globalThis.fetch>()
      .mockResolvedValueOnce(
        Response.json({
          refreshed: true,
          providerAccessToken: "new-access",
          providerRefreshToken: "new-refresh",
        }),
      )
      .mockResolvedValueOnce(Response.json({ refreshed: true }))
      .mockResolvedValueOnce(
        Response.json(
          {
            error: { code: "tesla_reauthorization_required", message: "Tesla authorization must be renewed" },
          },
          { status: 401 },
        ),
      );
    const client = new IndiebaseClient({ baseUrl: "https://app.example", sessionToken: "opaque-session", fetch });

    await expect(client.auth.refreshProviderTokens(provider)).resolves.toEqual({
      refreshed: true,
      providerAccessToken: "new-access",
      providerRefreshToken: "new-refresh",
    });
    expect(fetch.mock.calls[0]![0]).toBe(`https://app.example/v1/auth/${provider}/refresh`);
    expect(fetch.mock.calls[0]![1]?.method).toBe("POST");
    expect(new Headers(fetch.mock.calls[0]![1]?.headers).get("Authorization")).toBe("Bearer opaque-session");
    await expect(client.auth.refreshProviderTokens(provider)).resolves.toEqual({ refreshed: true });
    await expect(client.auth.refreshProviderTokens(provider)).rejects.toMatchObject({
      code: "tesla_reauthorization_required",
      status: 401,
    });
    expect(client.auth.sessionToken).toBe("opaque-session");
  },
);

describe("IndiebaseClient", () => {
  it("reads the project health endpoint", async () => {
    const fetch = vi
      .fn<typeof globalThis.fetch>()
      .mockResolvedValue(Response.json({ provider: "aws", service: "project", status: "ok" }));
    const client = new IndiebaseClient({ baseUrl: "https://app.example/", fetch });

    await expect(client.health()).resolves.toEqual({
      provider: "aws",
      service: "project",
      status: "ok",
    });
    expect(fetch.mock.calls[0]![0]).toBe("https://app.example/v1/health");
    expect(fetch.mock.calls[0]![1]?.credentials).toBe("include");
  });

  it("calls browser fetch with the global receiver", async () => {
    const fetch = function (this: unknown) {
      expect(this).toBe(globalThis);
      return Promise.resolve(Response.json({ provider: "cloudflare", service: "project", status: "ok" }));
    } as typeof globalThis.fetch;
    const client = new IndiebaseClient({ baseUrl: "https://app.example", fetch });

    await expect(client.health()).resolves.toMatchObject({ status: "ok" });
  });

  it("registers a project user with the bearer transport enabled", async () => {
    const fetch = vi
      .fn<typeof globalThis.fetch>()
      .mockResolvedValue(
        Response.json(
          { sessionToken: "opaque-session", user: { id: "user-1", email: "dev@example.com", emailVerified: false } },
          { status: 201 },
        ),
      );
    const client = new IndiebaseClient({ baseUrl: "https://app.example", fetch, sessionTransport: "bearer" });

    await expect(client.auth.register({ email: "dev@example.com", password: "long-enough-password" })).resolves.toEqual(
      {
        sessionToken: "opaque-session",
        user: { id: "user-1", email: "dev@example.com", emailVerified: false },
      },
    );
    const [, init] = fetch.mock.calls[0]!;
    expect(fetch.mock.calls[0]![0]).toBe("https://app.example/v1/auth/register");
    expect(init).toMatchObject({
      method: "POST",
      body: JSON.stringify({ email: "dev@example.com", password: "long-enough-password", sessionTransport: "bearer" }),
    });
    expect(init?.credentials).toBeUndefined();
    expect(new Headers(init?.headers).get("Content-Type")).toBe("application/json");
    expect(client.auth.sessionToken).toBe("opaque-session");
  });

  it("uses bearer sessions in React Native without relying on browser globals", async () => {
    vi.stubGlobal("navigator", {
      language: "en-US",
      maxTouchPoints: 5,
      product: "ReactNative",
    });
    const fetch = vi.fn<typeof globalThis.fetch>().mockImplementation(async (input) =>
      String(input).endsWith("/v1/auth/client-context")
        ? new Response(null, { status: 204 })
        : Response.json({
            sessionToken: "native-session",
            user: { id: "user-1", email: "native@example.com", emailVerified: true },
          }),
    );
    const client = new IndiebaseClient({ baseUrl: "https://app.example", fetch });

    const result = await client.auth.login({ email: "native@example.com", password: "long-enough-password" });
    await vi.waitFor(() => expect(fetch).toHaveBeenCalledTimes(2));

    expect(result.sessionToken).toBe("native-session");
    expect(fetch.mock.calls[0]![1]).toMatchObject({
      body: JSON.stringify({
        email: "native@example.com",
        password: "long-enough-password",
        sessionTransport: "bearer",
      }),
    });
    expect(fetch.mock.calls[0]![1]?.credentials).toBeUndefined();
    expect(fetch.mock.calls[1]![1]).toMatchObject({
      body: JSON.stringify({
        deviceType: "mobile",
        operatingSystem: "other",
        sdk: "javascript",
        regionCode: "US",
      }),
    });
  });

  it("records a successful 204 client context only once per session, including cookie sessions", async () => {
    vi.stubGlobal("navigator", { language: "en-US", userAgent: "Mozilla/5.0", maxTouchPoints: 0 });
    const fetch = vi
      .fn<typeof globalThis.fetch>()
      .mockImplementation(async (input) =>
        String(input).endsWith("/v1/auth/client-context")
          ? new Response(null, { status: 204 })
          : Response.json({ user: { id: "user-1", email: "dev@example.com", emailVerified: true } }),
      );
    const client = new IndiebaseClient({ baseUrl: "https://app.example", fetch });
    await client.auth.login({ email: "dev@example.com", password: "long-enough-password" });
    await new Promise((resolve) => setTimeout(resolve, 0));
    await client.auth.me();
    await client.auth.me();
    expect(fetch.mock.calls.filter(([input]) => String(input).endsWith("/v1/auth/client-context"))).toHaveLength(1);

    await client.auth.login({ email: "other@example.com", password: "long-enough-password" });
    await new Promise((resolve) => setTimeout(resolve, 0));
    expect(fetch.mock.calls.filter(([input]) => String(input).endsWith("/v1/auth/client-context"))).toHaveLength(2);
  });

  it("keeps pending client context isolated when the session changes", async () => {
    const pending = Promise.withResolvers<Response>();
    const calls: RequestInit[] = [];
    const fetch = vi.fn<typeof globalThis.fetch>().mockImplementation(async (input, init) => {
      if (String(input).endsWith("/v1/auth/client-context")) {
        calls.push(init!);
        return calls.length === 1 ? pending.promise : new Response(null, { status: 204 });
      }
      return Response.json({ user: { id: "user-1", email: null, emailVerified: true } });
    });
    const client = new IndiebaseClient({
      baseUrl: "https://app.example",
      sessionToken: "first-session",
      clientContext: { deviceType: "mobile", operatingSystem: "ios" },
      fetch,
    });
    await client.auth.me();
    client.auth.setSessionToken("second-session");
    await client.auth.me();
    expect(calls).toHaveLength(2);
    expect(new Headers(calls[1]?.headers).get("Authorization")).toBe("Bearer second-session");
    pending.resolve(new Response(null, { status: 204 }));
    await new Promise((resolve) => setTimeout(resolve, 0));
    await client.auth.me();
    expect(calls).toHaveLength(2);
  });

  it("accepts application-provided React Native client context", async () => {
    vi.stubGlobal("navigator", { product: "ReactNative" });
    const fetch = vi.fn<typeof globalThis.fetch>().mockImplementation(async (input) =>
      String(input).endsWith("/v1/auth/client-context")
        ? new Response(null, { status: 204 })
        : Response.json({
            sessionToken: "native-session",
            user: { id: "user-1", email: "native@example.com", emailVerified: true },
          }),
    );
    const client = new IndiebaseClient({
      baseUrl: "https://app.example",
      fetch,
      clientContext: { deviceType: "tablet", operatingSystem: "ios", regionCode: "GB" },
    });

    await client.auth.login({ email: "native@example.com", password: "long-enough-password" });
    await vi.waitFor(() => expect(fetch).toHaveBeenCalledTimes(2));

    expect(JSON.parse(String(fetch.mock.calls[1]![1]?.body))).toEqual({
      deviceType: "tablet",
      operatingSystem: "ios",
      sdk: "javascript",
      regionCode: "GB",
    });
  });

  it("sends the Project API key on authentication requests", async () => {
    const fetch = vi
      .fn<typeof globalThis.fetch>()
      .mockResolvedValue(Response.json({ user: { id: "user-1", email: "dev@example.com", emailVerified: false } }));
    const client = new IndiebaseClient({ baseUrl: "https://app.example", fetch, apiKey: "ib_pk_public" });

    await client.auth.login({ email: "dev@example.com", password: "long-enough-password" });

    expect(new Headers(fetch.mock.calls[0]![1]?.headers).get("X-Indiebase-Key")).toBe("ib_pk_public");
  });

  it("verifies the current user's email with the opaque session", async () => {
    const fetch = vi
      .fn<typeof globalThis.fetch>()
      .mockResolvedValue(Response.json({ user: { id: "user-1", email: "dev@example.com", emailVerified: true } }));
    const client = new IndiebaseClient({ baseUrl: "https://app.example", fetch, sessionToken: "opaque-session" });

    await client.auth.verifyEmail({ code: "7K9M4P2Q" });

    const [, init] = fetch.mock.calls[0]!;
    expect(fetch.mock.calls[0]![0]).toBe("https://app.example/v1/auth/verify-email");
    expect(init).toMatchObject({ method: "POST", body: JSON.stringify({ code: "7K9M4P2Q" }) });
    expect(new Headers(init?.headers).get("Authorization")).toBe("Bearer opaque-session");
  });

  it("requests a fresh verification email for the current session", async () => {
    const result = {
      user: { id: "user-1", email: "dev@example.com", emailVerified: false },
      emailVerification: { deliveryId: "delivery-2", status: "queued" },
    };
    const fetch = vi.fn<typeof globalThis.fetch>().mockResolvedValue(Response.json(result));
    const client = new IndiebaseClient({ baseUrl: "https://app.example", fetch, sessionToken: "opaque-session" });
    await expect(client.auth.resendVerificationEmail()).resolves.toEqual(result);
    const [url, init] = fetch.mock.calls[0]!;
    expect(url).toBe("https://app.example/v1/auth/verify-email/resend");
    expect(init?.method).toBe("POST");
    expect(new Headers(init?.headers).get("Authorization")).toBe("Bearer opaque-session");
  });

  it("requests and exchanges a Magic Link using the configured session transport", async () => {
    const fetch = vi
      .fn<typeof globalThis.fetch>()
      .mockResolvedValueOnce(Response.json({ accepted: true }, { status: 202 }))
      .mockResolvedValueOnce(
        Response.json({
          sessionToken: "magic-session",
          user: { id: "user-1", email: "dev@example.com", emailVerified: true },
        }),
      );
    const client = new IndiebaseClient({
      baseUrl: "https://app.example",
      fetch,
      apiKey: "ib_pk_public",
      sessionTransport: "bearer",
    });

    await expect(client.auth.requestMagicLink({ email: "dev@example.com" })).resolves.toEqual({ accepted: true });
    await client.auth.exchangeMagicLink({ code: "one-time-code" });

    expect(fetch.mock.calls[0]![0]).toBe("https://app.example/v1/auth/magic-link/request");
    expect(fetch.mock.calls[1]![1]).toMatchObject({
      body: JSON.stringify({ code: "one-time-code", sessionTransport: "bearer" }),
    });
  });

  it("requests and confirms a password reset", async () => {
    const fetch = vi
      .fn<typeof globalThis.fetch>()
      .mockResolvedValueOnce(Response.json({ accepted: true }, { status: 202 }))
      .mockResolvedValueOnce(
        Response.json({
          sessionToken: "new-session",
          user: { id: "user-1", email: "dev@example.com", emailVerified: true },
        }),
      );
    const client = new IndiebaseClient({
      baseUrl: "https://app.example",
      fetch,
      apiKey: "ib_pk_public",
      sessionTransport: "bearer",
    });

    await client.auth.requestPasswordReset({ email: "dev@example.com" });
    await client.auth.confirmPasswordReset({ token: "reset-token", password: "new-long-password" });

    expect(fetch.mock.calls[0]![0]).toBe("https://app.example/v1/auth/password-reset/request");
    expect(fetch.mock.calls[1]![1]).toMatchObject({
      body: JSON.stringify({
        token: "reset-token",
        password: "new-long-password",
        sessionTransport: "bearer",
      }),
    });
  });

  it("encodes Unicode filenames into an HTTP-safe upload header", async () => {
    const object = {
      id: "file-1",
      filename: "设计图 🧪.txt",
      contentType: "text/plain",
      size: 5,
      createdAt: 1,
    };
    const fetch = vi
      .fn<typeof globalThis.fetch>()
      .mockResolvedValueOnce(Response.json({ file: object }))
      .mockResolvedValueOnce(Response.json({ files: [object] }));
    const client = new IndiebaseClient({ baseUrl: "https://app.example", fetch });

    await expect(client.storage.upload("设计图 🧪.txt", "hello", "text/plain")).resolves.toMatchObject({
      id: "file-1",
      filename: "设计图 🧪.txt",
    });
    await expect(client.storage.list()).resolves.toEqual([object]);

    const headers = new Headers(fetch.mock.calls[0]![1]?.headers);
    expect(headers.get("X-Indiebase-Filename")).toBe(`UTF-8''${encodeURIComponent("设计图 🧪.txt")}`);
  });

  it("surfaces structured API errors", async () => {
    const fetch = vi
      .fn<typeof globalThis.fetch>()
      .mockResolvedValue(
        Response.json(
          { error: { code: "invalid_credentials", message: "Invalid email or password" } },
          { status: 401 },
        ),
      );
    const client = new IndiebaseClient({ baseUrl: "https://app.example", fetch });

    const error = await client.auth
      .login({ email: "dev@example.com", password: "wrong-password" })
      .catch((cause: unknown) => cause);
    expect(error).toBeInstanceOf(IndiebaseError);
    expect(error).toMatchObject({ code: "invalid_credentials", status: 401, message: "Invalid email or password" });
  });

  it("preserves Retry-After seconds on SDK errors", async () => {
    const fetch = vi
      .fn<typeof globalThis.fetch>()
      .mockResolvedValue(
        Response.json(
          { error: { code: "rate_limited", message: "Try again later" } },
          { status: 429, headers: { "Retry-After": "60" } },
        ),
      );
    const client = new IndiebaseClient({ baseUrl: "https://app.example", fetch });

    await expect(client.sync.exchange("trips", { cursor: null, mutations: [] })).rejects.toMatchObject({
      code: "rate_limited",
      status: 429,
      retryAfterSeconds: 60,
    });
  });

  it("normalizes invalid JSON responses into an SDK error", async () => {
    const fetch = vi.fn<typeof globalThis.fetch>().mockResolvedValue(new Response("not-json"));
    const client = new IndiebaseClient({ baseUrl: "https://app.example", fetch });

    await expect(client.health()).rejects.toMatchObject({
      code: "invalid_response",
      status: 200,
      message: "Indiebase returned an invalid JSON response",
    });
  });

  it("routes Tesla Fleet calls through Indiebase with the project session", async () => {
    const fetch = vi.fn<typeof globalThis.fetch>().mockResolvedValue(Response.json({ response: [] }));
    const client = new IndiebaseClient({ baseUrl: "https://app.example", fetch, sessionToken: "opaque-session" });

    await client.tesla.fleet("/api/1/vehicles");

    const [, init] = fetch.mock.calls[0]!;
    expect(fetch.mock.calls[0]![0]).toBe("https://app.example/v1/auth/tesla/fleet/api/1/vehicles");
    expect(new Headers(init?.headers).get("Authorization")).toBe("Bearer opaque-session");
  });

  it("calls Code Project extension routes through the shared transport", async () => {
    const fetch = vi
      .fn<typeof globalThis.fetch>()
      .mockResolvedValue(Response.json({ vehicles: [{ id: "vehicle-1" }] }));
    const client = new IndiebaseClient({
      baseUrl: "https://app.example",
      fetch,
      apiKey: "ib_pk_public",
      sessionToken: "opaque-session",
    });

    await expect(
      client.extension.json<{ vehicles: Array<{ id: string }> }>("/v1/app/vehicles", {
        method: "POST",
        body: { includeOffline: true },
      }),
    ).resolves.toEqual({ vehicles: [{ id: "vehicle-1" }] });

    const [, init] = fetch.mock.calls[0]!;
    expect(fetch.mock.calls[0]![0]).toBe("https://app.example/v1/app/vehicles");
    expect(init).toMatchObject({ method: "POST", body: JSON.stringify({ includeOffline: true }) });
    expect(new Headers(init?.headers).get("Authorization")).toBe("Bearer opaque-session");
    expect(new Headers(init?.headers).get("X-Indiebase-Key")).toBe("ib_pk_public");
  });

  it("scopes plugin requests to a validated plugin slug", async () => {
    const fetch = vi.fn<typeof globalThis.fetch>().mockResolvedValue(Response.json({ update: null }));
    const client = new IndiebaseClient({ baseUrl: "https://app.example", fetch, apiKey: "ib_pk_public" });

    await expect(client.plugin("expo-updates").json("manifest?platform=ios")).resolves.toEqual({ update: null });
    expect(fetch.mock.calls[0]![0]).toBe("https://app.example/v1/plugins/expo-updates/manifest?platform=ios");
    expect(() => client.plugin("../admin")).toThrow(TypeError);
    expect(() => client.plugin("expo-updates").fetch("../admin")).toThrow(TypeError);
    expect(() => client.plugin("expo-updates").fetch("/%2e%2e/%2e%2e/health")).toThrow(TypeError);
    expect(() => client.plugin("expo-updates").fetch("/assets/%2Fadmin")).toThrow(TypeError);
  });

  it("exchanges an opaque cursor and mutations through the sync domain", async () => {
    const response = {
      mutationResults: [],
      changes: [],
      nextCursor: "opaque-cursor",
      hasMore: false,
      idempotencyWindowSeconds: 2592000,
    };
    const fetch = vi.fn<typeof globalThis.fetch>().mockResolvedValue(Response.json(response));
    const client = new IndiebaseClient({
      baseUrl: "https://app.example",
      fetch,
      apiKey: "ib_pk_public",
      sessionToken: "opaque-session",
    });

    await expect(client.sync.exchange("trips", { cursor: null, mutations: [] })).resolves.toEqual(response);
    expect(fetch.mock.calls[0]![0]).toBe("https://app.example/v1/sync/trips");
    expect(fetch.mock.calls[0]![1]).toMatchObject({
      method: "POST",
      body: JSON.stringify({ cursor: null, mutations: [] }),
    });
    expect(new Headers(fetch.mock.calls[0]![1]?.headers).get("Authorization")).toBe("Bearer opaque-session");
    expect(new Headers(fetch.mock.calls[0]![1]?.headers).get("X-Indiebase-Key")).toBe("ib_pk_public");
    expect(() => client.sync.exchange("../users", { cursor: null, mutations: [] })).toThrow(TypeError);
    expect(() =>
      client.sync.exchange("trips", {
        cursor: null,
        mutations: Array.from({ length: 7 }, (_, index) => ({
          mutationId: `mutation-${index}`,
          recordId: `trip-${index}`,
          operation: "put" as const,
          baseRevision: 0,
          payload: { index },
        })),
      }),
    ).toThrow(RangeError);
  });

  it("starts social authorization and exchanges the one-time handoff", async () => {
    const fetch = vi
      .fn<typeof globalThis.fetch>()
      .mockResolvedValueOnce(
        Response.json({
          sessionToken: "social-session",
          providerAccessToken: "provider-access",
          user: { id: "user-1", email: null, emailVerified: false },
        }),
      )
      .mockResolvedValueOnce(Response.json({ user: { id: "user-1", email: null, emailVerified: false } }));
    const client = new IndiebaseClient({
      baseUrl: "https://app.example/",
      fetch,
      apiKey: "ib_pk_public",
      sessionTransport: "bearer",
      collectClientContext: false,
    });

    expect(client.auth.authorizationUrl("apple")).toBe("https://app.example/v1/auth/apple/authorize");
    expect(client.auth.authorizationUrl("github")).toBe("https://app.example/v1/auth/github/authorize");
    expect(client.auth.authorizationUrl("x")).toBe("https://app.example/v1/auth/x/authorize");
    expect(client.auth.authorizationUrl("tesla", { region: "europe" })).toBe(
      "https://app.example/v1/auth/tesla/authorize?region=europe",
    );
    await expect(client.auth.exchangeHandoff("apple", "one-time-code")).resolves.toMatchObject({
      providerAccessToken: "provider-access",
    });
    await client.auth.me();

    expect(fetch.mock.calls[0]![0]).toBe("https://app.example/v1/auth/apple/session");
    expect(fetch.mock.calls[0]![1]).toMatchObject({
      method: "POST",
      body: JSON.stringify({ code: "one-time-code", sessionTransport: "bearer" }),
    });
    expect(new Headers(fetch.mock.calls[1]![1]?.headers).get("Authorization")).toBe("Bearer social-session");
  });

  it("exchanges app-handled authorization codes and saves the Indiebase session", async () => {
    const fetch = vi
      .fn<typeof globalThis.fetch>()
      .mockResolvedValueOnce(
        Response.json({
          sessionToken: "github-session",
          providerAccessToken: "provider-access",
          user: { id: "user-1", email: "native@example.com", emailVerified: true },
        }),
      )
      .mockResolvedValueOnce(
        Response.json({
          sessionToken: "tesla-session",
          providerRefreshToken: "provider-refresh",
          user: { id: "user-1", email: null, emailVerified: false },
        }),
      );
    const client = new IndiebaseClient({
      baseUrl: "https://app.example",
      fetch,
      apiKey: "ib_pk_public",
      collectClientContext: false,
    });

    await expect(
      client.auth.exchangeAuthorizationCode("github", {
        code: "provider-code",
        codeVerifier: "v".repeat(43),
      }),
    ).resolves.toMatchObject({ sessionToken: "github-session", providerAccessToken: "provider-access" });
    expect(client.auth.sessionToken).toBe("github-session");
    await expect(
      client.auth.exchangeAuthorizationCode("tesla", {
        code: "tesla-code",
        codeVerifier: "t".repeat(43),
        nonce: "client-nonce",
        region: "europe",
      }),
    ).resolves.toMatchObject({ sessionToken: "tesla-session", providerRefreshToken: "provider-refresh" });

    expect(fetch.mock.calls[0]![0]).toBe("https://app.example/v1/auth/github/native/session");
    expect(fetch.mock.calls[0]![1]).toMatchObject({
      method: "POST",
      body: JSON.stringify({ code: "provider-code", codeVerifier: "v".repeat(43) }),
    });
    expect(fetch.mock.calls[1]![0]).toBe("https://app.example/v1/auth/tesla/native/session");
    expect(fetch.mock.calls[1]![1]).toMatchObject({
      body: JSON.stringify({
        code: "tesla-code",
        codeVerifier: "t".repeat(43),
        nonce: "client-nonce",
        region: "europe",
      }),
    });
    expect(client.auth.sessionToken).toBe("tesla-session");
  });

  it("reads authentication status for Tesla through the shared auth API", async () => {
    const fetch = vi.fn<typeof globalThis.fetch>().mockResolvedValue(
      Response.json({
        provider: "tesla",
        enabled: true,
        configured: true,
        callbackUrl: "https://app.example/v1/auth/tesla/callback",
        authenticated: false,
        regions: ["europe"],
        scopesByRegion: { europe: ["openid", "offline_access"] },
      }),
    );
    const client = new IndiebaseClient({ baseUrl: "https://app.example", fetch });

    await expect(client.auth.status("tesla")).resolves.toMatchObject({
      provider: "tesla",
      regions: ["europe"],
    });
    expect(fetch.mock.calls[0]![0]).toBe("https://app.example/v1/auth/tesla/status");
  });

  it("verifies store purchases and reads the resulting access", async () => {
    const fetch = vi
      .fn<typeof globalThis.fetch>()
      .mockResolvedValueOnce(Response.json({ verified: true, transactionId: "transaction-1", granted: true }))
      .mockResolvedValueOnce(Response.json({ entitlements: [], consumableBalances: [] }));
    const client = new IndiebaseClient({ baseUrl: "https://app.example", fetch, sessionToken: "opaque-session" });

    await expect(client.iap.verifyApple("apple-transaction")).resolves.toEqual({
      verified: true,
      transactionId: "transaction-1",
      granted: true,
    });
    await expect(client.entitlements.access()).resolves.toEqual({ entitlements: [], consumableBalances: [] });

    expect(fetch.mock.calls[0]![0]).toBe("https://app.example/v1/iap/purchases/apple");
    expect(fetch.mock.calls[0]![1]).toMatchObject({
      method: "POST",
      body: JSON.stringify({ transactionId: "apple-transaction" }),
    });
    expect(new Headers(fetch.mock.calls[0]![1]?.headers).get("Authorization")).toBe("Bearer opaque-session");
  });

  it("binds store accounts, verifies Google Play, and spends credits idempotently", async () => {
    const account = {
      appleAppAccountToken: "71e86d34-4848-4121-b91a-3c10ec836499",
      googleObfuscatedAccountId: "71e86d3448484121b91a3c10ec836499",
    };
    const fetch = vi
      .fn<typeof globalThis.fetch>()
      .mockResolvedValueOnce(Response.json(account))
      .mockResolvedValueOnce(Response.json({ verified: true, transactionId: "google-order-1", granted: true }))
      .mockResolvedValueOnce(Response.json({ productKey: "coins_100", balance: 90 }));
    const client = new IndiebaseClient({ baseUrl: "https://app.example", fetch, sessionToken: "opaque-session" });

    await expect(client.iap.account()).resolves.toEqual(account);
    await client.iap.verifyGoogle({
      applicationId: "application-1",
      storeProductId: "coins.100",
      purchaseToken: "purchase-token",
    });
    await expect(client.iap.consume("coins_100", 10, "checkout-action-1")).resolves.toEqual({
      productKey: "coins_100",
      balance: 90,
    });

    expect(fetch.mock.calls[1]![1]).toMatchObject({
      method: "POST",
      body: JSON.stringify({
        applicationId: "application-1",
        storeProductId: "coins.100",
        purchaseToken: "purchase-token",
      }),
    });
    expect(fetch.mock.calls[2]![0]).toBe("https://app.example/v1/iap/consumables/coins_100/consume");
    expect(fetch.mock.calls[2]![1]).toMatchObject({
      body: JSON.stringify({ amount: 10, idempotencyKey: "checkout-action-1" }),
    });
  });

  it("reuses the prepared store account during a Runtime outage only for its bearer session", async () => {
    const account = { appleAppAccountToken: "71e86d34-4848-4121-b91a-3c10ec836499", googleObfuscatedAccountId: "a" };
    const fetch = vi
      .fn<typeof globalThis.fetch>()
      .mockResolvedValueOnce(Response.json(account))
      .mockRejectedValue(new TypeError("Runtime unavailable"));
    const client = new IndiebaseClient({ baseUrl: "https://app.example", sessionToken: "first", fetch });
    (await client.iap.account()).appleAppAccountToken = "mutated";
    await expect(client.iap.account()).resolves.toEqual(account);
    expect(fetch).toHaveBeenCalledTimes(1);
    await expect(client.iap.verifyApple("transaction")).rejects.toThrow("Runtime unavailable");
    client.auth.setSessionToken("second");
    await expect(client.iap.account()).rejects.toThrow("Runtime unavailable");
  });

  it("discards a pending store account response after a session switch", async () => {
    let resolve!: (response: Response) => void;
    const fetch = vi
      .fn<typeof globalThis.fetch>()
      .mockReturnValueOnce(
        new Promise((done) => {
          resolve = done;
        }),
      )
      .mockRejectedValue(new TypeError("Runtime unavailable"));
    const client = new IndiebaseClient({ baseUrl: "https://app.example", sessionToken: "first", fetch });
    const pending = client.iap.account();
    client.auth.setSessionToken("second");
    resolve(Response.json({ appleAppAccountToken: "old", googleObfuscatedAccountId: "old" }));
    await expect(pending).rejects.toThrow("purchase account changed");
    await expect(client.iap.account()).rejects.toThrow("Runtime unavailable");
  });

  it("looks up cookie-based purchase accounts for each request", async () => {
    const fetch = vi
      .fn<typeof globalThis.fetch>()
      .mockResolvedValueOnce(Response.json({ appleAppAccountToken: "first", googleObfuscatedAccountId: "first" }))
      .mockResolvedValueOnce(Response.json({ appleAppAccountToken: "second", googleObfuscatedAccountId: "second" }));
    const client = new IndiebaseClient({ baseUrl: "https://app.example", sessionTransport: "cookie", fetch });
    expect((await client.iap.account()).appleAppAccountToken).toBe("first");
    expect((await client.iap.account()).appleAppAccountToken).toBe("second");
  });

  it("requests account memberships, starts a trial and opens an owned checkout portal", async () => {
    const fetch = vi
      .fn<typeof globalThis.fetch>()
      .mockResolvedValueOnce(
        Response.json({ memberships: [], availableTrials: [{ entitlementKey: "pro", durationMinutes: 45 }] }),
      )
      .mockResolvedValueOnce(Response.json({ expiresAt: 123 }))
      .mockResolvedValueOnce(Response.json({ url: "https://customer-portal.paddle.com/example" }));
    const client = new IndiebaseClient({
      baseUrl: "https://app.example",
      apiKey: "test",
      sessionToken: "session",
      fetch,
    });
    expect((await client.entitlements.memberships()).availableTrials[0]?.durationMinutes).toBe(45);
    await expect(client.entitlements.startTrial("pro")).resolves.toEqual({ expiresAt: 123 });
    await expect(client.payments.openBillingPortal("checkout")).resolves.toEqual({
      url: "https://customer-portal.paddle.com/example",
    });
    expect(fetch.mock.calls.map(([url, init]) => [new URL(String(url)).pathname, init?.method ?? "GET"])).toEqual([
      ["/v1/entitlements/memberships", "GET"],
      ["/v1/entitlements/pro/trial", "POST"],
      ["/v1/payments/checkouts/checkout/portal", "POST"],
    ]);
  });

  it("reconciles every purchase page before returning current account access", async () => {
    const access = { entitlements: [], consumableBalances: [] };
    const fetch = vi
      .fn<typeof globalThis.fetch>()
      .mockResolvedValueOnce(Response.json({ nextCursor: "page2", paymentProcessing: true }))
      .mockResolvedValueOnce(Response.json({ nextCursor: null, paymentProcessing: false }))
      .mockResolvedValueOnce(Response.json(access));
    const client = new IndiebaseClient({ baseUrl: "https://app.example", sessionToken: "user", fetch });
    await expect(client.payments.restorePurchases()).resolves.toEqual({ ...access, paymentProcessing: true });
    expect(
      fetch.mock.calls.map(([url, init]) => [String(url).slice("https://app.example".length), init?.method ?? "GET"]),
    ).toEqual([
      ["/v1/payments/restore", "POST"],
      ["/v1/payments/restore?cursor=page2", "POST"],
      ["/v1/entitlements/access", "GET"],
    ]);
  });

  it("loads the payment storefront and creates an authenticated checkout", async () => {
    const storefront = {
      provider: "paddle",
      environment: "sandbox",
      clientToken: "test_client_token",
      offers: [{ key: "indiebase.monthly", priceId: `pri_${"a".repeat(26)}` }],
    } as const;
    const checkout = { provider: "paddle", transactionId: `txn_${"b".repeat(26)}` } as const;
    const fetch = vi
      .fn<typeof globalThis.fetch>()
      .mockResolvedValueOnce(Response.json(storefront))
      .mockResolvedValueOnce(Response.json(checkout, { status: 201 }));
    const client = new IndiebaseClient({
      baseUrl: "https://app.example",
      fetch,
      apiKey: "ib_pk_public",
      sessionToken: "opaque-session",
    });

    await expect(client.payments.storefront()).resolves.toEqual(storefront);
    await expect(
      client.payments.createCheckout({ offerKey: "indiebase.monthly", idempotencyKey: "checkout-request-1" }),
    ).resolves.toEqual(checkout);

    expect(fetch.mock.calls[0]![0]).toBe("https://app.example/v1/payments/storefront");
    expect(fetch.mock.calls[1]![0]).toBe("https://app.example/v1/payments/checkouts");
    expect(fetch.mock.calls[1]![1]).toMatchObject({
      method: "POST",
      body: JSON.stringify({ offerKey: "indiebase.monthly", idempotencyKey: "checkout-request-1" }),
    });
    const headers = new Headers(fetch.mock.calls[1]![1]?.headers);
    expect(headers.get("X-Indiebase-Key")).toBe("ib_pk_public");
    expect(headers.get("Authorization")).toBe("Bearer opaque-session");
  });

  it("reports device context after authentication and supports opting out", async () => {
    vi.stubGlobal("navigator", {
      language: "zh-CN",
      maxTouchPoints: 0,
      userAgent: "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)",
    });
    const fetch = vi.fn<typeof globalThis.fetch>().mockImplementation(async (input) =>
      String(input).endsWith("/v1/auth/client-context")
        ? new Response(null, { status: 204 })
        : Response.json({
            sessionToken: "opaque-session",
            user: { id: "user-1", email: "dev@example.com", emailVerified: true },
          }),
    );
    const client = new IndiebaseClient({ baseUrl: "https://app.example", fetch, sessionTransport: "bearer" });

    await client.auth.login({ email: "dev@example.com", password: "long-enough-password" });
    await vi.waitFor(() => expect(fetch).toHaveBeenCalledTimes(2));

    const contextCall = fetch.mock.calls.find(([input]) => String(input).endsWith("/v1/auth/client-context"));
    expect(contextCall?.[1]).toMatchObject({
      method: "PUT",
      body: JSON.stringify({
        deviceType: "desktop",
        operatingSystem: "macos",
        sdk: "javascript",
        regionCode: "CN",
      }),
    });

    const optedOutFetch = vi.fn<typeof globalThis.fetch>().mockResolvedValue(
      Response.json({
        sessionToken: "opaque-session",
        user: { id: "user-1", email: "dev@example.com", emailVerified: true },
      }),
    );
    const optedOut = new IndiebaseClient({
      baseUrl: "https://app.example",
      fetch: optedOutFetch,
      sessionTransport: "bearer",
      collectClientContext: false,
    });
    await optedOut.auth.login({ email: "dev@example.com", password: "long-enough-password" });
    await Promise.resolve();
    expect(optedOutFetch).toHaveBeenCalledTimes(1);
  });
});

it("reads shared access and redeems through the current session", async () => {
  const fetch = vi
    .fn<typeof globalThis.fetch>()
    .mockResolvedValueOnce(Response.json({ entitlements: [], consumableBalances: [] }))
    .mockResolvedValueOnce(Response.json({ entitlementKey: "pro" }));
  const client = new IndiebaseClient({ baseUrl: "https://app.example", sessionToken: "member", fetch });
  await client.entitlements.access();
  await expect(client.entitlements.redeem("code")).resolves.toEqual({ entitlementKey: "pro" });
  const [url, init] = fetch.mock.calls[1]!;
  expect(url).toBe("https://app.example/v1/entitlements/redeem");
  expect(new Headers(init?.headers).get("Authorization")).toBe("Bearer member");
  expect(init?.body).toBe(JSON.stringify({ code: "code" }));
  expect(init?.redirect).toBe("manual");
});

it("keeps a newer bearer session when a previous logout finishes", async () => {
  const pending = Promise.withResolvers<Response>();
  const client = new IndiebaseClient({
    baseUrl: "https://app.example",
    sessionToken: "first",
    fetch: () => pending.promise,
  });
  const logout = client.auth.logout();
  client.auth.setSessionToken("second");
  pending.resolve(new Response(null, { status: 204 }));
  await logout;
  expect(client.auth.sessionToken).toBe("second");
});

it("sends browser login and logout in order even if the login fails", async () => {
  const pending = Promise.withResolvers<Response>();
  const fetch = vi
    .fn<typeof globalThis.fetch>()
    .mockReturnValueOnce(pending.promise)
    .mockResolvedValueOnce(new Response(null, { status: 204 }));
  const client = new IndiebaseClient({ baseUrl: "https://app.example", sessionTransport: "cookie", fetch });
  const login = client.auth.login({ email: "member@example.com", password: "password" }).catch(() => {});
  const logout = client.auth.logout();
  expect(fetch).toHaveBeenCalledTimes(1);
  pending.resolve(new Response(null, { status: 401 }));
  await Promise.all([login, logout]);
  expect(fetch.mock.calls[1]![0]).toBe("https://app.example/v1/auth/logout");
});
