import type { IapAccount, IapVerificationResult } from "@indiebase/contracts";

import type { RuntimeTransport } from "./transport";

export interface GooglePurchase {
  applicationId: string;
  storeProductId: string;
  purchaseToken: string;
}

export interface MockPurchase {
  productKey: string;
  transactionId?: string;
  originalTransactionId?: string;
  status?: string;
  expiresAt?: number | null;
  quantity?: number;
}

export class IapApi {
  constructor(private readonly transport: RuntimeTransport) {}

  account(): Promise<IapAccount> {
    return this.transport.json("/v1/iap/account");
  }

  verifyApple(transactionId: string, signedAppTransaction?: string): Promise<IapVerificationResult> {
    return this.transport.json("/v1/iap/purchases/apple", {
      method: "POST",
      body: { transactionId, ...(signedAppTransaction === undefined ? {} : { signedAppTransaction }) },
    });
  }

  verifyGoogle(input: GooglePurchase): Promise<IapVerificationResult> {
    return this.transport.json("/v1/iap/purchases/google", { method: "POST", body: input });
  }

  consume(
    productKey: string,
    amount: number,
    idempotencyKey: string,
  ): Promise<{ productKey: string; balance: number }> {
    return this.transport.json(`/v1/iap/consumables/${encodeURIComponent(productKey)}/consume`, {
      method: "POST",
      body: { amount, idempotencyKey },
    });
  }

  verifyMock(input: MockPurchase): Promise<IapVerificationResult> {
    return this.transport.json("/v1/iap/purchases/mock", { method: "POST", body: input });
  }
}
