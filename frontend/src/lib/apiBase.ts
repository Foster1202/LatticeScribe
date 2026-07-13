const DEFAULT_BROWSER_API_BASE_URL = "http://localhost:8000";

export function resolveApiBaseUrl(
  environment: Readonly<Record<string, string | boolean | undefined>>,
): string {
  if (Object.prototype.hasOwnProperty.call(environment, "VITE_API_BASE_URL")) {
    return normalizeApiBaseUrl(String(environment.VITE_API_BASE_URL ?? ""));
  }

  const desktopMode = String(
    environment.VITE_LATTICESCRIBE_DESKTOP ?? "",
  ).toLowerCase();
  if (["1", "true", "yes"].includes(desktopMode)) {
    return "";
  }
  return DEFAULT_BROWSER_API_BASE_URL;
}

export function normalizeApiBaseUrl(value: string): string {
  return value.trim().replace(/\/+$/, "");
}
