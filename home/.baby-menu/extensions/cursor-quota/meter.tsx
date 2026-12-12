import { Badge, Progress, Skeleton, StatusDot } from "@babymenu/ui";
import { clockTime, statusText, toneForRemaining, type Tone } from "./format";

const TONE_TEXT: Record<Tone | "muted", string> = {
  live: "text-signal-live",
  warn: "text-signal-warn",
  danger: "text-signal-danger",
  muted: "text-ink-soft",
};

export function Header({
  name,
  plan,
  status,
  tone = "muted",
}: {
  name: string;
  plan?: string;
  status: string;
  tone?: Tone | "muted";
}) {
  return (
    <div className="flex items-center justify-between gap-2">
      <div className="flex min-w-0 items-center gap-2">
        <span className="shrink-0 text-md uppercase tracking-caps text-ink-strong">{name}</span>
        {plan ? (
          <span className="min-w-0 truncate">
            <Badge tone="neutral">{plan}</Badge>
          </span>
        ) : null}
      </div>
      <span className={`flex shrink-0 items-center gap-1.5 text-xxs uppercase tracking-caps ${TONE_TEXT[tone]}`}>
        <StatusDot tone={tone} pulse={tone === "warn" || tone === "danger"} />
        {status}
      </span>
    </div>
  );
}

// Header for a loaded snapshot: the status follows the tightest quota, or says how old cached data is.
export function SnapshotHeader({
  name,
  plan,
  remaining,
  stale,
  refreshedAt,
}: {
  name: string;
  plan?: string;
  remaining: number[];
  stale: boolean;
  refreshedAt: string;
}) {
  if (stale) return <Header name={name} plan={plan} status={`cached · ${clockTime(refreshedAt)}`} />;
  if (remaining.length === 0) return <Header name={name} plan={plan} status="no data" />;
  const lowest = Math.min(...remaining);
  return <Header name={name} plan={plan} status={statusText(lowest)} tone={toneForRemaining(lowest)} />;
}

// One quota: name and amount left, a bar that drains as it is used, then when it comes back.
export function Meter({
  label,
  remaining,
  value,
  detail,
}: {
  label: string;
  remaining: number;
  value?: string;
  detail?: string;
}) {
  const tone = toneForRemaining(remaining);
  return (
    <div className="flex flex-col gap-1">
      <div className="flex items-baseline justify-between gap-2">
        <span className="truncate text-sm text-ink">{label}</span>
        <span className={`shrink-0 text-md tracking-value ${TONE_TEXT[tone]}`}>
          {value ?? `${Math.round(remaining)}%`}
          <span className="ml-1 text-xxs text-ink-soft">left</span>
        </span>
      </div>
      <Progress value={remaining} tone={tone} />
      {detail ? <span className="text-xxs text-ink-soft">{detail}</span> : null}
    </div>
  );
}

export function Loading({ name }: { name: string }) {
  return (
    <div className="flex flex-col gap-2">
      <Header name={name} status="loading" />
      <Skeleton className="h-4 w-full" />
      <Skeleton className="h-4 w-full" />
    </div>
  );
}

export function Failure({ name, error }: { name: string; error: string }) {
  return (
    <div className="flex flex-col gap-2">
      <Header name={name} status="unavailable" tone="danger" />
      <span className="text-sm text-ink">{error}</span>
    </div>
  );
}
