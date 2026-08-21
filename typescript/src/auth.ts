import type {
  AcceptedResponse,
  AppUserResponse,
  EmailAuthLinkRequest,
  EmailPasswordRequest,
  MagicLinkSessionRequest,
  NativeAuthorizationRequest,
  NativeAuthorizationResponse,
  NativeSessionRequest,
  NativeSessionResponse,
  PasswordResetRequest,
  SocialAuthProvider,
  SocialAuthStatus,
  VerifyEmailRequest,
} from "@indiebase/contracts";

import type { RuntimeTransport } from "./transport";

export class AuthApi {
  constructor(private readonly transport: RuntimeTransport) {}

  get sessionToken(): string | undefined {
    return this.transport.sessionToken;
  }

  setSessionToken(token: string | undefined): void {
    this.transport.setSessionToken(token);
  }

  async register(credentials: EmailPasswordRequest): Promise<AppUserResponse> {
    return this.withSession(
      this.transport.json("/v1/auth/register", {
        method: "POST",
        body: { ...credentials, sessionTransport: this.transport.sessionTransport },
      }),
    );
  }

  async login(credentials: EmailPasswordRequest): Promise<AppUserResponse> {
    return this.withSession(
      this.transport.json("/v1/auth/login", {
        method: "POST",
        body: { ...credentials, sessionTransport: this.transport.sessionTransport },
      }),
    );
  }

  me(): Promise<AppUserResponse> {
    return this.transport.json("/v1/auth/me");
  }

  verifyEmail(input: VerifyEmailRequest): Promise<AppUserResponse> {
    return this.transport.json("/v1/auth/verify-email", { method: "POST", body: input });
  }

  requestMagicLink(input: EmailAuthLinkRequest): Promise<AcceptedResponse> {
    return this.transport.json("/v1/auth/magic-link/request", { method: "POST", body: input });
  }

  async exchangeMagicLink({ code }: MagicLinkSessionRequest): Promise<AppUserResponse> {
    return this.withSession(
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
    return this.withSession(
      this.transport.json("/v1/auth/password-reset/confirm", {
        method: "POST",
        body: { token, password, sessionTransport: this.transport.sessionTransport },
      }),
    );
  }

  authorizationUrl(provider: SocialAuthProvider): string {
    return this.transport.url(`/v1/auth/${provider}/authorize`);
  }

  status(provider: SocialAuthProvider): Promise<SocialAuthStatus> {
    return this.transport.json(`/v1/auth/${provider}/status`);
  }

  nativeAuthorization(
    provider: SocialAuthProvider,
    input: Pick<NativeAuthorizationRequest, "codeChallenge">,
  ): Promise<NativeAuthorizationResponse> {
    return this.transport.json(`/v1/auth/${provider}/native/authorize`, { method: "POST", body: input });
  }

  async exchangeNative(provider: SocialAuthProvider, input: NativeSessionRequest): Promise<NativeSessionResponse> {
    return this.withSession(
      this.transport.json(`/v1/auth/${provider}/native/session`, { method: "POST", body: input }),
    );
  }

  async exchangeHandoff(provider: SocialAuthProvider, code: string): Promise<AppUserResponse> {
    return this.withSession(
      this.transport.json(`/v1/auth/${provider}/session`, {
        method: "POST",
        body: { code, sessionTransport: this.transport.sessionTransport },
      }),
    );
  }

  async logout(): Promise<void> {
    await this.transport.request("/v1/auth/logout", { method: "POST" });
    this.transport.setSessionToken(undefined);
  }

  private async withSession<T extends AppUserResponse>(response: Promise<T>): Promise<T> {
    const result = await response;
    if (result.sessionToken) this.transport.setSessionToken(result.sessionToken);
    return result;
  }
}
