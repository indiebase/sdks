import { ExtensionApi, type ExtensionJsonRequest } from "./extension";

function pluginPath(slug: string, path: string): string {
  if (!/^[a-z0-9](?:[a-z0-9-]{0,46}[a-z0-9])?$/.test(slug)) throw new TypeError("Invalid plugin slug");
  const suffix = path.startsWith("/") ? path : `/${path}`;
  if (suffix.includes("#")) throw new TypeError("Plugin path cannot contain a fragment");
  try {
    for (const segment of suffix.split("?", 1)[0]!.split("/")) {
      const decoded = decodeURIComponent(segment);
      if (decoded === "." || decoded === ".." || decoded.includes("/") || decoded.includes("\\"))
        throw new TypeError("Plugin path contains an unsafe segment");
    }
  } catch (cause) {
    if (cause instanceof TypeError && cause.message === "Plugin path contains an unsafe segment") throw cause;
    throw new TypeError("Plugin path contains invalid encoding");
  }
  return `/v1/plugins/${encodeURIComponent(slug)}${suffix}`;
}

export class PluginApi {
  constructor(
    private readonly extension: ExtensionApi,
    readonly slug: string,
  ) {
    if (!/^[a-z0-9](?:[a-z0-9-]{0,46}[a-z0-9])?$/.test(slug)) throw new TypeError("Invalid plugin slug");
  }

  json<T>(path: string, init?: ExtensionJsonRequest): Promise<T> {
    return this.extension.json<T>(pluginPath(this.slug, path), init);
  }

  fetch(path: string, init?: RequestInit): Promise<Response> {
    return this.extension.fetch(pluginPath(this.slug, path), init);
  }
}
