--!nonstrict
-- Details panel: provider sidebar, limit cards in the shared usage-card
-- style (hairline outline, pill value chips, clock reset rows). `r`
-- refreshes, arrows switch providers, escape closes.

local CARD = { gap = 5, padding = 7, radius = 9, fill = "surface_variant/0.50", border = "outline/0.15", borderWidth = 1 }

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

-- Where to send the user for keys / sign-in, mirroring the community plugin.
local DASHBOARDS = {
    anthropic = "https://claude.ai/settings/usage",
    openai = "https://chatgpt.com/codex/settings/usage",
    antigravity = "https://one.google.com/settings",
    copilot = "https://github.com/settings/copilot",
    cursor = "https://grok.com/product/build",
    grok = "https://console.x.ai/",
    supergrok = "https://grok.com/",
    ["opencode-go"] = "https://opencode.ai/console/",
    stencil = "https://pass.omp.sh/",
    commandcode = "https://commandcode.ai/",
    vercel = "https://vercel.com/dashboard/ai-gateway/token-pass",
    ["x-subscription"] = "https://grok.com/dashboard",
    zai = "https://z.ai",
    openrouter = "https://openrouter.ai/activity",
    deepseek = "https://platform.deepseek.com/",
    kimi = "https://platform.moonshot.cn/",
}

local ICONS = {
    anthropic = true, openai = true, copilot = true, cursor = true,
    grok = true, supergrok = true, ["opencode-go"] = true,
    openrouter = true, deepseek = true, kimi = true,
    grokbot = true, stencil = true, commandcode = true, vercel = true,
    antigravity = true,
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
local selected = nil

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
    agy = "antigravity",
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

local DISPLAY_NAMES = {
    ["opencode-go"] = "OpenCode",
    -- The subscription; [grok] (API prepaid dollars) is a separate billing
    -- product and stays disabled without a management key.
    ["supergrok"] = "SuperGrok",
    -- Stencil's omp pass subscription.
    stencil = "omp pass",
    commandcode = "Command Code",
    vercel = "Vercel AI Gateway",
    -- The single-account X Subscription (Grok, Grok Build, and X).
    ["x-subscription"] = "X Subscription",
    -- Cursor's coding products were renamed to Grok Build.
    cursor = "Grok Build",
}

local function tabName(entry)
    local id = baseProvider(entry.id)
    if DISPLAY_NAMES[id] ~= nil then return DISPLAY_NAMES[id] end
    return tostring(entry.display_name or entry.short_name or entry.id or "?")
end

local function listEntries()
    if type(report) ~= "table" or type(report.entries) ~= "table" then return {} end
    local out = {}
    for _, entry in ipairs(report.entries) do
        if type(entry) == "table" then out[#out + 1] = entry end
    end
    return out
end

local function parseEpoch(resetAt)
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
    local at = parseEpoch(m.reset_at)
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
                local at = parseEpoch(m.reset_at)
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

local function sortedEntries(list)
    local out = {}
    for index, entry in ipairs(list) do
        out[index] = { entry = entry, index = index, summary = providerSummary(entry) }
    end
    table.sort(out, compareRanked)
    local sorted = {}
    for i, item in ipairs(out) do sorted[i] = item.entry end
    return sorted
end

local function currentEntry()
    local list = sortedEntries(listEntries())
    if #list == 0 then return nil end
    for _, entry in ipairs(list) do
        if entry.id == selected then return entry end
    end
    return list[1]
end

-- Brightness ladder instead of a hardcoded warning hex: in a monochrome
-- theme the roles climb #aaa -> #ccc -> #ddd, and in a coloured theme the
-- accent (tertiary) still separates "getting tight" from "calm".
local function limitColor(fraction)
    if fraction >= 0.97 then return "error" end
    if fraction >= 0.70 then return "tertiary" end
    return "primary"
end

local function chip(text, color)
    return ui.row({ paddingH = 6, paddingV = 2, radius = 5, align = "center", justify = "center", fill = color .. "/0.10" }, {
        ui.label({ text = text, fontSize = 12, fontWeight = "bold", color = color, maxLines = 1 }),
    })
end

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
    local left = (asLocal + (asLocal - os.time(utc))) - os.time()
    if left <= 0 then return "now" end
    local mins = math.floor(left / 60)
    local days = math.floor(mins / 1440)
    local hours = math.floor((mins % 1440) / 60)
    local rest = mins % 60
    if days > 0 then return string.format("%dd %dh", days, hours) end
    if hours > 0 then return string.format("%dh %dm", hours, rest) end
    return string.format("%dm", rest)
end

local function metricCard(m)
    local percent = tonumber(m.percent) or 0
    local tint = limitColor(percent / 100)
    local value = tostring(m.value or "")
    if value == "" and m.percent ~= nil then value = string.format("%d%%", math.floor(percent + 0.5)) end

    local children = {}
    children[#children + 1] = ui.row({ gap = 8, align = "center" }, {
        ui.label({ text = tostring(m.label or ""), fontSize = 13, fontWeight = "semibold", color = "on_surface", maxLines = 1, maxWidth = 150, flexGrow = 1 }),
        ui.spacer({ flexGrow = 1 }),
        chip(value, tint),
    })

    if m.percent ~= nil then
        children[#children + 1] = ui.progress({
            progress = math.min(1, math.max(0, percent / 100)),
            fill = tint, track = "on_surface/0.15", height = 5, radius = 2,
        })
    end

    local bottom = {}
    local left = countdown(m.reset_at)
    if left ~= "" then
        bottom[#bottom + 1] = ui.glyph({ name = "clock", size = 10, color = "on_surface_variant" })
        bottom[#bottom + 1] = ui.label({ text = "resets " .. left, fontSize = 11, color = "on_surface_variant", maxLines = 1 })
    end
    if #bottom > 0 then
        children[#children + 1] = ui.row({ gap = 4, align = "center" }, bottom)
    end
    -- The CLI detail repeats the reset we just drew; drop that first segment
    -- and keep the rest on its own full-width line so nothing truncates.
    local detail = tostring(m.detail or "")
    local head, rest = detail:match("^([^·]*)·(.*)$")
    if head ~= nil and head:lower():find("^%s*resets?%s+in") then
        detail = rest
    end
    detail = noctalia.string.trim(detail)
    if detail ~= "" then
        children[#children + 1] = ui.label({
            text = detail, fontSize = 10, fontWeight = "medium",
            color = "secondary", maxLines = 2,
        })
    end

    return ui.column({
        gap = CARD.gap, padding = CARD.padding, radius = CARD.radius,
        fill = CARD.fill, border = CARD.border, borderWidth = CARD.borderWidth,
    }, children)
end

-- Across every provider: pick the usable subscription whose soonest-expiring
-- usable limit is closest to reset relative to that window's length (hourly /
-- weekly / monthly compared on the same scale); more headroom breaks ties.
local function globalTip(list)
    local bestEntry, bestSummary = nil, nil
    local hasReady = false
    for _, entry in ipairs(list) do
        if type(entry) == "table" and entry.status ~= "error" then
            hasReady = true
            local summary = providerSummary(entry)
            if summary.state == "usable" then
                if bestSummary == nil
                    or summary.urgency < bestSummary.urgency - 1e-9
                    or (math.abs(summary.urgency - bestSummary.urgency) <= 1e-9
                        and summary.percent < bestSummary.percent) then
                    bestEntry, bestSummary = entry, summary
                end
            end
        end
    end
    if bestEntry == nil then
        if hasReady then return "All quotas exhausted - usage resumes at the next reset." end
        return ""
    end
    local m = bestSummary.metric
    local who = tabName(bestEntry)
    local what = tostring(m.label or "quota")
    if parseEpoch(m.reset_at) ~= nil then
        return "Use " .. who .. " " .. what .. " first - resets " .. countdown(m.reset_at) .. "."
    end
    return "Use " .. who .. " " .. what .. " first - most headroom."
end

-- "Cursor Pro_student" -> "Cursor Pro Student". Only all-lowercase words
-- are capitalized, so camelCase names like OpenCode survive untouched.
local function normalizePlan(plan)
    local words = {}
    for word in tostring(plan or ""):gmatch("[^%s_]+") do
        if word:match("^[a-z]+$") then
            words[#words + 1] = word:sub(1, 1):upper() .. word:sub(2)
        else
            words[#words + 1] = word
        end
    end
    return table.concat(words, " ")
end

-- Product names as shown under each subscription.
local PLAN_NAMES = {
    openai = "ChatGPT Plus",
    antigravity = "Google AI Plus",
    vercel = "Token Pass",
}

local function planName(entry)
    return PLAN_NAMES[baseProvider(entry.id)] or normalizePlan(entry.plan)
end

local function openDashboard(url)
    if type(noctalia.runAsync) == "function" then
        noctalia.runAsync("xdg-open '" .. url .. "'")
    end
end

-- Runs a CLI login in a terminal, watches its output for the approval link
-- and opens that link in the browser automatically. No copy-paste.
local function autoBrowserLogin(cmd, stayTitle)
    local dir = nil
    if type(noctalia.pluginDataDir) == "function" then
        local d = noctalia.pluginDataDir()
        if type(d) == "string" and d ~= "" then dir = d end
    end
    local out = (dir or "/tmp") .. "/ai-usage-login.out"
    local path = (dir or "/tmp") .. "/ai-usage-login.sh"
    local body = table.concat({
        "#!/bin/sh",
        "OUT='" .. out .. "'",
        ": > \"$OUT\"",
        cmd .. ' >"$OUT" 2>&1 &',
        "PID=$!",
        'URL=""',
        "for i in $(seq 1 60); do",
        "  URL=$(grep -o 'https://[^ \"]*' \"$OUT\" | head -n 1)",
        '  if [ -n "$URL" ]; then break; fi',
        "  kill -0 $PID 2>/dev/null || break",
        "  sleep 0.5",
        "done",
        'if [ -n "$URL" ]; then',
        "  echo 'Opening browser for approval...'",
        '  xdg-open "$URL"',
        "else",
        "  echo 'No approval link appeared:'",
        '  cat "$OUT"',
        "fi",
        "wait $PID",
        "echo",
        "printf 'Press Enter to close... '",
        "read -r _",
        "",
    }, "\n")
    if type(noctalia.writeFile) == "function" then
        noctalia.writeFile(path, body)
    end
    if type(noctalia.runInTerminal) == "function" then
        noctalia.runInTerminal("sh '" .. path .. "'")
    else
        copyLoginCommand(cmd)
    end
end

local function terminalLogin(cmd)
    -- A script file, not a quoted one-liner: argument splitting on the way to
    -- the terminal used to swallow the command and leave an empty window.
    local dir = nil
    if type(noctalia.pluginDataDir) == "function" then
        local d = noctalia.pluginDataDir()
        if type(d) == "string" and d ~= "" then dir = d end
    end
    local path = (dir or "/tmp") .. "/ai-usage-login.sh"
    local body = table.concat({
        "#!/bin/sh",
        "echo 'AI Usage login'",
        "echo '1. Copy the link printed below'",
        "echo '2. Open it in your browser and approve'",
        "echo '3. Wait here for success, then press Enter'",
        "echo",
        cmd,
        "echo",
        "printf 'Press Enter to close... '",
        "read -r _",
        "",
    }, "\n")
    if type(noctalia.writeFile) == "function" then
        noctalia.writeFile(path, body)
    end
    if type(noctalia.runInTerminal) == "function" then
        noctalia.runInTerminal("sh '" .. path .. "'")
    else
        copyLoginCommand(cmd)
    end
end

local function copyLoginCommand(cmd)
    if type(noctalia.copyToClipboard) == "function" then
        noctalia.copyToClipboard(cmd, "text/plain")
    end
    if type(noctalia.notify) == "function" then
        noctalia.notify("Login command copied", "Paste it in your own terminal.")
    end
end

local KEY_ENV = {
    ["opencode-go"] = "OPENCODE_GO_API_KEY",
    grok = "XAI_MANAGEMENT_KEY",
    openrouter = "OPENROUTER_API_KEY",
    deepseek = "DEEPSEEK_API_KEY",
    zai = "ZAI_API_KEY",
    kimi = "KIMI_API_KEY",
    stencil = "STENCIL_API_KEY",
    commandcode = "COMMANDCODE_API_KEY",
    vercel = "AI_GATEWAY_API_KEY",
}

-- Friendly copy for failed providers. Raw CLI errors never reach the screen.
local function friendlyError(entry)
    local base = baseProvider(entry.id)
    local message = tostring(entry.error or ""):lower()
    if message:find("weekly supergrok", 1, true) then
        return "Weekly SuperGrok unavailable",
            "Unified Grok login only exposes Cursor monthly usage. SuperGrok weekly needs an xAI sign-in; Grok Bot is separate."
    end
    if base == "cursor" or message:find("401", 1, true) or message:find("403", 1, true)
        or message:find("expired", 1, true) or message:find("unauthorized", 1, true) then
        return "Sign-in required",
            "Your " .. tabName(entry) .. " session expired. Log in again below, then refresh."
    end
    if message:find("no credential file", 1, true) or base == "grokbot" then
        return "App sign-in needed",
            "Install the Grok Bot desktop app and sign in to it, then refresh."
    end
    if message:find("no api key", 1, true) then
        local env = KEY_ENV[base]
        local hint = env ~= nil
            and ("Set " .. env .. " or add api_key under [" .. base .. "] in ~/.config/ai-usagebar/config.toml.")
            or "Add its api_key in ~/.config/ai-usagebar/config.toml."
        return "API key needed", tabName(entry) .. " has no key yet. " .. hint
    end
    return "Temporarily unavailable",
        tabName(entry) .. " could not be read right now. It retries automatically."
end
local function errorActions(entry)
    local base = baseProvider(entry.id)
    local message = tostring(entry.error or ""):lower()
    local actions = {}
    if base == "cursor" then
        -- NO_OPEN_BROWSER prints the approval link in the terminal instead of
        -- trying (and failing) to pop a browser from the shell's environment.
        actions[#actions + 1] = ui.button({
            text = "Log in with Grok Build", variant = "primary", controlSize = "sm",
            onClick = function() autoBrowserLogin("NO_OPEN_BROWSER=1 grok login") end,
        })
    elseif base == "supergrok" or base == "x-subscription" then
        actions[#actions + 1] = ui.button({
            text = "Log in with Grok", variant = "primary", controlSize = "sm",
            onClick = function() terminalLogin("grok login") end,
        })
    end
    if message:find("no api key", 1, true) or message:find("api_key", 1, true) then
        local dash = DASHBOARDS[base]
        if dash ~= nil then
            actions[#actions + 1] = ui.button({
                text = "Open dashboard for key", variant = "outline", controlSize = "sm",
                onClick = function() openDashboard(dash) end,
            })
        end
    elseif DASHBOARDS[base] ~= nil then
        actions[#actions + 1] = ui.button({
            text = "Manage subscription", variant = "ghost", controlSize = "sm",
            onClick = function() openDashboard(DASHBOARDS[base]) end,
        })
    end
    if #actions == 0 then return nil end
    -- Stack actions: two buttons side by side overflow the panel's content
    -- column once labels are long ("Log in with Grok Build" + "Manage").
    return ui.column({ gap = 6, align = "start" }, actions)
end

local function subscriptionTooltip(entry, plan)
    local lines = { tabName(entry) .. (plan ~= "" and (" · " .. plan) or "") }
    if entry.stale then lines[#lines + 1] = "Cached usage" end
    if entry.status == "error" then
        lines[#lines + 1] = "Unavailable · select for details"
    else
        for _, metric in ipairs(entry.metrics or {}) do
            local pct = tonumber(metric.percent)
            local usage = pct and string.format("%.0f%% used", pct) or tostring(metric.value or "—")
            local left = countdown(metric.reset_at)
            local reset = ""
            if left ~= "" then
                reset = left == "now" and " · reset due" or " · resets in " .. left
            end
            lines[#lines + 1] = tostring(metric.label or "Quota") .. ": " .. usage .. reset
        end
    end
    return table.concat(lines, "\n")
end

-- Sidebar: one vertical item per provider. Active gets the primary tint; a
-- failed provider keeps its red dot.
local function sidebarItem(entry, active, compact)
    local labelWidth = entry.status == "error" and 108 or 116
    local texts = {
        ui.label({
            text = tabName(entry), fontSize = 12,
            fontWeight = active and "semibold" or "medium",
            color = active and "primary" or "on_surface",
            maxLines = 1, maxWidth = labelWidth,
        }),
    }
    local plan = planName(entry)
    if plan == tabName(entry) then plan = "" end
    if plan ~= "" then
        texts[#texts + 1] = ui.label({
            text = plan, fontSize = 10,
            color = "on_surface_variant",
            maxLines = 1, maxWidth = labelWidth,
        })
    end
    local children = {
        providerMark(baseProvider(entry.id), 14, active and "primary" or "on_surface_variant"),
        ui.column({ gap = 1, flexGrow = 1, align = "start" }, texts),
    }
    if entry.status == "error" then
        children[#children + 1] = ui.glyph({ name = "alert-circle", size = 12, color = "error" })
    end
    return ui.row({
        key = "nav:" .. tostring(entry.id),
        gap = 7, align = "center", paddingH = 12, paddingV = compact and 2 or 6,
        minHeight = 32, radius = 8,
        fill = active and "primary/0.18" or "surface_variant/0.40",
        border = active and "primary/0.45" or "outline/0.15",
        borderWidth = 1,
        tooltip = subscriptionTooltip(entry, plan),
        onClick = function()
            selected = entry.id
            noctalia.state.set("selected", entry.id)
            render()
        end,
    }, children)
end

local function sidebar(list)
    local items = {}
    local current = currentEntry()
    for _, entry in ipairs(sortedEntries(list)) do
        items[#items + 1] = sidebarItem(entry, current ~= nil and entry.id == current.id, #list >= 8)
    end
    return ui.column({ gap = 4, width = 172, align = "stretch" }, items)
end

function render()
    local list = listEntries()
    local current = currentEntry()

    local children = {}
    children[#children + 1] = ui.row({ align = "center", gap = 8, paddingH = 4, paddingV = 2 }, {
        ui.label({ text = "AI Usage", fontSize = 16, fontWeight = "bold", color = "on_surface", maxLines = 1 }),
        ui.spacer({ flexGrow = 1 }),
        ui.button({
            glyph = "settings", variant = "ghost", controlSize = "sm",
            width = 24, height = 24, glyphSize = 13, tooltip = "Manage subscriptions",
            onClick = function()
                if type(noctalia.openSettings) == "function" then noctalia.openSettings() end
            end,
        }),
        ui.button({
            glyph = "refresh", variant = "ghost", controlSize = "sm",
            width = 24, height = 24, glyphSize = 13, tooltip = "Refresh now",
            onClick = function()
                noctalia.state.set("command", { action = "refresh", at = noctalia.nowMs() })
            end,
        }),
    })

    if #list == 0 then
        children[#children + 1] = ui.label({
            text = "Waiting for ai-usagebar…", fontSize = 13, color = "on_surface_variant",
        })
    else
        local content = {}
        if current == nil then
            content[#content + 1] = ui.label({ text = "No provider selected.", color = "on_surface_variant" })
        else
            if current.status == "error" then
                local errTitle, errBody = friendlyError(current)
                content[#content + 1] = ui.row({ gap = 8, align = "center" }, {
                    ui.glyph({ name = "alert-triangle", size = 16, color = "error" }),
                    ui.label({ text = errTitle, fontSize = 14, fontWeight = "semibold", color = "on_surface", maxLines = 1 }),
                })
                content[#content + 1] = ui.label({ text = errBody, fontSize = 12, color = "on_surface_variant" })
                local actions = errorActions(current)
                if actions ~= nil then content[#content + 1] = actions end
            else
                local metrics = type(current.metrics) == "table" and current.metrics or {}
                if #metrics == 0 then
                    content[#content + 1] = ui.label({ text = "No readings.", color = "on_surface_variant" })
                end
                for _, m in ipairs(metrics) do
                    if type(m) == "table" then content[#content + 1] = metricCard(m) end
                end
                local dash = DASHBOARDS[baseProvider(current.id)]
                if dash ~= nil then
                    content[#content + 1] = ui.row({ gap = 8, align = "center" }, {
                        ui.button({
                            text = "Manage subscription", variant = "ghost", controlSize = "sm",
                            onClick = function() openDashboard(dash) end,
                        }),
                    })
                end
            end
        end
        children[#children + 1] = ui.row({ gap = 12, align = "stretch", flexGrow = 1 }, {
            sidebar(list),
            ui.column({ gap = 8, align = "stretch", flexGrow = 1 }, content),
        })

        local tip = globalTip(list)
        if tip ~= "" then
            children[#children + 1] = ui.row({
                gap = 6, align = "center", paddingH = 10, paddingV = 8, radius = 9,
                fill = "surface_variant/0.50", border = "outline/0.15", borderWidth = 1,
            }, {
                ui.glyph({ name = "bulb", size = 12, color = "secondary" }),
                ui.label({ text = tip, fontSize = 11, color = "secondary", maxLines = 2, flexGrow = 1 }),
            })
        end
    end

    panel.render(ui.column({ gap = 8, paddingH = 10, paddingV = 8, flexGrow = 1, align = "stretch" }, children))
end

noctalia.state.watch("report", function(value)
    if type(value) == "table" then
        report = value
        render()
    end
end)

function onOpen(_context)
    report = noctalia.state.get("report")
    local want = noctalia.state.get("selected")
    if want ~= nil then selected = want end
    panel.setWantsSecondTicks(true)
    render()
end

function onClose()
    panel.setWantsSecondTicks(false)
end

function onKey(chord, pressed)
    if not pressed then return end
    local lower = tostring(chord or ""):lower()
    if lower == "escape" then
        if type(panel.close) == "function" then panel.close() end
    elseif lower == "r" then
        noctalia.state.set("command", { action = "refresh", at = noctalia.nowMs() })
    elseif lower == "left" or lower == "right" or lower == "up" or lower == "down" then
        local list = listEntries()
        if #list > 1 and currentEntry() ~= nil then
            local idx = 1
            for i, entry in ipairs(list) do
                if entry.id == currentEntry().id then idx = i break end
            end
            local next = (lower == "left" or lower == "up")
                and ((idx - 2 + #list) % #list + 1)
                or ((idx % #list) + 1)
            selected = list[next].id
            noctalia.state.set("selected", selected)
            render()
        end
    end
end

-- Panel second tick, for the countdowns.
function update()
    render()
end

render()
