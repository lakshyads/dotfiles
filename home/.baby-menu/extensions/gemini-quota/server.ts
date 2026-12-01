import { execFile } from "node:child_process";
import { accessSync, constants } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";
import type { BabyMenuServerContext } from "@babymenu/contracts";

type QuotaBucketWindow = "5h" | "weekly" | "other";

type GeminiQuotaBucket = {
  id: string;
  window: QuotaBucketWindow;
  label: string;
  percentUsed: number;
  percentRemaining: number;
  resetAt?: string;
  resetText?: string;
};

type GeminiQuotaGroup = {
  name: string;
  models: string[];
  buckets: GeminiQuotaBucket[];
};

type GeminiQuotaSnapshot = {
  source: "api";
  plan?: string;
  groups: GeminiQuotaGroup[];
  refreshedAt: string;
  stale: boolean;
};

type QuotaResult<T> = { ok: true; data: T } | { ok: false; error: string; sourceTried: string[] };

type KeychainCredential = {
  accessToken: string;
  expiresAtMs?: number;
};

const KEYCHAIN_SERVICE = "gemini";
const KEYCHAIN_ACCOUNT = "antigravity";
const GO_KEYRING_PREFIX = "go-keyring-base64:";
const API_BASE = "https://daily-cloudcode-pa.googleapis.com";
const DEFAULT_CLI_VERSION = "1.5.20";
const EXPIRY_SKEW_MS = 60_000;

let cachedUserAgent: string | undefined;

function findAgyBinary(): string | undefined {
  const candidates = [
    "/opt/homebrew/bin/agy",
    "/usr/local/bin/agy",
    join(homedir(), ".local", "bin", "agy"),
  ];
  for (const candidate of candidates) {
    try {
      accessSync(candidate, constants.X_OK);
      return candidate;
    } catch {
      // try next path
    }
  }
  return "agy";
}

function getUserAgent(): Promise<string> {
  if (cachedUserAgent) return Promise.resolve(cachedUserAgent);
  const bin = findAgyBinary();
  const suffix = `${process.platform}/${process.arch}`;
  if (!bin) {
    cachedUserAgent = `antigravity/cli/${DEFAULT_CLI_VERSION} ${suffix}`;
    return Promise.resolve(cachedUserAgent);
  }
  return new Promise((resolve) => {
    execFile(bin, ["--version"], { timeout: 3_000 }, (error, stdout) => {
      const match = !error ? stdout.trim().match(/\d+\.\d+\.\d+/) : null;
      const version = match?.[0] ?? DEFAULT_CLI_VERSION;
      cachedUserAgent = `antigravity/cli/${version} ${suffix}`;
      resolve(cachedUserAgent);
    });
  });
}

function parseKeychainPayload(raw: string): KeychainCredential | undefined {
  const trimmed = raw.trim();
  if (!trimmed) return undefined;

  let jsonText = trimmed;
  if (trimmed.startsWith(GO_KEYRING_PREFIX)) {
    try {
      jsonText = Buffer.from(trimmed.slice(GO_KEYRING_PREFIX.length), "base64").toString("utf8");
    } catch {
      return undefined;
    }
  } else if (!trimmed.startsWith("{")) {
    try {
      const decoded = Buffer.from(trimmed, "base64").toString("utf8");
      if (decoded.trimStart().startsWith("{")) jsonText = decoded;
    } catch {
      return undefined;
    }
  }

  let parsed: Record<string, unknown>;
  try {
    parsed = JSON.parse(jsonText) as Record<string, unknown>;
  } catch {
    return undefined;
  }

  const tokenObj = parsed.token as Record<string, unknown> | string | undefined;
  const accessToken =
    typeof tokenObj === "string"
      ? tokenObj
      : typeof tokenObj?.access_token === "string"
        ? tokenObj.access_token
        : typeof parsed.access_token === "string"
          ? parsed.access_token
          : undefined;
  if (!accessToken) return undefined;

  let expiresAtMs: number | undefined;
  const expiryRaw = typeof tokenObj === "object" && tokenObj ? tokenObj.expiry : undefined;
  if (typeof expiryRaw === "string") {
    const ms = Date.parse(expiryRaw);
    if (!Number.isNaN(ms)) expiresAtMs = ms;
  } else if (typeof expiryRaw === "number" && Number.isFinite(expiryRaw)) {
    expiresAtMs = expiryRaw > 1e12 ? expiryRaw : expiryRaw * 1000;
  }

  return { accessToken, expiresAtMs };
}

function readKeychainCredential(): Promise<KeychainCredential | undefined> {
  return new Promise((resolve) => {
    execFile(
      "/usr/bin/security",
      ["find-generic-password", "-s", KEYCHAIN_SERVICE, "-a", KEYCHAIN_ACCOUNT, "-w"],
      { timeout: 5_000 },
      (error, stdout) => {
        if (error) {
          resolve(undefined);
          return;
        }
        resolve(parseKeychainPayload(stdout));
      },
    );
  });
}

function isLocallyExpired(cred: KeychainCredential): boolean {
  return cred.expiresAtMs !== undefined && cred.expiresAtMs <= Date.now() + EXPIRY_SKEW_MS;
}

// Antigravity CLI owns OAuth token refresh in the macOS Keychain.
// Running `agy models` is read-only and non-interactive, and triggers a keyring token refresh.
function refreshViaAgyCli(): Promise<boolean> {
  const bin = findAgyBinary();
  if (!bin) return Promise.resolve(false);
  return new Promise((resolve) => {
    execFile(
      bin,
      ["models"],
      {
        timeout: 12_000,
        env: { ...process.env, AGY_CLI_DISABLE_AUTO_UPDATE: "1" },
      },
      (error) => {
        resolve(!error);
      },
    );
  });
}

async function postInternal(
  path: string,
  token: string,
  userAgent: string,
  body: Record<string, unknown>,
): Promise<{ status: number; body?: Record<string, unknown> }> {
  const res = await fetch(`${API_BASE}/${path}`, {
    method: "POST",
    headers: {
      Authorization: `Bearer ${token}`,
      "Content-Type": "application/json",
      "User-Agent": userAgent,
    },
    body: JSON.stringify(body),
    signal: AbortSignal.timeout(15_000),
  });
  if (!res.ok) return { status: res.status };
  return { status: res.status, body: (await res.json()) as Record<string, unknown> };
}

function formatResetText(resetAtIso: unknown): string | undefined {
  if (typeof resetAtIso !== "string") return undefined;
  const ms = Date.parse(resetAtIso);
  if (Number.isNaN(ms)) return undefined;
  const diffMs = ms - Date.now();
  if (diffMs <= 0) return "resetting";
  const totalMinutes = Math.max(1, Math.round(diffMs / 60_000));
  if (totalMinutes < 60) return `resets in ${totalMinutes}m`;
  const hours = Math.floor(totalMinutes / 60);
  const minutes = totalMinutes % 60;
  if (hours < 24) {
    return minutes > 0 ? `resets in ${hours}h ${minutes}m` : `resets in ${hours}h`;
  }
  const days = Math.floor(hours / 24);
  const remHours = hours % 24;
  return remHours > 0 ? `resets in ${days}d ${remHours}h` : `resets in ${days}d`;
}

function parseModelList(description: unknown): string[] {
  if (typeof description !== "string") return [];
  const cleaned = description.replace(/^models within this group:\s*/i, "").trim();
  if (!cleaned) return [];
  return cleaned
    .split(",")
    .map((item) => item.trim())
    .filter(Boolean);
}

function classifyWindow(rawWindow: unknown, bucketId: string): QuotaBucketWindow {
  const value = typeof rawWindow === "string" ? rawWindow.toLowerCase() : "";
  if (value === "5h" || /5h|five.?hour/i.test(bucketId)) return "5h";
  if (value === "weekly" || /week/i.test(bucketId)) return "weekly";
  return "other";
}

function labelForWindow(window: QuotaBucketWindow, displayName: unknown, bucketId: string): string {
  if (window === "5h") return "5 hour";
  if (window === "weekly") return "weekly";
  if (typeof displayName === "string" && displayName.trim()) {
    return displayName
      .trim()
      .replace(/\s+limit\s+remaining$/i, "")
      .toLowerCase();
  }
  return bucketId;
}

const WINDOW_ORDER: Record<QuotaBucketWindow, number> = {
  "5h": 0,
  weekly: 1,
  other: 2,
};

function normalizeSummary(
  body: Record<string, unknown>,
  plan: string | undefined,
): GeminiQuotaSnapshot {
  const rawGroups = Array.isArray(body.groups) ? body.groups : [];
  const groups: GeminiQuotaGroup[] = [];
  for (const entry of rawGroups) {
    if (typeof entry !== "object" || entry === null) continue;
    const rawGroup = entry as Record<string, unknown>;
    const rawBuckets = Array.isArray(rawGroup.buckets) ? rawGroup.buckets : [];
    const buckets: GeminiQuotaBucket[] = [];

    for (const entry of rawBuckets) {
      if (typeof entry !== "object" || entry === null) continue;
      const bucket = entry as Record<string, unknown>;
      const id = typeof bucket.bucketId === "string" ? bucket.bucketId : "";
      if (!id && typeof bucket.window !== "string") continue;

      // Proto3 JSON omits remainingFraction when a bucket is exhausted (0).
      const rawRemaining =
        typeof bucket.remainingFraction === "number" && Number.isFinite(bucket.remainingFraction)
          ? bucket.remainingFraction
          : 0;
      const clampedRemaining = Math.min(1, Math.max(0, rawRemaining));
      const percentRemaining = clampedRemaining * 100;
      const percentUsed = (1 - clampedRemaining) * 100;
      const window = classifyWindow(bucket.window, id);
      const resetAt = typeof bucket.resetTime === "string" ? bucket.resetTime : undefined;

      buckets.push({
        id: id || `${window}-bucket`,
        window,
        label: labelForWindow(window, bucket.displayName, id),
        percentUsed,
        percentRemaining,
        resetAt,
        resetText: formatResetText(resetAt),
      });
    }

    buckets.sort((a, b) => WINDOW_ORDER[a.window] - WINDOW_ORDER[b.window]);
    if (buckets.length === 0) continue;

    groups.push({
      name:
        typeof rawGroup.displayName === "string" && rawGroup.displayName.trim()
          ? rawGroup.displayName.trim()
          : "models",
      models: parseModelList(rawGroup.description),
      buckets,
    });
  }

  return {
    source: "api",
    plan,
    groups,
    refreshedAt: new Date().toISOString(),
    stale: false,
  };
}

function extractPlanAndProject(body: Record<string, unknown> | undefined): {
  plan?: string;
  project?: string;
} {
  if (!body) return {};
  const paidTier = body.paidTier as Record<string, unknown> | undefined;
  const currentTier = body.currentTier as Record<string, unknown> | undefined;
  const plan =
    (typeof paidTier?.name === "string" && paidTier.name.trim()) ||
    (typeof currentTier?.name === "string" && currentTier.name.trim()) ||
    undefined;
  const project =
    typeof body.cloudaicompanionProject === "string" && body.cloudaicompanionProject.trim()
      ? body.cloudaicompanionProject.trim()
      : undefined;
  return { plan, project };
}

function ensureSnapshotTable(context: BabyMenuServerContext) {
  context.db.exec(
    "CREATE TABLE IF NOT EXISTS gemini_quota_snapshot (id INTEGER PRIMARY KEY CHECK (id = 1), snapshot_json TEXT NOT NULL, updated_at INTEGER NOT NULL)",
  );
}

function persistSnapshot(context: BabyMenuServerContext, snapshot: GeminiQuotaSnapshot) {
  ensureSnapshotTable(context);
  context.db.run(
    "INSERT INTO gemini_quota_snapshot (id, snapshot_json, updated_at) VALUES (1, ?, ?) ON CONFLICT(id) DO UPDATE SET snapshot_json = excluded.snapshot_json, updated_at = excluded.updated_at",
    [JSON.stringify(snapshot), Date.now()],
  );
}

function readStale(context: BabyMenuServerContext): GeminiQuotaSnapshot | undefined {
  ensureSnapshotTable(context);
  const row = context.db.get<{ snapshot_json: string }>(
    "SELECT snapshot_json FROM gemini_quota_snapshot WHERE id = 1",
  );
  if (!row) return undefined;
  try {
    return { ...(JSON.parse(row.snapshot_json) as GeminiQuotaSnapshot), stale: true };
  } catch {
    return undefined;
  }
}

async function fetchQuotaWithToken(
  token: string,
  userAgent: string,
): Promise<
  | { kind: "ok"; snapshot: GeminiQuotaSnapshot }
  | { kind: "auth" }
  | { kind: "unavailable" }
> {
  let plan: string | undefined;
  let project: string | undefined;

  try {
    const loadRes = await postInternal("v1internal:loadCodeAssist", token, userAgent, {
      metadata: { ideType: "ANTIGRAVITY" },
    });
    if (loadRes.status === 401 || loadRes.status === 403) return { kind: "auth" };
    if (loadRes.status === 200) {
      const extracted = extractPlanAndProject(loadRes.body);
      plan = extracted.plan;
      project = extracted.project;
    }
  } catch {
    // loadCodeAssist is optional for quota summary; continue to retrieveUserQuotaSummary
  }

  let summaryRes: { status: number; body?: Record<string, unknown> };
  try {
    summaryRes = await postInternal(
      "v1internal:retrieveUserQuotaSummary",
      token,
      userAgent,
      project ? { project } : {},
    );
  } catch {
    return { kind: "unavailable" };
  }

  if (summaryRes.status === 401 || summaryRes.status === 403) return { kind: "auth" };
  if (summaryRes.status !== 200 || !summaryRes.body) return { kind: "unavailable" };

  const snapshot = normalizeSummary(summaryRes.body, plan);
  if (snapshot.groups.length === 0) return { kind: "unavailable" };
  return { kind: "ok", snapshot };
}

export const actions = {
  getQuota: async (
    _input: unknown,
    context: BabyMenuServerContext,
  ): Promise<QuotaResult<GeminiQuotaSnapshot>> => {
    const sourceTried = ["keychain"];
    const unavailable = (): QuotaResult<GeminiQuotaSnapshot> => {
      const stale = readStale(context);
      return stale
        ? { ok: true, data: stale }
        : { ok: false, error: "Gemini quota unavailable", sourceTried };
    };

    const userAgent = await getUserAgent();
    let cred = await readKeychainCredential();
    let refreshedViaCli = false;

    if (!cred || isLocallyExpired(cred)) {
      sourceTried.push("agy-cli-refresh");
      refreshedViaCli = true;
      await refreshViaAgyCli();
      cred = await readKeychainCredential();
    }

    if (!cred) {
      return { ok: false, error: "Antigravity CLI sign-in required", sourceTried };
    }

    sourceTried.push("cloudcode-api");
    let attempt = await fetchQuotaWithToken(cred.accessToken, userAgent);

    if (attempt.kind === "auth" && !refreshedViaCli) {
      sourceTried.push("agy-cli-refresh");
      await refreshViaAgyCli();
      const refreshed = await readKeychainCredential();
      if (!refreshed) {
        return { ok: false, error: "Antigravity CLI sign-in required", sourceTried };
      }
      sourceTried.push("cloudcode-api-retry");
      attempt = await fetchQuotaWithToken(refreshed.accessToken, userAgent);
    }

    if (attempt.kind === "auth") {
      return { ok: false, error: "Antigravity CLI sign-in required", sourceTried };
    }
    if (attempt.kind === "unavailable") {
      return unavailable();
    }

    persistSnapshot(context, attempt.snapshot);
    return { ok: true, data: attempt.snapshot };
  },
};
