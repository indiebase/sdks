import type { PaddleClientConfig } from "@indiebase/contracts";

import type { RuntimeTransport } from "./transport";

export class PaddlePaymentsApi {
  constructor(private readonly transport: RuntimeTransport) {}

  config(): Promise<PaddleClientConfig> {
    return this.transport.json("/v1/payments/paddle/config");
  }
}

export class PaymentsApi {
  readonly paddle: PaddlePaymentsApi;

  constructor(transport: RuntimeTransport) {
    this.paddle = new PaddlePaymentsApi(transport);
  }
}
