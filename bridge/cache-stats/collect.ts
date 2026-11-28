import type { UsageSummary } from "./stats.ts";

export type Sub = {
  id: string;
  name: string;
  hit: number;
  reqs: number;
  reqsWithCacheRead: number;
  tokens: number;
  cost: number;
  model?: string;
};

export type Scope = "all" | "main" | "subagents";

export type ScopeStats = UsageSummary & {
  subagents: number;
  subs: Sub[];
};

export type Collected = ScopeStats & {
  sessionID: string;
  sessionIDs: string[];
  title: string;
  updatedAt: number;
  scopes: { main: ScopeStats; subagents: ScopeStats };
};

export function selectScope(stats: Collected, scope: Scope): ScopeStats {
  return scope === "all" ? stats : stats.scopes[scope];
}
