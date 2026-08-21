import type { RuntimeTransport } from "./transport";

export class TeslaApi {
  constructor(private readonly transport: RuntimeTransport) {}

  fleet(path: string, init?: RequestInit): Promise<Response> {
    if (!path.startsWith("/api/1/")) throw new TypeError("Tesla Fleet path must start with /api/1/");
    return this.transport.request(`/v1/auth/tesla/fleet${path}`, init);
  }
}
