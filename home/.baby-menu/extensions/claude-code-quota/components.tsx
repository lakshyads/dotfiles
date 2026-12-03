import { useEffect, useState } from "react";
import { Progress, Skeleton, StatusDot } from "@babymenu/ui";
import {
  fetchQuota,
  findWindow,
  getCachedQuota,
  subscribeQuota,
  type BankedReset,
  type QuotaResult,
  type QuotaWindow,
} from "./store";

function toneForRemaining(percentRemaining: number): "live" | "warn" | "danger" {
  if (percentRemaining <= 10) return "danger";
  if (percentRemaining <= 30) return "warn";
  return "live";
}

const toneTextClass: Record<"live" | "warn" | "danger" | "muted", string> = {
  live: "text-signal-live",
  warn: "text-signal-warn",
  danger: "text-signal-danger",
  muted: "text-ink-soft",
};

function formatUsd(amount: number, currency = "USD"): string {
  const symbol = currency === "USD" ? "$" : `${currency} `;
  return `${symbol}${amount.toFixed(2)}`;
}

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
        <span className="shrink-0 text-sm uppercase tracking-caps text-ink-strong">claude</span>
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

function formatExpiry(expiresAt?: string): string | undefined {
  if (!expiresAt) return undefined;
  const ms = Date.parse(expiresAt);
  if (Number.isNaN(ms)) return undefined;
  return new Intl.DateTimeFormat(undefined, {
    month: "short",
    day: "numeric",
    hour: "numeric",
    minute: "2-digit",
  }).format(new Date(ms));
}

function expiresSoon(expiresAt?: string): boolean {
  if (!expiresAt) return false;
  const ms = Date.parse(expiresAt);
  if (Number.isNaN(ms)) return false;
  const days = Math.ceil((ms - Date.now()) / (1000 * 60 * 60 * 24));
  return days <= 7;
}

function ResetLine({ reset }: { reset: BankedReset }) {
  const expiry = formatExpiry(reset.expiresAt);
  const noun = reset.count === 1 ? "reset" : "resets";
  return (
    <span className={`text-xxs ${expiresSoon(reset.expiresAt) ? "text-signal-warn" : "text-ink-soft"}`}>
      {reset.count} free {reset.label} {noun}
      {expiry ? ` · expires ${expiry}` : ""}
    </span>
  );
}

function extraHint(window: QuotaWindow): { hint?: string; title?: string } {
  const spent = window.spentUsd;
  const limit = window.limitUsd;
  if (spent !== undefined && limit !== undefined) {
    return { hint: `${formatUsd(spent, window.currency)} / ${formatUsd(limit, window.currency)}` };
  }
  if (window.enabled === false) {
    const reason = window.disabledReason?.replace(/_/g, " ");
    return { hint: reason || "off" };
  }
  return { hint: shortReset(window.resetAt, window.resetText), title: clockTime(window.resetAt) };
}

export function ClaudeCodeQuotaView() {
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

  const fiveHour = findWindow(result.data, "five_hour");
  const weekly = findWindow(result.data, "seven_day");
  const extraUsage = findWindow(result.data, "extra_usage");
  const rows = [fiveHour, weekly].filter((window) => window?.percentUsed !== undefined);

  if (rows.length === 0 && !extraUsage) {
    return (
      <div className="flex flex-col gap-2">
        <Header tone="muted" label={result.data.stale ? "stale" : "no data"} plan={result.data.plan} />
        <span className="text-sm text-ink-muted">usage windows unavailable</span>
      </div>
    );
  }

  const usedValues = [
    ...rows.map((window) => window!.percentUsed!),
    ...(extraUsage?.percentUsed !== undefined ? [extraUsage.percentUsed] : []),
  ];
  const overallTone = result.data.stale
    ? "muted"
    : toneForRemaining(100 - Math.max(...usedValues, 0));

  return (
    <div className="flex flex-col gap-1.5">
      <Header tone={overallTone} label={result.data.stale ? "stale" : "live"} plan={result.data.plan} />
      {fiveHour?.percentUsed !== undefined ? (
        <MeterRow
          label="5 hour"
          percentUsed={fiveHour.percentUsed}
          hint={shortReset(fiveHour.resetAt, fiveHour.resetText)}
          title={clockTime(fiveHour.resetAt)}
        />
      ) : null}
      {weekly?.percentUsed !== undefined ? (
        <MeterRow
          label="weekly"
          percentUsed={weekly.percentUsed}
          hint={shortReset(weekly.resetAt, weekly.resetText)}
          title={clockTime(weekly.resetAt)}
        />
      ) : null}
      {extraUsage?.percentUsed !== undefined ? (
        <MeterRow label="extra" percentUsed={extraUsage.percentUsed} {...extraHint(extraUsage)} />
      ) : extraUsage ? (
        <div className="flex items-center justify-between gap-2">
          <span className="text-sm text-ink">extra</span>
          <span className="text-xxs text-ink-soft">{extraHint(extraUsage).hint}</span>
        </div>
      ) : null}
      {result.data.bankedResets?.map((reset) => (
        <ResetLine key={`${reset.label}|${reset.expiresAt ?? ""}`} reset={reset} />
      ))}
    </div>
  );
}
