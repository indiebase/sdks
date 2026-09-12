import type { CreatePaymentCheckoutRequest, PaymentCheckout, PaymentStorefront } from "@indiebase/contracts";

import type { RuntimeTransport } from "./transport";

export class PaymentsApi {
  constructor(private readonly transport: RuntimeTransport) {}

  storefront(): Promise<PaymentStorefront> {
    return this.transport.json("/v1/payments/storefront");
  }

  createCheckout(input: CreatePaymentCheckoutRequest): Promise<PaymentCheckout> {
    return this.transport.json("/v1/payments/checkouts", { method: "POST", body: input });
  }
}
