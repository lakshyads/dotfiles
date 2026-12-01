import type { RefreshableBabyMenuWidget } from "@babymenu/contracts";
import { GeminiQuotaView } from "./components";
import { fetchQuota } from "./store";

export const geminiQuotaWidget: RefreshableBabyMenuWidget = {
  id: "gemini-quota",
  title: "antigravity quota",
  viewRefreshIntervalMs: 5 * 60 * 1000,
  refreshView: () => fetchQuota(),
  render: () => <GeminiQuotaView />,
};
