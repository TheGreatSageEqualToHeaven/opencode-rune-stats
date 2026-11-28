import { hitPct, tokenTotal, type Acc } from "./stats.ts";
import { selectScope, type Collected, type Scope } from "./collect.ts";

function usage(acc: Acc) {
  const hit = hitPct(acc);
  return { ...acc, totalTokens: tokenTotal(acc), hitPercent: hit < 0 ? null : hit };
}

export function buildReport(stats: Collected, scope: Scope, stale = false) {
  const selected = selectScope(stats, scope);
  return {
    version: 1,
    session: { id: stats.sessionID, title: stats.title },
    scope,
    capturedAt: new Date(stats.updatedAt).toISOString(),
    stale,
    currency: "USD",
    assistant: usage(selected.acc),
    compaction: usage(selected.compaction),
    recordedCost: selected.acc.cost + selected.compaction.cost,
    models: [...selected.perModel].sort(([a], [b]) => a.localeCompare(b)).map(([model, acc]) => ({ model, ...usage(acc) })),
    recent: selected.recent.map(({ id, sessionID, at, model, usage: acc }) => ({ id, sessionID, at, model, ...usage(acc) })),
    subagents: selected.subs.map((sub) => ({ ...sub, hit: sub.hit < 0 ? null : sub.hit })),
  };
}
