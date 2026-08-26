import type { HealthResponse } from "@indiebase/contracts";

import { AuthApi } from "./auth";
import { ExtensionApi } from "./extension";
import { IapApi } from "./iap";
import { PaymentsApi } from "./payments";
import { StorageApi } from "./storage";
import { SyncApi } from "./sync";
import { TeslaApi } from "./tesla";
import { IndiebaseError, RuntimeTransport, type RuntimeTransportOptions } from "./transport";

export type IndiebaseClientOptions = RuntimeTransportOptions;

export class IndiebaseClient {
  readonly auth: AuthApi;
  readonly extension: ExtensionApi;
  readonly iap: IapApi;
  readonly payments: PaymentsApi;
  readonly storage: StorageApi;
  readonly sync: SyncApi;
  readonly tesla: TeslaApi;
  readonly #transport: RuntimeTransport;

  constructor(options: IndiebaseClientOptions) {
    this.#transport = new RuntimeTransport(options);
    this.auth = new AuthApi(this.#transport);
    this.extension = new ExtensionApi(this.#transport);
    this.iap = new IapApi(this.#transport);
    this.payments = new PaymentsApi(this.#transport);
    this.storage = new StorageApi(this.#transport);
    this.sync = new SyncApi(this.#transport);
    this.tesla = new TeslaApi(this.#transport);
  }

  async health(): Promise<HealthResponse> {
    const response = await this.#transport.json<unknown>("/v1/health");
    if (!isHealthResponse(response)) {
      throw new IndiebaseError("Indiebase returned an invalid health response", "invalid_response", 200);
    }
    return response;
  }
}

function isHealthResponse(value: unknown): value is HealthResponse {
  if (typeof value !== "object" || value === null) return false;
  const response = value as Record<string, unknown>;
  return (
    response.status === "ok" &&
    response.service === "project" &&
    typeof response.provider === "string" &&
    response.provider.length > 0
  );
}
