export type ServiceName = "project" | "control";

export interface HealthResponse {
  provider: string;
  service: ServiceName;
  status: "ok";
  projectId?: string;
  runtimeVersion?: string;
  runtimeApiVersion?: number;
  runtimeOwner?: RuntimeOwner;
  artifactDigest?: string;
}

export interface ApiError {
  error: {
    code: string;
    message: string;
  };
}

export const pluginAuthModes = [
  "public",
  "client_api_key",
  "project_session",
  "project_admin",
  "signed_webhook",
  "plugin_publish",
] as const;

export type PluginAuthMode = (typeof pluginAuthModes)[number];
export type PluginCapability = "d1" | "r2";
export type PluginInstallationStatus =
  | "provisioning"
  | "migrating"
  | "deploying"
  | "probing"
  | "active"
  | "disabled"
  | "failed"
  | "uninstalling"
  | "retained"
  | "purging";

export interface PluginRouteManifest {
  path: string;
  auth: PluginAuthMode;
  methods?: Array<"GET" | "HEAD" | "POST" | "PUT" | "PATCH" | "DELETE">;
}

export interface PluginConfigurationField {
  key: string;
  label: string;
  description?: string;
  kind: "text" | "url" | "number" | "boolean" | "secret" | "select";
  required?: boolean;
  defaultValue?: JsonPrimitive;
  options?: Array<{ label: string; value: string }>;
}

export interface PluginUiPageManifest {
  id: string;
  title: string;
  description?: string;
}

export interface PluginUiManifest {
  mode: "declarative" | "sandbox";
  pages: PluginUiPageManifest[];
}

export interface PluginManifest {
  schemaVersion: 1;
  slug: string;
  name: string;
  description: string;
  version: string;
  runtimeApiVersion: 1;
  capabilities: PluginCapability[];
  routes: PluginRouteManifest[];
  configuration: { fields: PluginConfigurationField[] };
  ui: PluginUiManifest;
}

export interface PluginUiContext {
  pageId: string;
  locale: string;
  canWrite: boolean;
}

export interface PluginUiRequest {
  method: "GET" | "HEAD" | "POST" | "PUT" | "PATCH" | "DELETE";
  path: string;
  headers?: Record<string, string>;
  body?: string;
}

export type PluginUiClientMessage =
  | { type: "indiebase:ready"; channel: string }
  | { type: "indiebase:request"; channel: string; id: string; request: PluginUiRequest }
  | { type: "indiebase:navigate"; channel: string; pageId: string }
  | { type: "indiebase:resize"; channel: string; height: number };

export type PluginUiHostMessage =
  | { type: "indiebase:bootstrap" }
  | { type: "indiebase:init"; channel: string; context: PluginUiContext }
  | {
      type: "indiebase:response";
      channel: string;
      id: string;
      response:
        | { ok: true; status: number; headers: Record<string, string>; body: string }
        | { ok: false; error: { message: string } };
    };

export interface PluginCatalogEntry {
  manifest: PluginManifest;
  installedVersion: string | null;
  installationStatus: PluginInstallationStatus | null;
}

export interface PluginInstallation {
  id: string;
  projectId: string;
  slug: string;
  version: string;
  status: PluginInstallationStatus;
  enabled: boolean;
  configuration: Record<string, JsonPrimitive>;
  error: string | null;
  createdAt: number;
  updatedAt: number;
}

export interface PluginMetricBlock {
  kind: "metric";
  id: string;
  title: string;
  value: number;
  format?: ProjectReportNumberFormat;
  description?: string;
}

export interface PluginNoticeBlock {
  kind: "notice";
  id: string;
  title: string;
  message: string;
  tone?: "info" | "success" | "warning" | "danger";
}

export interface PluginBreakdownBlock {
  kind: "breakdown";
  id: string;
  title: string;
  items: Array<{ label: string; value: number }>;
  format?: ProjectReportNumberFormat;
}

export interface PluginTrendBlock {
  kind: "trend";
  id: string;
  title: string;
  points: Array<{ at: string; value: number }>;
  format?: ProjectReportNumberFormat;
}

export interface PluginTableBlock {
  kind: "table";
  id: string;
  title: string;
  columns: Array<{ key: string; title: string; format?: ProjectReportCellFormat }>;
  rows: Array<Record<string, ProjectReportScalar>>;
}

export interface PluginActionBlock {
  kind: "actions";
  id: string;
  title: string;
  actions: Array<{
    id: string;
    label: string;
    description?: string;
    tone?: "default" | "danger";
    confirmation?: string;
    fields?: PluginConfigurationField[];
  }>;
}

export type PluginDashboardBlock =
  | PluginMetricBlock
  | PluginNoticeBlock
  | PluginBreakdownBlock
  | PluginTrendBlock
  | PluginTableBlock
  | PluginActionBlock;

export interface PluginDashboardDocument {
  pageId: string;
  title: string;
  description?: string;
  blocks: PluginDashboardBlock[];
}

export type RuntimeOwner = "indiebase" | "project";

export interface RuntimeMigration {
  name: string;
  sql: string;
  checksum: string;
}

export interface RuntimeArtifactSubmission {
  runtimeVersion: string;
  runtimeApiVersion: number;
  artifactDigest: string;
  workerModule: string;
  coreMigrations: RuntimeMigration[];
  appMigrations: RuntimeMigration[];
  sourceRevision: string | null;
}

export interface AppUser {
  id: string;
  email: string | null;
  emailVerified: boolean;
}

export interface ProjectUserAdmin extends AppUser {
  status: "active" | "disabled" | "deleted";
  // Older deployed Runtimes return users without authentication sources.
  identityProviders?: ProjectUserIdentityProvider[];
  identityCount: number;
  activeSessionCount: number;
  createdAt: number;
  updatedAt: number;
}

export type ProjectUserIdentityProvider = AuthProvider | "email";

export interface ProjectUserPage {
  users: ProjectUserAdmin[];
  pagination: { page: number; pageSize: number; total: number; totalPages: number };
}

export type ClientDeviceType = "desktop" | "mobile" | "tablet" | "other";
export type ClientOperatingSystem = "android" | "chromeos" | "ios" | "linux" | "macos" | "windows" | "other";
export type ClientSdk = "flutter" | "javascript";

export interface ClientContextInput {
  deviceType: ClientDeviceType;
  operatingSystem: ClientOperatingSystem;
  sdk: ClientSdk;
  regionCode?: string;
}

export type ProjectReportNumberFormat =
  | { style: "integer" }
  | { style: "decimal"; maximumFractionDigits?: number }
  | { style: "percent" }
  | { style: "currency"; currency: string }
  | { style: "duration"; unit: "seconds" | "minutes" | "hours" }
  | { style: "bytes" };

export type ProjectReportCellFormat =
  | ProjectReportNumberFormat
  | { style: "text" }
  | { style: "boolean" }
  | { style: "date" }
  | { style: "datetime" };

export type ProjectReportOptionValue = string | number | boolean;

export interface ProjectReportFilterOption {
  label: string;
  value: ProjectReportOptionValue;
}

interface ProjectReportFilterBase {
  label: string;
  description?: string;
  required?: boolean;
}

export type ProjectReportFilter =
  | (ProjectReportFilterBase & { kind: "text"; defaultValue?: string })
  | (ProjectReportFilterBase & { kind: "number"; defaultValue?: number; min?: number; max?: number })
  | (ProjectReportFilterBase & { kind: "boolean"; defaultValue?: boolean })
  | (ProjectReportFilterBase & {
      kind: "select";
      defaultValue?: ProjectReportOptionValue;
      options: ProjectReportFilterOption[];
    })
  | (ProjectReportFilterBase & {
      kind: "multiSelect";
      defaultValue?: ProjectReportOptionValue[];
      options: ProjectReportFilterOption[];
    })
  | (ProjectReportFilterBase & {
      kind: "dateRange";
      defaultValue?: { from?: string; to?: string };
    });

export interface ProjectReportTableColumn {
  title: string;
  format: ProjectReportCellFormat;
}

interface ProjectReportMetadataBase {
  id: string;
  title: string;
  description?: string;
  filters: Record<string, ProjectReportFilter>;
}

export type ProjectReportMetadata =
  | (ProjectReportMetadataBase & { kind: "metric"; format: ProjectReportNumberFormat })
  | (ProjectReportMetadataBase & { kind: "breakdown"; format: ProjectReportNumberFormat })
  | (ProjectReportMetadataBase & { kind: "map"; format: ProjectReportNumberFormat })
  | (ProjectReportMetadataBase & { kind: "trend"; format: ProjectReportNumberFormat })
  | (ProjectReportMetadataBase & { kind: "table"; columns: Record<string, ProjectReportTableColumn> });

export interface ProjectReportCatalog {
  reports: ProjectReportMetadata[];
}

export type ProjectReportFilterValue =
  | string
  | number
  | boolean
  | ProjectReportOptionValue[]
  | { from?: string; to?: string };

export interface ProjectReportRunRequest {
  filters?: Record<string, unknown>;
}

export type ProjectReportScalar = string | number | boolean | null;

export type ProjectReportResult =
  | { kind: "metric"; value: number }
  | { kind: "breakdown"; items: { label: string; value: number }[] }
  | { kind: "map"; regions: { code: string; value: number }[] }
  | { kind: "trend"; points: { at: string; value: number }[] }
  | { kind: "table"; rows: Record<string, ProjectReportScalar>[] };

export interface ListPagination {
  page: number;
  pageSize: number;
  total: number;
  totalPages: number;
}

export interface ProjectActivity {
  id: string;
  action: string;
  metadata: Record<string, unknown>;
  actorEmail: string | null;
  createdAt: number;
}

export interface ProjectActivityPage {
  activity: ProjectActivity[];
  pagination: ListPagination;
}

export interface IapTransactionPage {
  transactions: Record<string, unknown>[];
  pagination: ListPagination;
}

export interface EntitlementGrantPage {
  grants: Record<string, unknown>[];
  balances: Record<string, unknown>[];
  grantsPagination: ListPagination;
  balancesPagination: ListPagination;
}

export interface EmailDeliveryPage {
  deliveries: Record<string, unknown>[];
  pagination: ListPagination;
}

export interface AppUserResponse {
  user: AppUser;
  sessionToken?: string;
  providerAccessToken?: string;
  providerRefreshToken?: string;
  emailVerification?: {
    deliveryId: string;
    status: "queued" | "failed" | "skipped";
  };
}

export interface EmailPasswordRequest {
  email: string;
  password: string;
}

export interface VerifyEmailRequest {
  code: string;
}

export interface EmailAuthLinkRequest {
  email: string;
}

export interface MagicLinkSessionRequest {
  code: string;
}

export interface PasswordResetRequest {
  token: string;
  password: string;
}

export interface AcceptedResponse {
  accepted: true;
}

export type SessionTransport = "cookie" | "bearer";

export type SocialAuthProvider = "apple" | "github" | "google" | "x";

export const teslaRegions = ["north_america", "europe", "china"] as const;
export type TeslaRegion = (typeof teslaRegions)[number];
export type AuthProvider = SocialAuthProvider | "tesla";

export interface AuthorizationUrlOptions {
  region?: TeslaRegion;
}

export interface AuthorizationCodeExchangeRequest {
  code: string;
  codeVerifier: string;
  nonce?: string;
  region?: TeslaRegion;
}

export interface AuthorizationCodeExchangeResponse extends AppUserResponse {
  sessionToken: string;
}

export interface ProviderTokenRefreshResponse {
  refreshed: true;
  providerAccessToken?: string;
  providerRefreshToken?: string;
}

export interface AuthStatus {
  provider: AuthProvider;
  enabled: boolean;
  configured: boolean;
  callbackUrl: string;
  authenticated: boolean;
  regions?: TeslaRegion[];
  scopesByRegion?: Partial<Record<TeslaRegion, string[]>>;
}

export interface IapAccount {
  appleAppAccountToken: string;
  googleObfuscatedAccountId: string;
}

export interface Membership {
  entitlementKey: string;
  source: string;
  active: boolean;
  expiresAt: number | null;
  status: string;
  billingStatus: string | null;
  autoRenews: boolean | null;
  managementUrl: string | null;
  paddleCheckoutId: string | null;
}

export interface AccountMemberships {
  memberships: Membership[];
  availableTrials: Array<{ entitlementKey: string; durationMinutes: number }>;
}

export interface AccountAccess {
  entitlements: Array<{
    key: string;
    source: string;
    sourceReference: string | null;
    expiresAt: number | null;
    grantedAt: number;
    updatedAt: number;
  }>;
  consumableBalances: Array<{ productKey: string; balance: number; updatedAt: number }>;
}

export interface IapVerificationResult {
  verified: true;
  transactionId: string;
  granted: boolean;
}

export type LicenseKeyDuration = "month" | "year" | "days" | "permanent";
export const maxLicenseKeyDurationDays = 36_500;
export const maxLicenseKeyBatchSize = 100;

export interface LicenseKey {
  id: string;
  prefix: string;
  canCopy?: boolean;
  entitlementKey: string;
  createdAt: number;
  redeemedAt: number | null;
  redeemedBy: string | null;
  redeemedByEmail: string | null;
  revokedAt: number | null;
  duration: LicenseKeyDuration;
  durationDays: number | null;
  entitlementExpiresAt: number | null;
}

export interface LicenseKeyPage {
  keys: LicenseKey[];
  pagination: ListPagination;
}

export interface LicenseKeyRedemption {
  entitlementKey: string;
}

export interface PaymentOffer {
  key: string;
  priceId: string;
  entitlementKey?: string;
}

export interface PaymentStorefront {
  provider: "paddle";
  environment: "sandbox" | "production";
  clientToken: string;
  offers: PaymentOffer[];
}

export interface CreatePaymentCheckoutRequest {
  offerKey: string;
  idempotencyKey: string;
}

export interface PaymentRestoreResult extends AccountAccess {
  paymentProcessing: boolean;
}

export interface PaymentRestorePage {
  paymentProcessing: boolean;
  nextCursor: string | null;
}

export interface PaymentCheckout {
  provider: "paddle";
  transactionId: string;
  checkoutUrl?: string;
}

export type JsonPrimitive = string | number | boolean | null;
export type JsonValue = JsonPrimitive | JsonObject | JsonValue[];
export interface JsonObject {
  [key: string]: JsonValue;
}

export type SyncMutationOperation = "put" | "delete";
export type SyncMutationStatus = "applied" | "duplicate" | "conflict" | "rejected";

export interface SyncMutation {
  mutationId: string;
  recordId: string;
  operation: SyncMutationOperation;
  baseRevision: number;
  payload?: JsonObject;
}

export interface SyncChange {
  recordId: string;
  revision: number;
  deleted: boolean;
  updatedAt: number;
  payload?: JsonObject;
}

export interface AdminSyncRecord extends SyncChange {
  userId: string;
  userEmail: string | null;
  collection: string;
}

export interface AdminSyncRecordPage {
  records: AdminSyncRecord[];
  nextCursor: string | null;
}

export interface SyncMutationResult {
  mutationId: string;
  status: SyncMutationStatus;
  record?: SyncChange;
  error?: {
    code: string;
    message: string;
  };
}

export interface SyncExchangeRequest {
  cursor: string | null;
  mutations: SyncMutation[];
  limit?: number;
}

export interface SyncExchangeResponse {
  mutationResults: SyncMutationResult[];
  changes: SyncChange[];
  nextCursor: string;
  hasMore: boolean;
  idempotencyWindowSeconds: number;
}

export interface SyncCollectionQuota {
  maxPayloadBytes: number;
  maxRecordsPerUser: number;
  maxUniqueRecordsPerUser: number;
  maxStorageBytesPerUser: number;
}

export interface SyncCollectionDefinition {
  name: string;
  version: number;
  enabled: boolean;
  deleting: boolean;
  quota: SyncCollectionQuota;
  activeRecords: number;
  tombstones: number;
  payloadBytes: number;
  users: number;
  createdAt: number;
  updatedAt: number;
}

export interface SyncCollectionsResponse {
  collections: SyncCollectionDefinition[];
}

export interface DeleteSyncCollectionResponse {
  collection: string;
  started: boolean;
  completed: boolean;
  completedNow: boolean;
  deletedRecords: number;
  hasMore: boolean;
  retryAfterSeconds?: number;
}

export interface SyncUserDeleteResponse {
  deleted: number;
  hasMore: boolean;
}

export interface UpsertSyncCollectionRequest {
  version?: number;
  enabled: boolean;
  quota?: Partial<SyncCollectionQuota>;
}
export interface DeletedProjectSummary {
  id: string;
  slug: string;
  name: string;
  deletedAt: number;
  localResources: boolean;
  purging: boolean;
  purgeError: string | null;
}

export interface PurgeProjectResponse {
  completed: boolean;
}

export type {
  ClientApplication,
  ClientPlatform,
  ProjectCatalog,
  ProjectEntitlement,
  ProjectProduct,
} from "./project-catalog";
