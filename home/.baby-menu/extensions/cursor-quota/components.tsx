import { useEffect, useState } from "react";
import { formatUsd, percentLeft, resetLine } from "./format";
import { Failure, Loading, Meter, SnapshotHeader } from "./meter";
import { fetchQuota, getCachedQuota, subscribeQuota, type QuotaResult } from "./store";

export function CursorQuotaView() {
  const [result, setResult] = useState<QuotaResult | undefined>(getCachedQuota());

  useEffect(() => {
    const unsubscribe = subscribeQuota(() => setResult(getCachedQuota()));
    if (!getCachedQuota()) void fetchQuota();
    return unsubscribe;
  }, []);

  if (!result) return <Loading name="cursor" />;
  if (!result.ok) return <Failure name="cursor" error={result.error} />;

  const { data } = result;
  const { onDemand } = data;
  const used = [...data.windows.map((item) => item.percentUsed), ...(onDemand ? [onDemand.percentUsed] : [])];

  return (
    <div className="flex flex-col gap-3">
      <SnapshotHeader
        name="cursor"
        plan={data.plan}
        remaining={used.map(percentLeft)}
        stale={data.stale}
        refreshedAt={data.refreshedAt}
      />
      {data.windows.map((item) => (
        <Meter
          key={item.id}
          label={item.label}
          remaining={percentLeft(item.percentUsed)}
          detail={resetLine(item.resetAt)}
        />
      ))}
      {onDemand ? (
        <Meter
          label="on-demand spend"
          remaining={percentLeft(onDemand.percentUsed)}
          value={formatUsd(Math.max(0, onDemand.limitCents - onDemand.usedCents) / 100)}
          detail={[
            `${formatUsd(onDemand.usedCents / 100)} of ${formatUsd(onDemand.limitCents / 100)} spent`,
            resetLine(data.resetAt),
          ]
            .filter(Boolean)
            .join(" · ")}
        />
      ) : null}
    </div>
  );
}
