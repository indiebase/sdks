import type {
  AppUserResponse,
  NativeAuthorizationResponse,
  NativeSessionRequest,
  NativeSessionResponse,
  TeslaRegion,
} from "@indiebase/contracts";

import type { RuntimeTransport } from "./transport";

export type { TeslaRegion } from "@indiebase/contracts";

export class TeslaApi {
  constructor(private readonly transport: RuntimeTransport) {}

  authorizationUrl(region?: TeslaRegion): string {
    const url = new URL(this.transport.url("/v1/auth/tesla/authorize"));
    if (region) url.searchParams.set("region", region);
    return url.toString();
  }

  async exchangeHandoff(code: string): Promise<AppUserResponse> {
    const result = await this.transport.json<AppUserResponse>("/v1/auth/tesla/session", {
      method: "POST",
      body: { code, sessionTransport: this.transport.sessionTransport },
    });
    if (result.sessionToken) this.transport.setSessionToken(result.sessionToken);
    return result;
  }

  nativeAuthorization(codeChallenge: string, region?: TeslaRegion): Promise<NativeAuthorizationResponse> {
    return this.transport.json("/v1/auth/tesla/native/authorize", {
      method: "POST",
      body: { codeChallenge, ...(region ? { region } : {}) },
    });
  }

  async exchangeNative(input: NativeSessionRequest): Promise<NativeSessionResponse> {
    const result = await this.transport.json<NativeSessionResponse>("/v1/auth/tesla/native/session", {
      method: "POST",
      body: input,
    });
    this.transport.setSessionToken(result.sessionToken);
    return result;
  }

  fleet(path: string, init?: RequestInit): Promise<Response> {
    if (!path.startsWith("/api/1/")) throw new TypeError("Tesla Fleet path must start with /api/1/");
    return this.transport.request(`/v1/auth/tesla/fleet${path}`, init);
  }
}
