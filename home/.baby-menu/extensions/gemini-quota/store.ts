export type QuotaBucketWindow = "5h" | "weekly" | "other";

export type GeminiQuotaBucket = {
  id: string;
  window: QuotaBucketWindow;
  label: string;
  percentUsed: number;
  percentRemaining: number;
  resetAt?: string;
  resetText?: string;
};

export type GeminiQuotaGroup = {
  name: string;
  models: string[];
  buckets: GeminiQuotaBucket[];
};

export type GeminiQuotaSnapshot = {
  source: "api";
  plan?: string;
  groups: GeminiQuotaGroup[];
  refreshedAt: string;
  stale: boolean;
};

export type QuotaResult =
  | { ok: true; data: GeminiQuotaSnapshot }
  | { ok: false; error: string; sourceTried: string[] };

type Listener = () => void;

let cachedResult: QuotaResult | undefined;
let inFlight: Promise<QuotaResult> | undefined;
const listeners = new Set<Listener>();

export function getCachedQuota(): QuotaResult | undefined {
  return cachedResult;
}

export function subscribeQuota(listener: Listener): () => void {
  listeners.add(listener);
  return () => listeners.delete(listener);
}

export function fetchQuota(): Promise<QuotaResult> {
  if (inFlight) return inFlight;
  inFlight = window
    .babyMenu!.capabilities.invoke<QuotaResult>("gemini-quota", "getQuota")
    .then((result) => {
      cachedResult = result;
      listeners.forEach((listener) => listener());
      return result;
    })
    .finally(() => {
      inFlight = undefined;
    });
  return inFlight;
}

export function toneForRemaining(percentRemaining: number): "live" | "warn" | "danger" {
  if (percentRemaining <= 10) return "danger";
  if (percentRemaining <= 30) return "warn";
  return "live";
}

export function formatResetAt(resetAt?: string): string | undefined {
  if (!resetAt) return undefined;
  const ms = Date.parse(resetAt);
  if (Number.isNaN(ms)) return undefined;
  return new Intl.DateTimeFormat(undefined, {
    month: "short",
    day: "numeric",
    hour: "numeric",
    minute: "2-digit",
  }).format(new Date(ms));
}

export function formatPercent(value: number): string {
  const clamped = Math.min(100, Math.max(0, value));
  if (clamped === 0 || clamped === 100) return String(Math.round(clamped));
  return clamped.toFixed(1);
}
