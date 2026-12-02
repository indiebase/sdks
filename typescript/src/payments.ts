import type {
  PaymentRestoreResult,
  CreatePaymentCheckoutRequest,
  PaymentRestorePage,
  PaymentCheckout,
  PaymentStorefront,
} from "@indiebase/contracts";

import { EntitlementsApi } from "./entitlements";
import type { RuntimeTransport } from "./transport";

export class PaymentsApi {
  constructor(private readonly transport: RuntimeTransport) {}

  storefront(): Promise<PaymentStorefront> {
    return this.transport.json("/v1/payments/storefront");
  }

  async restorePurchases(): Promise<PaymentRestoreResult> {
    const generation = this.transport.sessionGeneration;
    let paymentProcessing = false;
    let cursor: string | null = null;
    do {
      const path: string = "/v1/payments/restore" + (cursor ? "?cursor=" + encodeURIComponent(cursor) : "");
      const page: PaymentRestorePage = await this.transport.json(path, { method: "POST" });
      if (generation !== this.transport.sessionGeneration)
        throw new Error("The purchase account changed during restore");
      if (
        page.nextCursor !== null &&
        (!page.nextCursor || typeof page.nextCursor !== "string" || page.nextCursor === cursor)
      )
        throw new Error("Invalid purchase restore cursor");
      if (typeof page.paymentProcessing !== "boolean") throw new Error("Invalid purchase restore response");
      paymentProcessing ||= page.paymentProcessing;
      cursor = page.nextCursor;
    } while (cursor !== null);
    const access = await new EntitlementsApi(this.transport).access();
    if (generation !== this.transport.sessionGeneration) throw new Error("The purchase account changed during restore");
    return { ...access, paymentProcessing };
  }

  openBillingPortal(checkoutId: string): Promise<{ url: string }> {
    return this.transport.json(`/v1/payments/checkouts/${encodeURIComponent(checkoutId)}/portal`, { method: "POST" });
  }

  createCheckout(input: CreatePaymentCheckoutRequest): Promise<PaymentCheckout> {
    return this.transport.json("/v1/payments/checkouts", { method: "POST", body: input });
  }
}
