import { readFile } from "node:fs/promises";
import { homedir } from "node:os";
import { join } from "node:path";
import { Plugin } from "@opencode/plugin";
import type { SessionInfo } from "@opencode/client";
import {
  dominantModel,
  hitPct,
  mergeUsage,
  sanitize,
  summarize,
  tokenTotal,
} from "./cache-stats/stats.ts";
import { buildReport } from "./cache-stats/report.ts";
import { Stats } from "./rpc.ts";

type ThroughputRow = {
  ts?: string;
  model?: string;
  sessionID?: string;
  ttft_ms?: number;
  tps?: number;
  latency_ms?: number;
  inputTokens?: number;
  outputTokens?: number;
  reasoningTokens?: number;
  cacheReadTokens?: number;
  cacheWriteTokens?: number;
};

type ThroughputSummary = {
  count: number;
  avgTps: number;
  avgTtft: number;
  avgLatency: number;
  lastTps: number;
  lastTtft: number;
  lastLatency: number;
  records: Array<{
    ts: string;
    model: string;
    tps: number;
    ttft: number;
    latency: number;
    inputTokens: number;
    outputTokens: number;
    cacheReadTokens: number;
  }>;
};

type ServerContext = {
  session: {
    get(input: { sessionID: string }, options?: { signal?: AbortSignal }): Promise<SessionInfo>;
    context(input: { sessionID: string }, options?: { signal?: AbortSignal }): Promise<readonly unknown[]>;
    list(
      input: { parentID: string; limit: number; cursor?: string },
      options?: { signal?: AbortSignal },
    ): Promise<{ data: SessionInfo[]; cursor?: { next?: string | null } }>;
  };
};

function finite(value: unknown): number | undefined {
  return typeof value === "number" && Number.isFinite(value) ? value : undefined;
}

const EMPTY: ThroughputSummary = {
  count: 0,
  avgTps: 0,
  avgTtft: 0,
  avgLatency: 0,
  lastTps: 0,
  lastTtft: 0,
  lastLatency: 0,
  records: [],
};

async function readThroughput(sessionID?: string): Promise<ThroughputSummary> {
  const path = join(homedir(), ".opencode", "throughput.jsonl");
  let text: string;
  try {
    text = await readFile(path, "utf8");
  } catch {
    return EMPTY;
  }

  const rows: ThroughputRow[] = [];
  for (const line of text.split(/\r?\n/)) {
    if (!line.trim()) continue;
    try {
      const row = JSON.parse(line) as ThroughputRow;
      if (finite(row.tps) !== undefined) rows.push(row);
    } catch {
      // Skip partial or corrupt lines; the rest of the history stays usable.
    }
  }

  const filtered = sessionID ? rows.filter((row) => row.sessionID === sessionID) : rows;
  const window = filtered.slice(-30);
  const avg = (key: keyof ThroughputRow) =>
    window.length
      ? window.reduce((sum, row) => sum + (finite(row[key]) ?? 0), 0) / window.length
      : 0;
  const last = window[window.length - 1];

  return {
    count: filtered.length,
    avgTps: avg("tps"),
    avgTtft: avg("ttft_ms"),
    avgLatency: avg("latency_ms"),
    lastTps: finite(last?.tps) ?? 0,
    lastTtft: finite(last?.ttft_ms) ?? 0,
    lastLatency: finite(last?.latency_ms) ?? 0,
    records: window.slice(-8).map((row) => ({
      ts: typeof row.ts === "string" ? row.ts : "",
      model: typeof row.model === "string" ? row.model : "",
      tps: finite(row.tps) ?? 0,
      ttft: finite(row.ttft_ms) ?? 0,
      latency: finite(row.latency_ms) ?? 0,
      inputTokens: finite(row.inputTokens) ?? 0,
      outputTokens: finite(row.outputTokens) ?? 0,
      cacheReadTokens: finite(row.cacheReadTokens) ?? 0,
    })),
  };
}

async function collectServer(ctx: ServerContext, sessionID: string, signal: AbortSignal) {
  const root = await ctx.session.get({ sessionID }, { signal });
  const seen = new Set<string>([sessionID]);
  const rootMessages = await ctx.session.context({ sessionID }, { signal });
  const main = summarize(rootMessages as never[], sessionID);
  const all = summarize([]);
  mergeUsage(all, main);
  const descendants = summarize([]);
  const subs: Array<{
    id: string;
    name: string;
    hit: number;
    reqs: number;
    reqsWithCacheRead: number;
    tokens: number;
    cost: number;
    model?: string;
  }> = [];

  let pending: SessionInfo[] = [root];
  while (pending.length) {
    const next: SessionInfo[] = [];
    for (const info of pending) {
      const children: SessionInfo[] = [];
      let cursor: string | undefined;
      do {
        const page = await ctx.session.list(
          { parentID: info.id, limit: 100, ...(cursor ? { cursor } : {}) },
          { signal },
        );
        children.push(...page.data);
        cursor = page.cursor?.next ?? undefined;
      } while (cursor);

      for (const child of children) {
        if (seen.has(child.id)) continue;
        seen.add(child.id);
        next.push(child);
        const messages = await ctx.session.context({ sessionID: child.id }, { signal });
        const stats = summarize(messages as never[], child.id);
        mergeUsage(descendants, stats);
        mergeUsage(all, stats);
        subs.push({
          id: child.id,
          name: sanitize(child.agent || child.title || child.id),
          hit: hitPct(stats.acc),
          reqs: stats.acc.reqs,
          reqsWithCacheRead: stats.acc.reqsWithCacheRead,
          tokens: tokenTotal(stats.acc),
          cost: stats.acc.cost,
          model: dominantModel(stats.perModel),
        });
      }
    }
    pending = next;
  }

  return {
    ...all,
    sessionID,
    sessionIDs: [...seen],
    title: sanitize(root.title || "session"),
    updatedAt: Date.now(),
    subagents: subs.length,
    subs,
    scopes: {
      main: { ...main, subagents: 0, subs: [] },
      subagents: { ...descendants, subagents: subs.length, subs },
    },
  };
}

export default Plugin.define({
  id: "opencode-rune-stats-bridge",
  async setup(ctx) {
    await ctx.rpc.register(Stats, {
      async cache(input, rpcCtx) {
        const { sessionID } = input as { sessionID?: string };
        if (!sessionID || typeof sessionID !== "string") {
          return rpcCtx.error("unavailable", "sessionID is required", { message: "Missing sessionID" });
        }
        try {
          const stats = await collectServer(ctx as unknown as ServerContext, sessionID, rpcCtx.signal);
          return buildReport(stats, "all", false);
        } catch (error) {
          return rpcCtx.error("unavailable", "Could not read cache stats", {
            message: String(error),
          });
        }
      },
      async throughput(input) {
        const { sessionID } = input as { sessionID?: string };
        return readThroughput(sessionID);
      },
    });
  },
});
