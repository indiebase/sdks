export type ClientPlatform = "ios" | "android" | "web";

export interface ClientApplication {
  id: string;
  name: string;
  platform: ClientPlatform;
  bundleIdentifier: string | null;
  appleAppId: number | null;
  packageName: string | null;
  origins: string[];
  iapMappingCount: number;
  createdAt: number;
  updatedAt: number;
}

export interface ProjectEntitlement {
  trialDurationMinutes?: number | null;
  id: string;
  key: string;
  name: string;
  description: string;
  createdAt: number;
  updatedAt: number;
}

export interface ProjectProduct {
  id: string;
  key: string;
  name: string;
  type: "subscription" | "non_consumable" | "consumable";
  entitlementId: string | null;
  entitlementKey: string | null;
  credits: number | null;
  refundPolicy: "reject_overdraw" | "allow_negative";
  stores: Array<{
    id: string;
    store: "apple" | "google";
    storeProductId: string;
    applicationId: string;
    applicationName: string;
  }>;
  createdAt: number;
  updatedAt: number;
}

export interface ProjectCatalog {
  applications: ClientApplication[];
  entitlements: ProjectEntitlement[];
  products: ProjectProduct[];
}
