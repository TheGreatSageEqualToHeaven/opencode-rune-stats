--!strict
local plugin = require("@opencode/plugin")
local ui = require("@opencode/ui")

type State = {
	cache: any?,
	throughput: any?,
	error: string?,
	loading: boolean,
	busy: boolean,
}

-- Frozen styles: decoded once by the host, then copied per node.
local S = table.freeze({
	title = table.freeze({ size = 16, weight = "semibold", color = "text-strong" }),
	sub = table.freeze({ size = 11, color = "text-weaker" }),
	section = table.freeze({ size = 10, weight = "semibold", color = "text-weaker", tracking = 0.6 }),
	label = table.freeze({ size = 12, color = "text-weak", truncate = true }),
	value = table.freeze({ size = 12, weight = "semibold", color = "text-base", tabular = true }),
	card = table.freeze({ fill = "surface-1", radius = 10, pad = 12, gap = 6 }),
	mini = table.freeze({ fill = "surface-1", radius = 8, pad = 8, gap = 2, grow = 1 }),
	row = table.freeze({ w = "full", gap = 8 }),
	tile = table.freeze({ h = 8, grow = 1, radius = 2, minW = 2 }),
})

local function pct(value: any): string
	if type(value) ~= "number" or value < 0 then return "n/a" end
	return string.format("%.1f%%", value)
end

local function compact(value: any): string
	if type(value) ~= "number" or value < 0 then return "—" end
	if value >= 1_000_000 then return string.format("%.1fM", value / 1_000_000) end
	if value >= 1_000 then return string.format("%.1fK", value / 1_000) end
	return tostring(math.floor(value + 0.5))
end

local function money(value: any): string
	if type(value) ~= "number" then return "—" end
	if value == 0 then return "$0" end
	if value < 0.01 then return string.format("$%.5f", value) end
	return string.format("$%.2f", value)
end

local function seconds(ms: any): string
	if type(ms) ~= "number" then return "—" end
	return string.format("%.1f s", ms / 1000)
end

local function clamp(value: any): number
	if type(value) ~= "number" then return 0 end
	if value < 0 then return 0 end
	if value > 100 then return 100 end
	return value
end

local function hitColor(value: any): string
	if type(value) ~= "number" then return "status-info" end
	if value >= 90 then return "status-success" end
	if value >= 70 then return "status-info" end
	if value >= 40 then return "status-warning" end
	return "status-danger"
end

local function hitTone(value: any): string
	if type(value) ~= "number" then return "accent" end
	if value >= 90 then return "success" end
	if value >= 70 then return "accent" end
	if value >= 40 then return "warning" end
	return "danger"
end

local function meter(percentage: number, color: string)
	local tiles = {}
	local filled = math.floor((percentage / 100) * 20 + 0.5)
	for i = 1, 20 do
		table.insert(tiles, ui.box(S.tile, { fill = i <= filled and color or "surface-3" }))
	end
	return tiles
end

local function sparkline(records: any?)
	local list = type(records) == "table" and records or {}
	local count = #list
	local max = 1
	for _, record in ipairs(list) do
		local value = tonumber(record.tps) or 0
		if value > max then max = value end
	end
	if count == 0 then
		return ui.text("No samples yet", S.sub)
	end
	local bars = {}
	for i, record in ipairs(list) do
		local value = tonumber(record.tps) or 0
		local height = math.max(4, math.floor(32 * value / max))
		table.insert(bars, ui.box({
			h = height,
			minW = 2,
			grow = 1,
			radius = 2,
			fill = i == count and "status-success" or "status-info",
		}))
	end
	return ui.col({ w = "full", h = 36, justify = "end", gap = 4 }, {
		ui.row({ w = "full", gap = 3, align = "end" }, bars),
		ui.divider({ w = "full" }),
	})
end

return plugin.defineWindow(function(ctx)
	local server = ctx:GetService("Server")
	local sessions = ctx:GetService("Sessions")
	local changed = ctx:CreateSignal()

	local state: State = {
		cache = nil,
		throughput = nil,
		error = nil,
		loading = true,
		busy = false,
	}

	local function load()
		if state.busy then return end
		state.busy = true
		state.loading = true
		state.error = nil
		changed:Fire()

		if not server:IsLocal() then
			state.error = "OpenCode Rune Stats needs the local OpenCode server."
			state.loading = false
			state.busy = false
			changed:Fire()
			return
		end

		local session = sessions:Routed()
		local sessionID = session and session.id or nil
		if not sessionID then
			state.error = "Open a session to see its stats."
			state.loading = false
			state.busy = false
			changed:Fire()
			return
		end

		local cacheResponse = server:RequestAsync("POST", "/api/rpc/opencode-rune-stats/cache", { input = { sessionID = sessionID } })
		if cacheResponse.ok and type(cacheResponse.json) == "table" and type(cacheResponse.json.output) == "table" then
			state.cache = cacheResponse.json.output
		else
			state.cache = nil
			state.error = cacheResponse.error or ("Cache stats HTTP " .. tostring(cacheResponse.status))
		end

		local throughputResponse = server:RequestAsync("POST", "/api/rpc/opencode-rune-stats/throughput", { input = { sessionID = sessionID } })
		if throughputResponse.ok and type(throughputResponse.json) == "table" and type(throughputResponse.json.output) == "table" then
			state.throughput = throughputResponse.json.output
		elseif not state.error then
			state.error = throughputResponse.error or ("Throughput HTTP " .. tostring(throughputResponse.status))
		end

		state.loading = false
		state.busy = false
		changed:Fire()
	end

	ctx:AddPanel({
		id = "stats",
		title = "Stats",
		description = "Cache hits and model throughput for this session",
		order = 100,
		width = 280,
		render = function(view, _props)
			return view:Memo("opencode-rune-stats", changed:Version(), function()
				local children = {}
				local cache = state.cache
				local throughput = state.throughput
				local assistant = cache and type(cache.assistant) == "table" and cache.assistant or {}
				local hit = assistant.hitPercent
				local tone = hitTone(hit)
				local ink = hitColor(hit)
				local percentage = clamp(hit)

				local function row(label: string, text: string, color: string?)
					table.insert(children, ui.row(S.row, {
						ui.text(label, S.label, { grow = 1 }),
						ui.text(text, S.value, { color = color or "text-base" }),
					}))
				end

				local function section(title: string, trailing: any?)
					table.insert(children, ui.divider({ mt = 10, mb = 6 }))
					local heading = { ui.text(title, S.section) }
					if trailing then table.insert(heading, trailing) end
					table.insert(children, ui.row({ w = "full", align = "center", justify = "between" }, heading))
				end

				local function mini(label: string, text: string, numeric: number, color: string?)
					return ui.row(S.mini, {
						ui.text(label, S.section),
						ui.metric({ value = numeric, text = text, size = 16, weight = "semibold", color = color or "text-strong" }),
					})
				end

				-- Header
				table.insert(children, ui.row({ w = "full", align = "center", justify = "between", gap = 8 }, {
					ui.col({ gap = 2, grow = 1 }, {
						ui.text("OpenCode Rune Stats", S.title),
						ui.text("Session + subagents · local", S.sub),
					}),
					ui.pill({ text = state.busy and "SYNC" or "LIVE", tone = state.busy and "accent" or "success" }),
				}))
				table.insert(children, ui.divider({ mt = 10 }))

				if state.error then
					table.insert(children, ui.box({
						fill = "surface-2",
						border = "status-danger",
						borderWidth = 1,
						radius = 8,
						pad = 10,
						mt = 8,
					}, {
						ui.text(state.error, { size = 12, color = "status-danger", wrap = true }),
					}))
				end
				if state.loading and not cache then
					table.insert(children, ui.shimmer("Loading stats…", { color = "text-weak", mt = 8 }))
				end

				if cache then
					-- Hero: cache-hit ring + segmented meter
					table.insert(children, ui.col(S.card, {
						ui.row({ w = "full", gap = 12, align = "center" }, {
							ui.progressCircle({
								percentage = percentage,
								appearance = "indicator",
								size = 42,
								strokeWidth = 3,
								track = "surface-4",
								progress = ink,
							}),
							ui.col({ gap = 2, grow = 1 }, {
								ui.text("CACHE HIT", S.section),
								ui.metric({ value = percentage, text = pct(hit), size = 26, weight = "semibold", color = ink }),
								ui.text(tostring(assistant.reqs or 0) .. " recorded requests", S.sub),
							}),
						}),
						ui.row({ w = "full", gap = 4, mt = 12 }, meter(percentage, ink)),
					}))

					-- Three compact cards
					table.insert(children, ui.row({ w = "full", gap = 8, mt = 8 }, {
						mini("TOKENS", compact(assistant.totalTokens), tonumber(assistant.totalTokens) or 0),
						mini("REQUESTS", tostring(assistant.reqs or 0), tonumber(assistant.reqs) or 0),
						mini("OUTPUT", compact(assistant.output), tonumber(assistant.output) or 0),
					}))

					section("TOKEN BREAKDOWN")
					row("Fresh input", compact(assistant.input))
					row("Cache read", compact(assistant.cacheRead), "status-info")
					row("Reasoning", compact(assistant.reasoning))
					row("Recorded cost", money(assistant.cost))

					if type(cache.models) == "table" and #cache.models > 0 then
						section("MODELS", ui.badge({ text = (#cache.models == 1 and "1 model" or (#cache.models .. " models")) }))
						for index, model in ipairs(cache.models) do
							if index > 5 then break end
							local name = model.model or "unknown"
							local short = string.match(name, "([^/]+)$") or name
							table.insert(children, ui.row({
								w = "full",
								gap = 8,
								pad = 6,
								radius = 6,
								hover = "surface-hover",
							}, {
								ui.pill({ text = pct(model.hitPercent), tone = hitTone(model.hitPercent) }),
								ui.text(short, S.label, { grow = 1 }),
								ui.text(compact(model.totalTokens) .. " tok", S.value),
							}))
						end
					end
				end

				if throughput and (tonumber(throughput.count) or 0) > 0 then
					section("THROUGHPUT", ui.badge({ text = tostring(throughput.count) .. " reqs" }))
					local avg = tonumber(throughput.avgTps) or 0
					local last = tonumber(throughput.lastTps) or 0
					table.insert(children, ui.col(S.card, {
						ui.row({ w = "full", justify = "between", align = "end" }, {
							ui.col({ gap = 2 }, {
								ui.text("AVG TPS", S.section),
								ui.metric({ value = avg, text = string.format("%.1f", avg), size = 24, weight = "semibold", color = "status-success" }),
							}),
							ui.col({ gap = 2, align = "end" }, {
								ui.text("LAST", S.section),
								ui.text(string.format("%.1f", last), { size = 15, weight = "semibold", tabular = true, color = "text-base" }),
							}),
						}),
						sparkline(throughput.records),
						ui.row({ w = "full", justify = "between", mt = 2 }, {
							ui.text("TTFT " .. seconds(throughput.avgTtft), S.sub),
							ui.text("lat " .. seconds(throughput.avgLatency), S.sub),
						}),
					}))
				elseif throughput then
					section("THROUGHPUT")
					table.insert(children, ui.text("No throughput samples for this session yet.", S.sub))
				end

				table.insert(children, ui.button({
					text = state.busy and "Refreshing…" or "Refresh",
					variant = "ghost",
					w = "full",
					mt = 12,
					loading = state.busy,
					onPress = view:Handler(function()
						task.spawn(load)
					end),
				}))

				return ui.col({ w = "full", h = "full", pad = 14, gap = 6, fill = "bg-weak", scrollY = true }, children)
			end)
		end,
	})

	ctx:AddCommand({
		id = "refresh",
		title = "Refresh OpenCode Rune Stats",
		description = "Reload cache and throughput stats for this session.",
		group = "OpenCode Rune Stats",
		requiresSession = true,
		slash = { name = "runestats" },
		run = function()
			task.spawn(load)
		end,
	})

	local stepConnection = server:OnEvent("session.step."):Connect(function()
		task.defer(load)
	end)
	local usageConnection = server:OnEvent("session.usage.updated"):Connect(function()
		task.defer(load)
	end)
	local routedConnection = sessions.RoutedChanged:Connect(function()
		task.defer(load)
	end)
	local connectedConnection = server.Connected:Connect(function(connected)
		if connected then task.defer(load) end
	end)

	ctx.Disposing:Connect(function()
		stepConnection:Disconnect()
		usageConnection:Disconnect()
		routedConnection:Disconnect()
		connectedConnection:Disconnect()
	end)

	task.spawn(load)
end)
