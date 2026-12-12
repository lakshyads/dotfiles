export type Tone = "live" | "warn" | "danger";

export function toneForRemaining(remaining: number): Tone {
  if (remaining <= 10) return "danger";
  if (remaining <= 30) return "warn";
  return "live";
}

export function percentLeft(percentUsed: number): number {
  return Math.min(100, Math.max(0, 100 - percentUsed));
}

export function statusText(remaining: number): string {
  if (remaining <= 0) return "limit reached";
  if (remaining <= 10) return "almost out";
  if (remaining <= 30) return "running low";
  return "ok";
}

export function formatUsd(amount: number, currency = "USD"): string {
  return `${currency === "USD" ? "$" : `${currency} `}${amount.toFixed(2)}`;
}

export function clockTime(at?: string): string | undefined {
  const ms = at ? Date.parse(at) : NaN;
  if (Number.isNaN(ms)) return undefined;
  const date = new Date(ms);
  const time = new Intl.DateTimeFormat(undefined, { hour: "numeric", minute: "2-digit" }).format(date);
  if (date.toDateString() === new Date().toDateString()) return `today ${time}`;
  const withinWeek = Math.abs(ms - Date.now()) < 6 * 24 * 60 * 60 * 1000;
  const day = new Intl.DateTimeFormat(
    undefined,
    withinWeek ? { weekday: "short" } : { month: "short", day: "numeric" },
  ).format(date);
  return `${day} ${time}`;
}

export function resetLine(resetAt?: string, resetText?: string): string | undefined {
  const ms = resetAt ? Date.parse(resetAt) : NaN;
  if (Number.isNaN(ms)) return resetText;
  const diff = ms - Date.now();
  if (diff <= 0) return "resetting now";
  // Round up to the minute so a reset never reads as sooner than it is.
  const totalMinutes = Math.ceil(diff / 60_000);
  const hours = Math.floor(totalMinutes / 60);
  const days = Math.floor(hours / 24);
  const wait = days > 0 ? `${days}d ${hours % 24}h` : hours > 0 ? `${hours}h ${totalMinutes % 60}m` : `${totalMinutes}m`;
  return `resets in ${wait} · ${clockTime(resetAt)}`;
}
