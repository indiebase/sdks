import type { RuntimeTransport } from "./transport";

export type ExtensionJsonRequest = Omit<RequestInit, "body"> & { body?: unknown };

export class ExtensionApi {
  constructor(private readonly transport: RuntimeTransport) {}

  json<T>(path: string, init?: ExtensionJsonRequest): Promise<T> {
    return this.transport.json(path, init);
  }

  fetch(path: string, init?: RequestInit): Promise<Response> {
    return this.transport.request(path, init);
  }
}
