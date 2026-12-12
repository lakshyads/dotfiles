import { useEffect, useState } from "react";
import { resetLine } from "./format";
import { Failure, Loading, Meter, SnapshotHeader } from "./meter";
import { fetchQuota, getCachedQuota, subscribeQuota, type QuotaResult } from "./store";

function sectionLabel(name: string, models: string[]): string {
  if (models.length > 0 && models.every((model) => /claude/i.test(model))) return "claude";
  if (models.length > 0 && models.every((model) => /gemini/i.test(model))) return "gemini";
  if (/gemini/i.test(name)) return "gemini";
  return name.replace(/\s+models$/i, "").toLowerCase();
}

export function GeminiQuotaView() {
  const [result, setResult] = useState<QuotaResult | undefined>(getCachedQuota());

  useEffect(() => {
    const unsubscribe = subscribeQuota(() => setResult(getCachedQuota()));
    if (!getCachedQuota()) void fetchQuota();
    return unsubscribe;
  }, []);

  if (!result) return <Loading name="antigravity" />;
  if (!result.ok) return <Failure name="antigravity" error={result.error} />;

  const { data } = result;
  const buckets = data.groups.flatMap((group) => group.buckets);

  return (
    <div className="flex flex-col gap-3">
      <SnapshotHeader
        name="antigravity"
        plan={data.plan}
        remaining={buckets.map((bucket) => bucket.percentRemaining)}
        stale={data.stale}
        refreshedAt={data.refreshedAt}
      />
      {data.groups.map((group) => (
        <div key={group.name} className="flex flex-col gap-2">
          <span className="truncate text-xxs uppercase tracking-caps text-ink-label" title={group.models.join(" · ")}>
            {sectionLabel(group.name, group.models)} models
          </span>
          {group.buckets.map((bucket) => (
            <Meter
              key={bucket.id}
              label={bucket.window === "5h" ? "5-hour session" : bucket.label}
              remaining={bucket.percentRemaining}
              detail={resetLine(bucket.resetAt, bucket.resetText)}
            />
          ))}
        </div>
      ))}
    </div>
  );
}
