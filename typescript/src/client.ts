import type { HealthResponse } from "@indiebase/contracts";

import { AuthApi } from "./auth";
import { EntitlementsApi } from "./entitlements";
import { ExtensionApi } from "./extension";
import { IapApi } from "./iap";
import { PaymentsApi } from "./payments";
import { PluginApi } from "./plugin";
import { StorageApi } from "./storage";
import { SyncApi } from "./sync";
import { TeslaApi } from "./tesla";
import { IndiebaseError, RuntimeTransport, type RuntimeTransportOptions } from "./transport";

export type IndiebaseClientOptions = RuntimeTransportOptions;

export class IndiebaseClient {
  readonly auth: AuthApi;
  readonly extension: ExtensionApi;
  readonly entitlements: EntitlementsApi;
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
    this.entitlements = new EntitlementsApi(this.#transport);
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

  plugin(slug: string): PluginApi {
    return new PluginApi(this.extension, slug);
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
