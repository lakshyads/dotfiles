import { useEffect, useState } from "react";
import { Progress, Skeleton, StatusDot } from "@babymenu/ui";
import {
  fetchQuota,
  formatUsd,
  getCachedQuota,
  subscribeQuota,
  toneForRemaining,
  type CursorQuotaSnapshot,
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

function shortReset(resetAt?: string): string | undefined {
  if (!resetAt) return undefined;
  const ms = Date.parse(resetAt);
  if (Number.isNaN(ms)) return undefined;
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
        <span className="shrink-0 text-sm uppercase tracking-caps text-ink-strong">cursor</span>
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

function MeterRow({
  label,
  percentUsed,
  hint,
  title,
}: {
  label: string;
  percentUsed: number;
  hint?: string;
  title?: string;
}) {
  const tone = toneForRemaining(100 - percentUsed);
  const shown = Math.round(Math.min(100, Math.max(0, percentUsed)));
  return (
    <div className="grid grid-cols-[6.75rem_2.75rem_minmax(0,1fr)_auto] items-center gap-x-2" title={title}>
      <span className="truncate text-sm text-ink">{label}</span>
      <span className={`text-sm font-light tracking-value ${toneTextClass[tone]}`}>
        {shown}
        <span className="text-xxs text-ink-soft">%</span>
      </span>
      <Progress value={Math.min(100, Math.max(0, percentUsed))} tone={tone} />
      <span className="whitespace-nowrap text-right text-xxs text-ink-soft">{hint ?? ""}</span>
    </div>
  );
}

function pool(snapshot: CursorQuotaSnapshot, id: CursorQuotaSnapshot["windows"][number]["id"]) {
  return snapshot.windows.find((window) => window.id === id);
}

export function CursorQuotaView() {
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
  const cursorModels = pool(data, "cursor_models");
  const otherModels = pool(data, "other_models");
  const grokBot = pool(data, "grok_bot");
  const rows = [cursorModels, otherModels, grokBot].filter((item) => item !== undefined);
  const hasOnDemand = data.onDemand !== undefined;

  if (rows.length === 0 && !hasOnDemand) {
    return (
      <div className="flex flex-col gap-2">
        <Header tone="muted" label={data.stale ? "stale" : "no data"} plan={data.plan} />
        <span className="text-sm text-ink-muted">usage windows unavailable</span>
      </div>
    );
  }

  const usedValues = [
    ...rows.map((item) => item.percentUsed),
    ...(data.onDemand ? [data.onDemand.percentUsed] : []),
  ];
  const overallTone = data.stale ? "muted" : toneForRemaining(100 - Math.max(...usedValues));

  return (
    <div className="flex flex-col gap-1.5">
      <Header tone={overallTone} label={data.stale ? "stale" : "live"} plan={data.plan} />
      {rows.map((item) => (
        <MeterRow
          key={item.id}
          label={item.label}
          percentUsed={item.percentUsed}
          hint={shortReset(item.resetAt)}
          title={clockTime(item.resetAt)}
        />
      ))}
      {data.onDemand ? (
        <MeterRow
          label="on-demand"
          percentUsed={data.onDemand.percentUsed}
          hint={`${formatUsd(data.onDemand.usedCents)} / ${formatUsd(data.onDemand.limitCents)}`}
          title={clockTime(data.resetAt)}
        />
      ) : null}
    </div>
  );
}
