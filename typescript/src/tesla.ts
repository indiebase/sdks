import type { AppUserResponse } from "@indiebase/contracts";

import type { RuntimeTransport } from "./transport";

export class TeslaApi {
  constructor(private readonly transport: RuntimeTransport) {}

  authorizationUrl(): string {
    return this.transport.url("/v1/auth/tesla/authorize");
  }

  async exchangeHandoff(code: string): Promise<AppUserResponse> {
    const result = await this.transport.json<AppUserResponse>("/v1/auth/tesla/session", {
      method: "POST",
      body: { code, sessionTransport: this.transport.sessionTransport },
    });
    if (result.sessionToken) this.transport.setSessionToken(result.sessionToken);
    return result;
  }

  fleet(path: string, init?: RequestInit): Promise<Response> {
    if (!path.startsWith("/api/1/")) throw new TypeError("Tesla Fleet path must start with /api/1/");
    return this.transport.request(`/v1/auth/tesla/fleet${path}`, init);
  }
}
