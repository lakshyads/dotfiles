import type { BabyMenuLayoutProps } from "@babymenu/contracts";

const QUOTA_GRID = ["codex-quota", "claude-code-quota", "cursor-quota", "gemini-quota"];

export default function Layout({ widgets, renderWidget }: BabyMenuLayoutProps) {
  const present = new Set(widgets.map((widget) => widget.id));
  const grid = QUOTA_GRID.filter((id) => present.has(id));
  const rest = widgets.filter((widget) => !QUOTA_GRID.includes(widget.id));

  return (
    <div className="flex w-[840px] flex-col gap-4 p-3">
      <div className="grid grid-cols-2 gap-x-6 gap-y-4">
        {grid.map((id) => (
          <div key={id} className="min-w-0">
            {renderWidget(id)}
          </div>
        ))}
      </div>
      {rest.map((widget) => (
        <div key={widget.id} className="min-w-0">
          {renderWidget(widget.id)}
        </div>
      ))}
    </div>
  );
}
