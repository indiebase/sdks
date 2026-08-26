import type { ApiError, SessionTransport } from "@indiebase/contracts";

export interface RuntimeTransportOptions {
  baseUrl: string;
  apiKey?: string;
  fetch?: typeof fetch;
  sessionToken?: string;
  sessionTransport?: SessionTransport;
}

export class IndiebaseError extends Error {
  readonly code: string;
  readonly status: number;
  readonly retryAfterSeconds: number | undefined;

  constructor(message: string, code: string, status: number, retryAfterSeconds?: number) {
    super(message);
    this.name = "IndiebaseError";
    this.code = code;
    this.status = status;
    this.retryAfterSeconds = retryAfterSeconds;
  }
}

export class RuntimeTransport {
  readonly sessionTransport: SessionTransport;
  readonly #baseUrl: string;
  readonly #apiKey: string | undefined;
  readonly #fetch: typeof fetch;
  #sessionToken: string | undefined;

  constructor({
    baseUrl,
    apiKey,
    fetch: fetchImplementation = globalThis.fetch,
    sessionToken,
    sessionTransport,
  }: RuntimeTransportOptions) {
    this.#baseUrl = normalizeBaseUrl(baseUrl);
    this.#apiKey = apiKey;
    this.#fetch = fetchImplementation;
    this.#sessionToken = sessionToken;
    this.sessionTransport = sessionTransport ?? (sessionToken ? "bearer" : "cookie");
  }

  get sessionToken(): string | undefined {
    return this.#sessionToken;
  }

  setSessionToken(token: string | undefined): void {
    this.#sessionToken = token;
  }

  url(path: string): string {
    if (!path.startsWith("/")) throw new TypeError("Indiebase request paths must start with /");
    return `${this.#baseUrl}${path}`;
  }

  async json<T>(path: string, init: Omit<RequestInit, "body"> & { body?: unknown } = {}): Promise<T> {
    const { body, ...requestInit } = init;
    const headers = new Headers(requestInit.headers);
    const request: RequestInit = { ...requestInit, headers };
    if (body !== undefined) {
      headers.set("Content-Type", "application/json");
      request.body = JSON.stringify(body);
    }
    const response = await this.request(path, request);
    return this.parseJson(response);
  }

  async parseJson<T>(response: Response): Promise<T> {
    try {
      return (await response.json()) as T;
    } catch {
      throw new IndiebaseError("Indiebase returned an invalid JSON response", "invalid_response", response.status);
    }
  }

  async request(path: string, init: RequestInit = {}): Promise<Response> {
    const headers = new Headers(init.headers);
    if (this.#sessionToken) headers.set("Authorization", `Bearer ${this.#sessionToken}`);
    if (this.#apiKey) headers.set("X-Indiebase-Key", this.#apiKey);

    const response = await this.#fetch(this.url(path), {
      ...init,
      credentials: "include",
      headers,
    });
    if (!response.ok) throw await toIndiebaseError(response);
    return response;
  }
}

function normalizeBaseUrl(value: string): string {
  const url = new URL(value);
  if (url.protocol !== "http:" && url.protocol !== "https:") {
    throw new TypeError("Indiebase baseUrl must use http or https");
  }
  return url.toString().replace(/\/+$/, "");
}

async function toIndiebaseError(response: Response): Promise<IndiebaseError> {
  const value: unknown = await response.json().catch(() => null);
  const error = isApiError(value) ? value.error : undefined;
  return new IndiebaseError(
    error?.message ?? `Indiebase request failed with status ${response.status}`,
    error?.code ?? "request_failed",
    response.status,
    parseRetryAfterSeconds(response.headers.get("Retry-After")),
  );
}

function parseRetryAfterSeconds(value: string | null): number | undefined {
  if (value === null || !/^\d+$/u.test(value)) return undefined;
  const seconds = Number(value);
  return Number.isSafeInteger(seconds) ? seconds : undefined;
}

function isApiError(value: unknown): value is ApiError {
  if (typeof value !== "object" || value === null || !("error" in value)) return false;
  const error = value.error;
  return (
    typeof error === "object" &&
    error !== null &&
    "code" in error &&
    typeof error.code === "string" &&
    "message" in error &&
    typeof error.message === "string"
  );
}
