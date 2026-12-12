import { useEffect, useState } from "react";
import { clockTime, formatUsd, percentLeft, resetLine } from "./format";
import { Failure, Loading, Meter, SnapshotHeader } from "./meter";
import { fetchQuota, getCachedQuota, subscribeQuota, type BankedReset, type QuotaResult, type QuotaWindow } from "./store";

const LABELS: Partial<Record<QuotaWindow["id"], string>> = {
  five_hour: "5-hour session",
  seven_day: "weekly · all models",
};

function expiresSoon(expiresAt?: string): boolean {
  return !!expiresAt && Date.parse(expiresAt) - Date.now() <= 7 * 24 * 60 * 60 * 1000;
}

function ResetLine({ reset }: { reset: BankedReset }) {
  const expiry = clockTime(reset.expiresAt);
  return (
    <span className={`text-xs ${expiresSoon(reset.expiresAt) ? "text-signal-warn" : "text-ink-muted"}`}>
      {reset.count} free {reset.label} {reset.count === 1 ? "reset" : "resets"} banked
      {expiry ? ` · use by ${expiry}` : ""}
    </span>
  );
}

function ExtraUsage({ usage }: { usage: QuotaWindow }) {
  const { spentUsd, limitUsd, currency, percentUsed, disabledReason } = usage;
  const spend =
    spentUsd !== undefined && limitUsd !== undefined
      ? `${formatUsd(spentUsd, currency)} of ${formatUsd(limitUsd, currency)} spent`
      : undefined;
  const off = usage.enabled === false ? `off${disabledReason ? `: ${disabledReason.replace(/_/g, " ")}` : ""}` : undefined;
  const detail = [spend, off].filter(Boolean).join(" · ");
  if (percentUsed === undefined) {
    return <span className="text-xs text-ink-muted">extra usage · {detail}</span>;
  }
  return <Meter label="extra usage" remaining={percentLeft(percentUsed)} detail={detail} />;
}

export function ClaudeCodeQuotaView() {
  const [result, setResult] = useState<QuotaResult | undefined>(getCachedQuota());

  useEffect(() => {
    const unsubscribe = subscribeQuota(() => setResult(getCachedQuota()));
    if (!getCachedQuota()) void fetchQuota();
    return unsubscribe;
  }, []);

  if (!result) return <Loading name="claude" />;
  if (!result.ok) return <Failure name="claude" error={result.error} />;

  const { data } = result;
  const windows = data.windows.filter((window) => window.id !== "extra_usage" && window.percentUsed !== undefined);
  const extra = data.windows.find((window) => window.id === "extra_usage");

  return (
    <div className="flex flex-col gap-3">
      <SnapshotHeader
        name="claude"
        plan={data.plan}
        remaining={windows.map((window) => percentLeft(window.percentUsed!))}
        stale={data.stale}
        refreshedAt={data.refreshedAt}
      />
      {windows.map((window) => (
        <Meter
          key={window.label}
          label={LABELS[window.id] ?? window.label}
          remaining={percentLeft(window.percentUsed!)}
          detail={resetLine(window.resetAt, window.resetText)}
        />
      ))}
      {extra ? <ExtraUsage usage={extra} /> : null}
      {data.bankedResets?.map((reset) => <ResetLine key={`${reset.label}|${reset.expiresAt ?? ""}`} reset={reset} />)}
    </div>
  );
}
