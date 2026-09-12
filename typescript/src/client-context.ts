import type { ClientContextInput, ClientDeviceType, ClientOperatingSystem } from "@indiebase/contracts";

export type JavaScriptClientContext = Omit<ClientContextInput, "sdk">;

export function detectClientContext(context?: JavaScriptClientContext): ClientContextInput | null {
  if (context) return { ...context, sdk: "javascript" };
  if (typeof navigator === "undefined") return null;
  const userAgent = typeof navigator.userAgent === "string" ? navigator.userAgent.toLowerCase() : "";
  const touchPoints = Number.isFinite(navigator.maxTouchPoints) ? navigator.maxTouchPoints : 0;
  const language = typeof navigator.language === "string" ? navigator.language : "";
  const reactNative = isReactNativeRuntime(userAgent);
  if (!reactNative && typeof document === "undefined" && !userAgent.startsWith("mozilla/")) return null;

  const operatingSystem = detectOperatingSystem(userAgent, touchPoints);
  const regionCode = detectRegionCode(language);
  return {
    deviceType: reactNative ? "mobile" : detectDeviceType(userAgent, operatingSystem, touchPoints),
    operatingSystem,
    sdk: "javascript",
    ...(regionCode ? { regionCode } : {}),
  };
}

export function isReactNativeRuntime(userAgent?: string): boolean {
  if (typeof navigator === "undefined") return false;
  return navigator.product === "ReactNative" || userAgent?.includes("reactnative") === true;
}

function detectOperatingSystem(userAgent: string, touchPoints: number): ClientOperatingSystem {
  if (/iphone|ipad|ipod/u.test(userAgent) || (userAgent.includes("macintosh") && touchPoints > 1)) return "ios";
  if (userAgent.includes("android")) return "android";
  if (userAgent.includes("cros")) return "chromeos";
  if (userAgent.includes("windows")) return "windows";
  if (userAgent.includes("mac os")) return "macos";
  if (userAgent.includes("linux")) return "linux";
  return "other";
}

function detectDeviceType(
  userAgent: string,
  operatingSystem: ClientOperatingSystem,
  touchPoints: number,
): ClientDeviceType {
  if (userAgent.includes("ipad") || (userAgent.includes("macintosh") && touchPoints > 1)) return "tablet";
  if (operatingSystem === "android") return userAgent.includes("mobile") ? "mobile" : "tablet";
  if (operatingSystem === "ios" || /mobile|iphone|ipod/u.test(userAgent)) return "mobile";
  return operatingSystem === "other" ? "other" : "desktop";
}

function detectRegionCode(locale: string): string | undefined {
  try {
    const region = new Intl.Locale(locale).region?.toUpperCase();
    if (region && /^[A-Z]{2}$/u.test(region)) return region;
  } catch {
    // Fall through to the conservative locale suffix parser.
  }
  const suffix = locale.match(/[-_]([A-Za-z]{2})(?:$|[-_])/u)?.[1]?.toUpperCase();
  return suffix && /^[A-Z]{2}$/u.test(suffix) ? suffix : undefined;
}
