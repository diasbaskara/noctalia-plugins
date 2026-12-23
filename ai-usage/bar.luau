--!nonstrict
-- Bar capsule. Lists the configured providers side by side: one chip per
-- provider with its usage gauge. A provider that errored shows `!`;
-- a provider the report does not list is skipped.

-- Provider ids may carry a `custom:` prefix for custom entries and `@account`
-- suffixes for named accounts. Aliases resolve to the canonical id the display
-- tables use.
local PROVIDER_ALIASES = {
    ["grok-build"] = "cursor", ["grok_build"] = "cursor", ["grokbuild"] = "cursor",
    ["omp-pass"] = "stencil", ["omp_pass"] = "stencil", ["omppass"] = "stencil",
    ["omp"] = "stencil", ["stencil-cloud"] = "stencil",
    ["command-code"] = "commandcode", ["command_code"] = "commandcode",
    ["command-code-ai"] = "commandcode", ["command_code_ai"] = "commandcode",
    ["commandcode-ai"] = "commandcode", ["commandcode_ai"] = "commandcode",
    ["chatgpt"] = "openai", ["chat-gpt"] = "openai", ["chat_gpt"] = "openai",
    ["codex"] = "openai", ["openai-codex"] = "openai", ["openai_codex"] = "openai",
    ["gpt"] = "openai",
    ["vercel-token-pass"] = "vercel", ["vercel_token_pass"] = "vercel",
    ["token-pass"] = "vercel", ["tokenpass"] = "vercel",
    ["vercel-ai-gateway"] = "vercel", ["vercel_ai_gateway"] = "vercel",
    ["x"] = "x-subscription", ["xsub"] = "x-subscription",
    ["x-sub"] = "x-subscription", ["xsubscription"] = "x-subscription",
    ["x_subscription"] = "x-subscription",
    ["x-account"] = "x-subscription", ["x_account"] = "x-subscription",
    ["single-x-account"] = "x-subscription", ["single_x_account"] = "x-subscription",
    ["x-premium"] = "x-subscription",
}

local function baseProvider(id)
    local base = tostring(id or ""):match("^[^@]+") or ""
    base = base:gsub("^custom:", ""):lower()
    return PROVIDER_ALIASES[base] or base
end

local DEFAULT_VENDORS = {
    "anthropic", "cursor", "supergrok", "opencode-go", "grokbot",
    "stencil", "commandcode", "vercel", "x-subscription", "openai",
}

local function parseVendors(raw)
    local out, seen = {}, {}
    local function add(value)
        local id = baseProvider(noctalia.string.trim(tostring(value or "")))
        if id ~= "" and not seen[id] then
            seen[id] = true
            out[#out + 1] = id
        end
    end
    if type(raw) == "table" then
        for _, value in ipairs(raw) do add(value) end
    elseif type(raw) == "string" then
        -- Accept a legacy comma-separated string from older widget configs.
        for part in raw:gmatch("[^,%s]+") do add(part) end
    end
    if #out == 0 then
        for _, value in ipairs(DEFAULT_VENDORS) do out[#out + 1] = value end
    end
    return out
end

local vendors = parseVendors(noctalia.getConfig("vendors"))
local showGlyph = noctalia.getConfig("show_glyph") ~= false
local showReset = noctalia.getConfig("show_reset") ~= false

local GLYPHS = {
    anthropic = "asterisk-simple",
    openai = "brand-openai",
    copilot = "brand-github-copilot",
    cursor = "cursor-text",
    grok = "brand-x",
    supergrok = "brand-x",
    ["opencode-go"] = "code",
    zai = "bolt",
    openrouter = "route",
    deepseek = "fish",
    kimi = "moon",
    grokbot = "brand-x",
    stencil = "pencil",
    commandcode = "command",
    vercel = "brand-vercel",
    ["x-subscription"] = "brand-x",
}

-- Providers with real brand SVGs in assets/icons/ (white for dark themes,
-- dark for light ones, like the tailscale logo pair). Anything else falls back to a
-- Tabler glyph.
local ICONS = {
    anthropic = true, openai = true, copilot = true, cursor = true,
    grok = true, supergrok = true, ["opencode-go"] = true,
    openrouter = true, deepseek = true, kimi = true,
    grokbot = true, stencil = true, commandcode = true, vercel = true,
    ["x-subscription"] = true,
}

local ICON_EXT = { grokbot = "png", grok = "png", anthropic = "png" }
local ICON_FILE = { supergrok = "grok", commandcode = "command-code", cursor = "grokbuild" }

local function providerMark(wanted, size, color)
    if ICONS[wanted] then
        return ui.image({
            path = "assets/icons/" .. (ICON_FILE[wanted] or wanted) .. (noctalia.isDarkMode() and "" or "-light") .. "." .. (ICON_EXT[ICON_FILE[wanted] or wanted] or "svg"),
            width = size, height = size, fit = "contain",
        })
    end
    return ui.glyph({ name = GLYPHS[wanted] or "brain", size = size, color = color })
end

local report = nil
local failed = false

local DISPLAY_NAMES = {
    ["opencode-go"] = "OpenCode",
    -- The subscription; [grok] (API prepaid dollars) is a separate billing
    -- product and stays disabled without a management key.
    ["supergrok"] = "Grok",
    -- Stencil's omp pass subscription.
    stencil = "omp pass",
    commandcode = "Command Code",
    -- Vercel Token Pass.
    vercel = "Vercel Token Pass",
    -- The single-account X Subscription (Grok, Grok Build, and X).
    ["x-subscription"] = "X Subscription",
    -- Cursor's coding products were renamed to Grok Build.
    cursor = "Grok Build",
}

local function displayName(entry)
    local id = baseProvider(entry.id)
    if DISPLAY_NAMES[id] ~= nil then return DISPLAY_NAMES[id] end
    return tostring(entry.display_name or entry.id)
end

local function findEntry(wanted)
    if type(report) ~= "table" or type(report.entries) ~= "table" then return nil end
    local target = baseProvider(wanted)
    for _, entry in ipairs(report.entries) do
        if type(entry) == "table" and baseProvider(entry.id) == target then
            return entry
        end
    end
    return nil
end

local function headline(entry)
    local metrics = type(entry.metrics) == "table" and entry.metrics or {}
    for _, m in ipairs(metrics) do
        if type(m) == "table" then return m end
    end
    return nil
end

-- "2026-10-05T10:09:59Z" -> countdown text. UTC stamps vs local os.time.
local function countdown(resetAt)
    if type(resetAt) ~= "string" then return "" end
    local y, mo, d, h, mi, s = resetAt:match("^(%d+)%-(%d+)%-(%d+)T(%d+):(%d+):(%d+)")
    if y == nil then return "" end
    local asLocal = os.time({
        year = tonumber(y), month = tonumber(mo), day = tonumber(d),
        hour = tonumber(h), min = tonumber(mi), sec = tonumber(s),
    })
    local utc = os.date("!*t", asLocal)
    utc.isdst = nil
    local at = asLocal + (asLocal - os.time(utc))
    local left = at - os.time()
    if left <= 0 then return "now" end
    local mins = math.floor(left / 60)
    local days = math.floor(mins / 1440)
    local hours = math.floor((mins % 1440) / 60)
    local rest = mins % 60
    if days > 0 then return string.format("%dd %dh", days, hours) end
    if hours > 0 then return string.format("%dh %dm", hours, rest) end
    return string.format("%dm", rest)
end

-- "2026-10-05T10:09:59Z" -> epoch seconds. Duplicated from the panel on
-- purpose: the entries are separate runtimes, so a shared module would only
-- add a file to keep in sync.
local function epochOf(resetAt)
    if type(resetAt) ~= "string" then return nil end
    local y, mo, d, h, mi, s = resetAt:match("^(%d+)%-(%d+)%-(%d+)T(%d+):(%d+):(%d+)")
    if y == nil then return nil end
    local asLocal = os.time({
        year = tonumber(y), month = tonumber(mo), day = tonumber(d),
        hour = tonumber(h), min = tonumber(mi), sec = tonumber(s),
    })
    local utc = os.date("!*t", asLocal)
    utc.isdst = nil
    return asLocal + (asLocal - os.time(utc))
end

local DAY_SECS = 86400
local HOUR_SECS = 3600

-- Shared time-window caps (session/hourly, weekly, monthly) gate the whole
-- provider when exhausted. Model-specific pools ("Cursor Models", "Other
-- Models") are independent; only one usable pool is needed.
local function metricKind(m)
    local label = tostring(m.label or ""):lower()
    if label:find("month", 1, true) then return "monthly" end
    if label:find("week", 1, true) or label:find("7d", 1, true) then return "weekly" end
    if label:find("hour", 1, true) or label:find("session", 1, true)
        or label:find("rolling", 1, true) or label:find("5h", 1, true)
        or label:find("day", 1, true) then
        return "short"
    end
    return "pool"
end

local function metricDuration(m)
    local secs = tonumber(m.window_secs)
    if secs ~= nil and secs > 0 then return secs end
    local kind = metricKind(m)
    if kind == "monthly" then return 30 * DAY_SECS end
    if kind == "weekly" then return 7 * DAY_SECS end
    if kind == "short" then return 5 * HOUR_SECS end
    return nil
end

-- Fraction of the window still left. Normalising by window length compares
-- hourly, weekly and monthly limits fairly: a monthly cap 85% through its
-- cycle is more urgent than a 5h window that just reset.
local function metricUrgency(m)
    local at = epochOf(m.reset_at)
    if at == nil then return nil end
    local duration = metricDuration(m)
    if duration == nil or duration <= 0 then return nil end
    local left = at - os.time()
    if left < 0 then left = 0 end
    return left / duration
end

local function providerSummary(entry)
    if type(entry) ~= "table" or entry.status == "error" then
        return { state = "error" }
    end
    local metrics = type(entry.metrics) == "table" and entry.metrics or {}
    if #metrics == 0 then return { state = "error" } end

    local blocked = false
    local hasPool, poolUsable = false, false
    for _, m in ipairs(metrics) do
        if type(m) == "table" then
            local pct = tonumber(m.percent) or 0
            if metricKind(m) == "pool" then
                hasPool = true
                if pct < 100 then poolUsable = true end
            elseif pct >= 100 then
                blocked = true
            end
        end
    end
    if blocked or (hasPool and not poolUsable) then
        local recovery, blockingMetric
        for _, m in ipairs(metrics) do
            if type(m) == "table" and (tonumber(m.percent) or 0) >= 100 then
                local at = epochOf(m.reset_at)
                if blockingMetric == nil
                    or (at ~= nil and (recovery == nil or at > recovery)) then
                    blockingMetric = m
                    if at ~= nil then recovery = at end
                end
            end
        end
        return { state = "blocked", recovery = recovery, metric = blockingMetric }
    end

    local bestMetric, bestUrgency, bestPercent
    for _, m in ipairs(metrics) do
        if type(m) == "table" then
            local pct = tonumber(m.percent) or 0
            if pct < 100 then
                local urgency = metricUrgency(m) or 2.0
                if bestMetric == nil
                    or urgency < bestUrgency - 1e-9
                    or (math.abs(urgency - bestUrgency) <= 1e-9 and pct < bestPercent) then
                    bestMetric, bestUrgency, bestPercent = m, urgency, pct
                end
            end
        end
    end
    if bestMetric == nil then return { state = "error" } end
    return {
        state = "usable", metric = bestMetric,
        urgency = bestUrgency, percent = bestPercent,
    }
end

local function summaryOrder(summary)
    if summary.state == "usable" then return 1 end
    if summary.state == "blocked" then return 2 end
    return 3
end

local function compareRanked(a, b)
    local oa, ob = summaryOrder(a.summary), summaryOrder(b.summary)
    if oa ~= ob then return oa < ob end
    if a.summary.state == "usable" then
        if math.abs(a.summary.urgency - b.summary.urgency) > 1e-9 then
            return a.summary.urgency < b.summary.urgency
        end
        if a.summary.percent ~= b.summary.percent then
            return a.summary.percent < b.summary.percent
        end
    elseif a.summary.state == "blocked" then
        local ra, rb = a.summary.recovery, b.summary.recovery
        if ra ~= nil and rb ~= nil then
            if ra ~= rb then return ra < rb end
        elseif ra ~= nil then return true
        elseif rb ~= nil then return false end
    end
    return a.index < b.index
end

-- Native tooltips accept text only. Reserve five cells for the meter and
-- keep the last cell open until the quota is actually exhausted.
local function meter(fraction)
    local units = math.floor(fraction * 40 + 0.5)
    if fraction > 0 and fraction < 1 then units = math.max(1, math.min(39, units)) end
    local full = math.floor(units / 8)
    local partial = ({ "", "▏", "▎", "▍", "▌", "▋", "▊", "▉" })[units % 8 + 1]
    return string.rep("█", full) .. partial .. string.rep("░", 5 - math.ceil(units / 8))
end

local function chip(item, isVert, rows)
    local entry, wanted = item.entry, item.wanted
    local m = item.summary.metric or headline(entry)
    local nodes = {}
    local color, text, left = "on_surface", "—", ""
    local hint = "No data"
    local fraction
    if entry.status == "error" then
        text, color = "!", "error"
        hint = "Unavailable"
    elseif m then
        local pct = tonumber(m.percent)
        fraction = pct and math.max(0, math.min(1, pct / 100))
        text = tostring(m.value or "—")
        if pct and pct >= 90 then
            color = "error"
        elseif pct and pct >= 70 then
            color = "tertiary"
        end
        left = countdown(m.reset_at)
        hint = (fraction and meter(fraction) or text) .. string.format(" %7s", left ~= "" and left or "-")
    end
    rows[#rows + 1] = {
        key = (wanted == "vercel" and "Vercel Pass" or displayName(entry)) .. (entry.stale and "*" or ""),
        value = hint,
    }

    if showGlyph then
        nodes[#nodes + 1] = providerMark(wanted, 14, color)
    end
    if fraction then
        local ring = type(ui.ring) == "function"
        local gauge = ring and ui.ring or ui.progress
        nodes[#nodes + 1] = gauge({
            progress = fraction, fill = color, track = "on_surface/0.25",
            width = ring and 13 or (isVert and 16 or 25), height = ring and 13 or 4,
        })
    else
        nodes[#nodes + 1] = ui.label({ text = text, fontSize = 11, fontWeight = "semibold", color = color, maxLines = 1 })
    end

    if showReset and left ~= "" then
        nodes[#nodes + 1] = ui.label({ text = left, fontSize = 10, color = "on_surface_variant", maxLines = 1 })
    end

    if isVert then
        return ui.column({ gap = 2, align = "center" }, nodes)
    end
    return ui.row({ gap = 5, align = "center" }, nodes)
end

local function orderedVendors()
    -- Usable subscriptions first, ordered by how soon an expiring usable
    -- window lapses relative to its length; then blocked providers by recovery
    -- time, then errors/missing entries in configured order.
    local list = {}
    for index, wanted in ipairs(vendors) do
        local entry = findEntry(wanted)
        list[#list + 1] = {
            wanted = wanted, entry = entry, index = index,
            summary = providerSummary(entry),
        }
    end
    table.sort(list, compareRanked)
    return list
end

local function render()
    local isVert = type(barWidget.isVertical) == "function" and barWidget.isVertical() or false
    local children, rows = {}, {}
    local cached = false
    for _, item in ipairs(orderedVendors()) do
        local entry = item.entry
        if entry ~= nil then
            if #children > 0 then
                children[#children + 1] = isVert
                    and ui.box({ width = 12, height = 1, fill = "on_surface_variant", opacity = 0.3 })
                    or ui.label({ text = "·", fontSize = 11, color = "on_surface_variant" })
            end
            children[#children + 1] = chip(item, isVert, rows)
            cached = cached or entry.stale
        end
    end
    if #children == 0 then
        children[1] = ui.glyph({
            name = "brain", size = 14,
            color = failed and "error" or "on_surface_variant",
        })
    end
    if isVert then
        barWidget.render(ui.column({ gap = 5, align = "center" }, children))
    else
        barWidget.render(ui.row({ gap = 7, align = "center" }, children))
    end
    if #rows > 0 then
        table.insert(rows, 1, { key = "Subscription", value = "Used   Resets" })
        if cached then rows[#rows + 1] = { key = "* Cached", value = "Last reading" } end
    elseif not failed then
        rows[1] = { key = "AI Usage", value = report and "No matches" or "Loading…" }
    end
    if failed then rows[#rows + 1] = { key = "Refresh failed", value = "Right-click" } end
    barWidget.setTooltip(rows)
end

noctalia.state.watch("report", function(value)
    if type(value) == "table" then
        report = value
        failed = false
        render()
    end
end)

noctalia.state.watch("error", function(value)
    if type(value) == "table" and tostring(value.code or "") ~= "" then
        failed = true
    else
        failed = false
    end
    render()
end)

function onClick()
    for _, wanted in ipairs(vendors) do
        local entry = findEntry(wanted)
        if entry ~= nil then
            noctalia.state.set("selected", entry.id)
            break
        end
    end
    noctalia.togglePanel("diasbaskara/ai-usage:panel")
end

report = noctalia.state.get("report")
local errState = noctalia.state.get("error")
if type(errState) == "table" and tostring(errState.code or "") ~= "" then
    failed = true
end

-- Live countdowns without waking the CLI.
noctalia.setUpdateInterval(30000)
render()

function update()
    render()
end
