import type { SyncExchangeRequest, SyncExchangeResponse } from "@indiebase/contracts";

import type { RuntimeTransport } from "./transport";

const collectionPattern = /^[a-z][a-z0-9_-]{0,62}$/u;
export const syncMaxMutationsPerExchange = 6;

export class SyncApi {
  constructor(private readonly transport: RuntimeTransport) {}

  exchange(collection: string, request: SyncExchangeRequest): Promise<SyncExchangeResponse> {
    if (!collectionPattern.test(collection)) throw new TypeError("Sync collection name is invalid");
    if (request.mutations.length > syncMaxMutationsPerExchange)
      throw new RangeError(`A sync exchange accepts at most ${syncMaxMutationsPerExchange} mutations`);
    return this.transport.json(`/v1/sync/${collection}`, { method: "POST", body: request });
  }
}
