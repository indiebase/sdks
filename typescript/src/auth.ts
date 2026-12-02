import type {
  AcceptedResponse,
  AppUserResponse,
  AuthProvider,
  AuthStatus,
  AuthorizationCodeExchangeRequest,
  AuthorizationCodeExchangeResponse,
  AuthorizationUrlOptions,
  EmailAuthLinkRequest,
  EmailPasswordRequest,
  MagicLinkSessionRequest,
  PasswordResetRequest,
  ProviderTokenRefreshResponse,
  VerifyEmailRequest,
} from "@indiebase/contracts";

import type { RuntimeTransport } from "./transport";

export class AuthApi {
  private sessionRevision = 0;
  private cookieSessionWrite: Promise<void> | undefined;

  constructor(private readonly transport: RuntimeTransport) {}

  get sessionToken(): string | undefined {
    return this.transport.sessionToken;
  }

  setSessionToken(token: string | undefined): void {
    this.sessionRevision++;
    this.transport.setSessionToken(token);
  }

  async register(credentials: EmailPasswordRequest): Promise<AppUserResponse> {
    return this.withSession(() =>
      this.transport.json("/v1/auth/register", {
        method: "POST",
        body: { ...credentials, sessionTransport: this.transport.sessionTransport },
      }),
    );
  }

  async login(credentials: EmailPasswordRequest): Promise<AppUserResponse> {
    return this.withSession(() =>
      this.transport.json("/v1/auth/login", {
        method: "POST",
        body: { ...credentials, sessionTransport: this.transport.sessionTransport },
      }),
    );
  }

  async me(): Promise<AppUserResponse> {
    const result = await this.transport.json<AppUserResponse>("/v1/auth/me");
    this.transport.recordClientContext();
    return result;
  }

  verifyEmail(input: VerifyEmailRequest): Promise<AppUserResponse> {
    return this.transport.json("/v1/auth/verify-email", { method: "POST", body: input });
  }

  resendVerificationEmail(): Promise<AppUserResponse> {
    return this.transport.json("/v1/auth/verify-email/resend", { method: "POST" });
  }

  requestMagicLink(input: EmailAuthLinkRequest): Promise<AcceptedResponse> {
    return this.transport.json("/v1/auth/magic-link/request", { method: "POST", body: input });
  }

  async exchangeMagicLink({ code }: MagicLinkSessionRequest): Promise<AppUserResponse> {
    return this.withSession(() =>
      this.transport.json("/v1/auth/magic-link/session", {
        method: "POST",
        body: { code, sessionTransport: this.transport.sessionTransport },
      }),
    );
  }

  requestPasswordReset(input: EmailAuthLinkRequest): Promise<AcceptedResponse> {
    return this.transport.json("/v1/auth/password-reset/request", { method: "POST", body: input });
  }

  async confirmPasswordReset({ token, password }: PasswordResetRequest): Promise<AppUserResponse> {
    return this.withSession(() =>
      this.transport.json("/v1/auth/password-reset/confirm", {
        method: "POST",
        body: { token, password, sessionTransport: this.transport.sessionTransport },
      }),
    );
  }

  authorizationUrl(provider: AuthProvider, options: AuthorizationUrlOptions = {}): string {
    const url = new URL(this.transport.url(`/v1/auth/${provider}/authorize`));
    if (provider === "tesla" && options.region) url.searchParams.set("region", options.region);
    return url.toString();
  }

  status(provider: AuthProvider): Promise<AuthStatus> {
    return this.transport.json(`/v1/auth/${provider}/status`);
  }

  async exchangeAuthorizationCode(
    provider: AuthProvider,
    input: AuthorizationCodeExchangeRequest,
  ): Promise<AuthorizationCodeExchangeResponse> {
    return this.withSession(() =>
      this.transport.json(`/v1/auth/${provider}/native/session`, { method: "POST", body: input }),
    );
  }

  async exchangeHandoff(provider: AuthProvider, code: string): Promise<AppUserResponse> {
    return this.withSession(() =>
      this.transport.json(`/v1/auth/${provider}/session`, {
        method: "POST",
        body: { code, sessionTransport: this.transport.sessionTransport },
      }),
    );
  }

  async logout(): Promise<void> {
    await this.sessionWrite(
      () => this.transport.request("/v1/auth/logout", { method: "POST" }),
      () => this.transport.setSessionToken(undefined),
    );
  }

  refreshProviderTokens(provider: AuthProvider): Promise<ProviderTokenRefreshResponse> {
    return this.transport.json(`/v1/auth/${provider}/refresh`, { method: "POST" });
  }

  private withSession<T extends AppUserResponse>(request: () => Promise<T>): Promise<T> {
    return this.sessionWrite(request, (result) => {
      if (result.sessionToken || this.transport.sessionTransport === "cookie")
        this.transport.setSessionToken(result.sessionToken);
      this.transport.recordClientContext();
    });
  }

  private sessionWrite<T>(request: () => Promise<T>, apply: (value: T) => void): Promise<T> {
    const revision = ++this.sessionRevision;
    // Browsers apply Set-Cookie before fetch resolves, so cookie writes must reach the server in order.
    const response = this.cookieSessionWrite ? this.cookieSessionWrite.then(request) : request();
    const result = response.then((value) => {
      if (revision === this.sessionRevision) apply(value);
      return value;
    });
    if (this.transport.sessionTransport === "cookie") {
      const pending = result.then(
        () => {},
        () => {},
      );
      this.cookieSessionWrite = pending;
      void pending.then(() => {
        if (this.cookieSessionWrite === pending) this.cookieSessionWrite = undefined;
      });
    }
    return result;
  }
}
