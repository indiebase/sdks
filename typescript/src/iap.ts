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
  #account?: { generation: number; value: IapAccount };

  constructor(private readonly transport: RuntimeTransport) {}

  async account(): Promise<IapAccount> {
    const { sessionGeneration, sessionToken, sessionTransport } = this.transport;
    const cacheable = sessionTransport === "bearer" && Boolean(sessionToken);
    if (cacheable && this.#account?.generation === sessionGeneration) return { ...this.#account.value };
    const account = await this.transport.json<IapAccount>("/v1/iap/account");
    if (this.transport.sessionGeneration !== sessionGeneration)
      throw new Error("The purchase account changed during the request");
    if (cacheable) this.#account = { generation: sessionGeneration, value: { ...account } };
    return account;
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
