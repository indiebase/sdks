import type { AccountAccess, LicenseKeyRedemption } from "@indiebase/contracts";

import type { RuntimeTransport } from "./transport";

export class EntitlementsApi {
  constructor(private readonly transport: RuntimeTransport) {}

  access(): Promise<AccountAccess> {
    return this.transport.json("/v1/entitlements/access");
  }

  redeem(code: string): Promise<LicenseKeyRedemption> {
    return this.transport.json("/v1/entitlements/redeem", { method: "POST", body: { code } });
  }
}
