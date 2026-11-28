# OpenCode Rune Stats 0.1.0

A native stats panel for OpenCode Rune. It shows cache-hit rate, token breakdown, model usage, and throughput (TPS / TTFT / latency) for the routed session and its subagents.

## Contents

- `opencode-rune-stats/` — Rune Luau window plugin (`plugin.toml`, `init.luau`), contract 1.13.
- `bridge/` — OpenCode server plugin exposing RPC `opencode-rune-stats`. It includes its own vendored cache-stat helpers in `bridge/cache-stats/`, so it does **not** require the separate cache-stats plugin to be installed.

## Requirements

- OpenCode server with plugin RPC support (developed against v2.1.3).
- OpenCode Rune dev build with Luau plugin contract 1.x.
- `opencode-v2-throughput` (or another writer of `~/.opencode/throughput.jsonl`) for the throughput section. Without it, the cache section still works and throughput shows "No throughput samples".

## Install

### 1. Server bridge

Copy `bridge/` to:

`
~/.config/opencode/plugins/opencode-rune-stats-bridge/
`

Then add the local plugin to the `plugins` array in `~/.config/opencode/opencode.json(c)`:

```jsonc
{
  "plugins": [
    "./plugins/opencode-rune-stats-bridge"
  ]
}
```

Restart the background service if it does not pick it up:

```
opencode service restart
opencode plugin list
```

### 2. Rune panel

Copy `opencode-rune-stats/` to:

`
%APPDATA%\rune-opencode\plugins\opencode-rune-stats\
`

In Rune, accept the trust prompt if shown, then use **Settings › Extensions › Plugins → Reload** (or restart Rune).

## Use

- Open the **Stats** tab in the session sidebar.
- Run `/runestats` or the Palette command **Refresh OpenCode Rune Stats**.
- The panel refreshes automatically on session step / usage events and when the routed session changes.

## Notes

- The panel is local-only: it refuses to load against a remote OpenCode server.
- No model usage is generated unless the RPC endpoints are queried by the panel.
- Editing `init.luau` changes its hash, so Rune will ask for trust again on the next reload.
