import { useEffect, useState } from "react";
import { Button, Input } from "@babymenu/ui";
import { formatUsd, percentLeft, resetLine } from "./format";
import { Failure, Loading, Meter, SnapshotHeader } from "./meter";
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
    <div className="flex min-w-0 items-center gap-2 text-xs">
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

  if (!result) return <Loading name="codex" />;
  if (!result.ok) return <Failure name="codex" error={result.error} />;

  const { data } = result;
  const windows = [
    { label: "5-hour session", window: findFiveHourWindow(data) },
    { label: "weekly", window: findWeeklyWindow(data) },
  ].flatMap(({ label, window }) =>
    window?.percentUsed === undefined ? [] : [{ ...window, label, remaining: percentLeft(window.percentUsed) }],
  );

  return (
    <div className="flex flex-col gap-3">
      <SnapshotHeader
        name="codex"
        plan={data.plan}
        remaining={windows.map((window) => window.remaining)}
        stale={data.stale}
        refreshedAt={data.refreshedAt}
      />
      {windows.map((window) => (
        <Meter
          key={window.label}
          label={window.label}
          remaining={window.remaining}
          detail={resetLine(window.resetAt, window.resetText)}
        />
      ))}
      <MetaLine
        availableCount={data.resetCredits?.availableCount}
        expiresAt={resetExpiry}
        credits={data.credits}
        onSetExpiry={handleSetExpiry}
      />
    </div>
  );
}
