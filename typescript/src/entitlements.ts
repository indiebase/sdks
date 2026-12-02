import type { AccountAccess, AccountMemberships, LicenseKeyRedemption } from "@indiebase/contracts";

import type { RuntimeTransport } from "./transport";

export class EntitlementsApi {
  constructor(private readonly transport: RuntimeTransport) {}

  access(): Promise<AccountAccess> {
    return this.transport.json("/v1/entitlements/access");
  }

  memberships(): Promise<AccountMemberships> {
    return this.transport.json("/v1/entitlements/memberships");
  }

  startTrial(key: string): Promise<{ expiresAt: number }> {
    return this.transport.json(`/v1/entitlements/${encodeURIComponent(key)}/trial`, { method: "POST" });
  }

  redeem(code: string): Promise<LicenseKeyRedemption> {
    return this.transport.json("/v1/entitlements/redeem", { method: "POST", body: { code } });
  }
}
