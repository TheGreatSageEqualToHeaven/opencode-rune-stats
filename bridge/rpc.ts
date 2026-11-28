import { Rpc } from "@opencode/plugin/rpc";

const anyObject = { type: "object", additionalProperties: true } as const;

export const Stats = Rpc.define({
  id: "opencode-rune-stats",
  methods: {
    cache: {
      input: {
        type: "object",
        properties: { sessionID: { type: "string" } },
        required: ["sessionID"],
        additionalProperties: false,
      },
      output: {
        type: "object",
        properties: {
          version: { type: "number" },
          session: {
            type: "object",
            properties: { id: { type: "string" }, title: { type: "string" } },
            required: ["id", "title"],
          },
          scope: { type: "string" },
          capturedAt: { type: "string" },
          stale: { type: "boolean" },
          currency: { type: "string" },
          assistant: anyObject,
          compaction: anyObject,
          recordedCost: { type: "number" },
          models: { type: "array", items: anyObject },
          recent: { type: "array", items: anyObject },
          subagents: { type: "array", items: anyObject },
        },
        required: [
          "version", "session", "scope", "capturedAt", "stale", "currency",
          "assistant", "compaction", "recordedCost", "models", "recent", "subagents",
        ],
      },
      errors: {
        unavailable: {
          type: "object",
          properties: { message: { type: "string" } },
          required: ["message"],
        },
      },
    },
    throughput: {
      input: {
        type: "object",
        properties: { sessionID: { type: "string" } },
        additionalProperties: false,
      },
      output: {
        type: "object",
        properties: {
          count: { type: "number" },
          avgTps: { type: "number" },
          avgTtft: { type: "number" },
          avgLatency: { type: "number" },
          lastTps: { type: "number" },
          lastTtft: { type: "number" },
          lastLatency: { type: "number" },
          records: {
            type: "array",
            items: {
              type: "object",
              properties: {
                ts: { type: "string" },
                model: { type: "string" },
                tps: { type: "number" },
                ttft: { type: "number" },
                latency: { type: "number" },
                inputTokens: { type: "number" },
                outputTokens: { type: "number" },
                cacheReadTokens: { type: "number" },
              },
              required: ["ts", "model", "tps", "ttft", "latency", "inputTokens", "outputTokens", "cacheReadTokens"],
            },
          },
        },
        required: ["count", "avgTps", "avgTtft", "avgLatency", "lastTps", "lastTtft", "lastLatency", "records"],
      },
    },
  },
  events: {},
});
