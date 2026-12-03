import { useEffect, useState } from "react";
import { Button, Input, Progress, Skeleton, StatusDot } from "@babymenu/ui";
import {
  fetchQuota,
  findFiveHourWindow,
  findWeeklyWindow,
  getCachedQuota,
  getResetCreditExpiry,
  setResetCreditExpiry,
  subscribeQuota,
  type CodexQuotaSnapshot,
  type QuotaResult,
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

function formatUsd(amount: number): string {
  return `$${amount.toFixed(2)}`;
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

function parseExpiry(value: string): Date | undefined {
  const dateOnly = /^(\d{4})-(\d{2})-(\d{2})$/.exec(value);
  if (dateOnly) return new Date(Number(dateOnly[1]), Number(dateOnly[2]) - 1, Number(dateOnly[3]));
  const ms = Date.parse(value);
  if (Number.isNaN(ms)) return undefined;
  return new Date(ms);
}

function expiryHasTime(value: string): boolean {
  return /T\d{2}:\d{2}/.test(value);
}

function daysUntil(dateStr: string): number | undefined {
  const date = parseExpiry(dateStr);
  if (!date) return undefined;
  return Math.ceil((date.getTime() - Date.now()) / (1000 * 60 * 60 * 24));
}

function formatExpiry(value: string): string {
  const date = parseExpiry(value);
  if (!date) return value;
  return new Intl.DateTimeFormat(undefined, {
    month: "short",
    day: "numeric",
    ...(expiryHasTime(value) ? { hour: "numeric" as const, minute: "2-digit" as const } : {}),
  }).format(date);
}

function toDatetimeLocal(value: string): string {
  if (/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}/.test(value)) return value.slice(0, 16);
  if (/^\d{4}-\d{2}-\d{2}$/.test(value)) return `${value}T00:00`;
  const date = parseExpiry(value);
  if (!date) return "";
  const pad = (n: number) => String(n).padStart(2, "0");
  return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}T${pad(date.getHours())}:${pad(date.getMinutes())}`;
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
        <span className="shrink-0 text-sm uppercase tracking-caps text-ink-strong">codex</span>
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

function creditsLabel(credits: NonNullable<CodexQuotaSnapshot["credits"]>): string | undefined {
  if (credits.unlimited) return "unlimited credits";
  if (credits.balance === undefined) return undefined;
  if (credits.hasCredits === false) return "no credits";
  return `${formatUsd(credits.balance)} credits`;
}

function MetaLine({
  availableCount,
  expiresAt,
  credits,
  onSetExpiry,
}: {
  availableCount?: number;
  expiresAt?: string;
  credits?: CodexQuotaSnapshot["credits"];
  onSetExpiry: (expiresAt: string | undefined) => void;
}) {
  const [editing, setEditing] = useState(false);
  const [draft, setDraft] = useState(expiresAt ? toDatetimeLocal(expiresAt) : "");

  useEffect(() => {
    setDraft(expiresAt ? toDatetimeLocal(expiresAt) : "");
  }, [expiresAt]);

  const creditText = credits ? creditsLabel(credits) : undefined;
  const remainingDays = expiresAt ? daysUntil(expiresAt) : undefined;
  const expiringSoon = remainingDays !== undefined && remainingDays <= 7;
  const expiry = expiresAt ? formatExpiry(expiresAt) : undefined;
  const resetText = availableCount
    ? `${availableCount} free reset${availableCount === 1 ? "" : "s"}${
        expiry ? ` · expires ${expiry}` : " · set expiry"
      }`
    : undefined;

  if (!resetText && !creditText) return null;

  if (editing) {
    return (
      <div className="flex items-center gap-1.5">
        <Input
          type="datetime-local"
          value={draft}
          onChange={(event) => setDraft(event.target.value)}
          className="text-xxs"
        />
        <Button
          size="sm"
          variant="primary"
          onClick={() => {
            onSetExpiry(draft || undefined);
            setEditing(false);
          }}
        >
          save
        </Button>
        <Button size="sm" variant="ghost" onClick={() => setEditing(false)}>
          cancel
        </Button>
      </div>
    );
  }

  return (
    <div className="flex min-w-0 items-center gap-2 text-xxs">
      {resetText ? (
        <button
          type="button"
          onClick={() => setEditing(true)}
          className={`truncate text-left underline decoration-dotted ${expiringSoon ? "text-signal-warn" : "text-ink-soft"}`}
        >
          {resetText}
        </button>
      ) : null}
      {creditText ? <span className="shrink-0 text-ink-soft">{creditText}</span> : null}
    </div>
  );
}

export function CodexQuotaView() {
  const [result, setResult] = useState<QuotaResult | undefined>(getCachedQuota());
  const [resetExpiry, setResetExpiryState] = useState<string | undefined>(undefined);

  useEffect(() => {
    const unsubscribe = subscribeQuota(() => setResult(getCachedQuota()));
    if (!getCachedQuota()) void fetchQuota();
    return unsubscribe;
  }, []);

  useEffect(() => {
    void getResetCreditExpiry().then(setResetExpiryState);
  }, []);

  function handleSetExpiry(expiresAt: string | undefined) {
    setResetExpiryState(expiresAt);
    void setResetCreditExpiry(expiresAt);
  }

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

  const weekly = findWeeklyWindow(result.data);
  const fiveHour = findFiveHourWindow(result.data);
  const credits = result.data.credits;
  const availableResets = result.data.resetCredits?.availableCount;
  const weeklyUsed = weekly?.percentUsed;
  const sessionUsed = fiveHour?.percentUsed;

  if (weeklyUsed === undefined && sessionUsed === undefined && !credits) {
    return (
      <div className="flex flex-col gap-2">
        <Header tone="muted" label={result.data.stale ? "stale" : "no data"} plan={result.data.plan} />
        <span className="text-sm text-ink-muted">weekly window unavailable</span>
      </div>
    );
  }

  const usedValues = [weeklyUsed, sessionUsed].filter((value): value is number => value !== undefined);
  const overallTone = result.data.stale
    ? "muted"
    : toneForRemaining(100 - Math.max(...usedValues, 0));

  return (
    <div className="flex flex-col gap-1.5">
      <Header
        tone={overallTone}
        label={result.data.stale ? "stale" : "live"}
        plan={result.data.plan}
      />
      {weeklyUsed !== undefined ? (
        <MeterRow
          label="weekly"
          percentUsed={weeklyUsed}
          hint={shortReset(weekly?.resetAt, weekly?.resetText)}
          title={clockTime(weekly?.resetAt)}
        />
      ) : null}
      {sessionUsed !== undefined ? (
        <MeterRow
          label="5 hour"
          percentUsed={sessionUsed}
          hint={shortReset(fiveHour?.resetAt, fiveHour?.resetText)}
          title={clockTime(fiveHour?.resetAt)}
        />
      ) : null}
      <MetaLine
        availableCount={availableResets}
        expiresAt={resetExpiry}
        credits={credits}
        onSetExpiry={handleSetExpiry}
      />
    </div>
  );
}
