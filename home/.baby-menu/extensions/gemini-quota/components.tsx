import { useEffect, useState } from "react";
import { Progress, Skeleton, StatusDot } from "@babymenu/ui";
import {
  fetchQuota,
  getCachedQuota,
  subscribeQuota,
  toneForRemaining,
  type GeminiQuotaBucket,
  type QuotaResult,
} from "./store";

const toneTextClass: Record<"live" | "warn" | "danger" | "muted", string> = {
  live: "text-signal-live",
  warn: "text-signal-warn",
  danger: "text-signal-danger",
  muted: "text-ink-soft",
};

function clockTime(resetAt?: string): string | undefined {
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

function shortReset(resetAt?: string, resetText?: string): string | undefined {
  if (resetAt) {
    const ms = Date.parse(resetAt);
    if (!Number.isNaN(ms)) {
      const diff = ms - Date.now();
      if (diff <= 0) return "now";
      const totalMinutes = Math.max(1, Math.round(diff / 60_000));
      if (totalMinutes < 60) return `in ${totalMinutes}m`;
      const hours = Math.floor(totalMinutes / 60);
      const minutes = totalMinutes % 60;
      if (hours < 24) return minutes > 0 ? `in ${hours}h ${minutes}m` : `in ${hours}h`;
      const days = Math.floor(hours / 24);
      const remHours = hours % 24;
      return remHours > 0 ? `in ${days}d ${remHours}h` : `in ${days}d`;
    }
  }
  return resetText?.replace(/^resets in /i, "in ");
}

function Header({
  tone,
  label,
  plan,
}: {
  tone: "live" | "warn" | "danger" | "muted";
  label: string;
  plan?: string;
}) {
  return (
    <div className="flex items-center justify-between gap-2">
      <div className="flex min-w-0 items-baseline gap-2">
        <span className="shrink-0 text-sm uppercase tracking-caps text-ink-strong">antigravity</span>
        <span className="text-xxs uppercase tracking-caps text-ink-label">used</span>
        {plan ? <span className="truncate text-xxs text-ink-soft">{plan}</span> : null}
      </div>
      <span className={`flex shrink-0 items-center gap-1.5 text-xxs uppercase tracking-caps ${toneTextClass[tone]}`}>
        <StatusDot tone={tone} pulse={tone === "warn" || tone === "danger"} />
        {label}
      </span>
    </div>
  );
}

function sectionLabel(name: string, models: string[]): string {
  if (models.length > 0 && models.every((model) => /claude/i.test(model))) return "claude";
  if (models.length > 0 && models.every((model) => /gemini/i.test(model))) return "gemini";
  if (/gemini/i.test(name)) return "gemini";
  return name.replace(/\s+models$/i, "").toLowerCase();
}

function MeterRow({ bucket }: { bucket: GeminiQuotaBucket }) {
  const tone = toneForRemaining(bucket.percentRemaining);
  const shown = Math.round(Math.min(100, Math.max(0, bucket.percentUsed)));
  const hint = shortReset(bucket.resetAt, bucket.resetText);

  return (
    <div className="grid grid-cols-[6.75rem_2.75rem_minmax(0,1fr)_auto] items-center gap-x-2" title={clockTime(bucket.resetAt)}>
      <span className="truncate text-sm text-ink">{bucket.label}</span>
      <span className={`text-sm font-light tracking-value ${toneTextClass[tone]}`}>
        {shown}
        <span className="text-xxs text-ink-soft">%</span>
      </span>
      <Progress value={Math.min(100, Math.max(0, bucket.percentUsed))} tone={tone} />
      <span className="whitespace-nowrap text-right text-xxs text-ink-soft">{hint ?? ""}</span>
    </div>
  );
}

export function GeminiQuotaView() {
  const [result, setResult] = useState<QuotaResult | undefined>(getCachedQuota());

  useEffect(() => {
    const unsubscribe = subscribeQuota(() => setResult(getCachedQuota()));
    if (!getCachedQuota()) void fetchQuota();
    return unsubscribe;
  }, []);

  if (!result) {
    return (
      <div className="flex flex-col gap-2">
        <Header tone="muted" label="loading" />
        <Skeleton className="h-4 w-full" />
        <Skeleton className="h-4 w-full" />
      </div>
    );
  }

  if (!result.ok) {
    return (
      <div className="flex flex-col gap-2">
        <Header tone="danger" label="error" />
        <span className="text-sm text-ink">{result.error}</span>
      </div>
    );
  }

  const { data } = result;
  const buckets = data.groups.flatMap((group) => group.buckets);

  if (buckets.length === 0) {
    return (
      <div className="flex flex-col gap-2">
        <Header tone="muted" label={data.stale ? "stale" : "no data"} plan={data.plan} />
        <span className="text-sm text-ink-muted">usage windows unavailable</span>
      </div>
    );
  }

  const lowestRemaining = Math.min(...buckets.map((bucket) => bucket.percentRemaining));
  const overallTone = data.stale ? "muted" : toneForRemaining(lowestRemaining);

  return (
    <div className="flex flex-col gap-2">
      <Header tone={overallTone} label={data.stale ? "stale" : "live"} plan={data.plan} />
      {data.groups.map((group) => (
        <div key={group.name} className="flex flex-col gap-1.5">
          <span className="text-xxs uppercase tracking-caps text-ink-label">
            {sectionLabel(group.name, group.models)}
          </span>
          {group.buckets.map((bucket) => (
            <MeterRow key={bucket.id} bucket={bucket} />
          ))}
          {group.models.length > 0 ? (
            <span className="truncate text-xxs text-ink-soft">{group.models.join(" · ")}</span>
          ) : null}
        </div>
      ))}
    </div>
  );
}
