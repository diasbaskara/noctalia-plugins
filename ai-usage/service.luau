--!nonstrict
-- Headless poller: the single owner of `ai-usagebar usage --json`. One call
-- returns every configured vendor, so the capsules and the panel are subscribers
-- of noctalia.state and never spawn a process of their own.

-- `ai-usagebar` is a declared dependency, so it is expected on PATH.
local COMMAND = "ai-usagebar usage --json"
-- Grok Build's unified sign-in is a Cursor-issuer session, which
-- ai-usagebar's SuperGrok provider cannot read yet. The official Grok CLI's
-- own `usage --json` does read it, so use that as a fallback for [supergrok].
local GROK_COMMAND = "grok usage --json"

-- Pipe the key directly to curl, never through argv or plugin state.
local VERCEL_COMMAND = [=[
jq -er '.provider.vercel.options.apiKey | select(type == "string" and test("^[A-Za-z0-9._-]+$")) | "Authorization: Bearer " + .' \
    "${XDG_CONFIG_HOME:-$HOME/.config}/opencode/opencode.json" |
curl -qfsS --max-time 8 -H @- https://ai-gateway.vercel.sh/v1/credits |
jq -ec '
  def quota($label; $used; $limit; $reset; $seconds):
    select($limit > 0) |
    (100 * $used / $limit) as $pct |
    {label: $label, percent: $pct, headline: "percent", value: "\($pct | round)%",
     detail: "$\($used * 100 | round / 100) of $\($limit)",
     reset_at: $reset, window_secs: $seconds};
  .token_pass | select(. != null) |
  (.granted | tonumber) as $total |
  [quota("Session (5h)"; (.window.used | tonumber); (.window.limit | tonumber); .window.resets_at; 18000),
   quota("Monthly"; ($total - (.remaining | tonumber)); $total; .resets_at; 2592000)] |
  select(length == 2) |
  {id:"vercel", display_name:"Vercel AI Gateway", plan:"Token Pass", status:"ready", metrics:.}'
]=]

local function intervalMs()
    local minutes = tonumber(noctalia.getConfig("refresh_minutes")) or 2
    if minutes < 1 then minutes = 1 end
    return math.floor(minutes * 60 * 1000)
end

-- Errors can echo config fragments, so scrub anything shaped like a secret
-- before it reaches the screen or the log.
local function safeText(value)
    local text = noctalia.string.trim(tostring(value or ""))
    text = text:gsub("%s+", " ")
    if #text > 300 then text = string.sub(text, 1, 300) .. "..." end
    local lower = text:lower()
    if lower:find("key", 1, true) or lower:find("token", 1, true)
        or lower:find("secret", 1, true) or lower:find("password", 1, true) then
        text = text:gsub("([%w_%-]*[Kk][Ee][Yy][%w_%-]*%s*[:=]%s*)[^%s\"',}]+", "%1<redacted>")
        text = text:gsub("([%w_%-]*[Tt][Oo][Kk][Ee][Nn][%w_%-]*%s*[:=]%s*)[^%s\"',}]+", "%1<redacted>")
        text = text:gsub("([Bb][Ee][Aa][Rr][Ee][Rr]%s+)[^%s\"',}]+", "%1<redacted>")
    end
    return text
end

local function scrub(value, cache)
    cache = cache or {}
    if type(value) == "string" then
        if cache[value] == nil then cache[value] = safeText(value) end
        return cache[value]
    end
    if type(value) ~= "table" then return value end
    for key, inner in pairs(value) do
        local sensitive = false
        if type(key) == "string" then
            local lower = key:lower()
            sensitive = lower:find("authorization", 1, true) ~= nil
                or lower:find("api_key", 1, true) ~= nil
        end
        if sensitive then value[key] = "<redacted>" else value[key] = scrub(inner, cache) end
    end
    return value
end

local function failure(code, detail)
    return { code = code, detail = safeText(detail) }
end

local function classify(result)
    if result == nil then return failure("spawn_failed") end
    if result.timedOut then return failure("timed_out") end
    local stderr = tostring(result.stderr or "")
    if result.exitCode == 127 then
        return failure("not_installed", stderr)
    end
    if result.exitCode ~= 0 then
        return failure("failed", stderr:find("%S") and stderr
            or ("ai-usagebar exited with code " .. tostring(result.exitCode)))
    end
    return failure("no_data", stderr)
end

local function supergrokFailed(decoded)
    if type(decoded) ~= "table" or type(decoded.entries) ~= "table" then return false end
    for _, entry in ipairs(decoded.entries) do
        if type(entry) == "table" and entry.id == "supergrok" and entry.status == "error" then
            return true
        end
    end
    return false
end

-- `grok usage --json` on a unified Cursor login can return the legacy Cursor
-- Pro monthly plan (same reset as the cursor provider), not the X
-- Subscription / SuperGrok weekly pool. Do not show that as Grok usage.
local function isCursorLegacyReading(decoded, info)
    local period = tostring(info.period or ""):lower()
    if period ~= "monthly" then return false end
    local reset = type(info.resetsAt) == "string" and info.resetsAt or nil
    if reset == nil then return false end
    for _, entry in ipairs(decoded.entries or {}) do
        if type(entry) == "table" and entry.id == "cursor" and entry.status ~= "error" then
            for _, m in ipairs(entry.metrics or {}) do
                if type(m) == "table" and m.reset_at == reset then return true end
            end
        end
    end
    return false
end

-- Replace a failed supergrok entry with the official Grok CLI's plan reading.
-- Returns true when a usable reading was merged into `decoded`.
local function applyGrokUsage(decoded, result)
    if result == nil or result.timedOut then return false end
    local info = noctalia.json.decode(result.stdout or "")
    if type(info) ~= "table" or tostring(info.status or ""):lower() ~= "ok" then return false end
    local percent = tonumber(info.usedPercent)
    if percent == nil then return false end
    percent = math.min(100, math.max(0, percent))
    if isCursorLegacyReading(decoded, info) then
        for _, entry in ipairs(decoded.entries or {}) do
            if type(entry) == "table" and entry.id == "supergrok" and entry.status == "error" then
                entry.error = "Weekly SuperGrok " .. "needs xAI sign-in; unified Grok login only exposes Cursor usage"
                break
            end
        end
        return false
    end
    local period = tostring(info.period or ""):lower()
    local label = period == "weekly" and "Weekly"
        or period == "monthly" and "Monthly"
        or (period ~= "" and period:sub(1, 1):upper() .. period:sub(2) or "Usage")
    local window_secs = period == "weekly" and 604800
        or period == "monthly" and 2592000 or nil
    local metric = {
        label = label,
        headline = "percent",
        percent = percent,
        value = string.format("%d%%", math.floor(percent + 0.5)),
        reset_at = type(info.resetsAt) == "string" and info.resetsAt or nil,
        window_secs = window_secs,
    }
    for _, entry in ipairs(decoded.entries) do
        if type(entry) == "table" and entry.id == "supergrok" and entry.status == "error" then
            entry.status = "ready"
            entry.error = nil
            entry.plan = tostring(info.plan or "")
            entry.stale = false
            entry.metrics = { metric }
            entry.sections = {
                { type = "metric", label = metric.label, headline = metric.headline,
                  percent = metric.percent, value = metric.value, reset_at = metric.reset_at,
                  window_secs = metric.window_secs },
            }
            entry.fetched_at = os.date("!%Y-%m-%dT%H:%M:%SZ")
            return true
        end
    end
    return false
end

local inFlight = false
local pendingRefresh = false
local MIN_GAP_MS = 2000
local lastStart = 0

local function queueRefresh()
    pendingRefresh = true
    noctalia.state.set("refresh_queued", true)
    noctalia.setUpdateInterval(250)
end

local function refresh()
    if inFlight then
        queueRefresh()
        return
    end
    local now = noctalia.nowMs()
    if MIN_GAP_MS - (now - lastStart) > 0 then
        queueRefresh()
        return
    end
    lastStart = now
    pendingRefresh = false
    noctalia.setUpdateInterval(intervalMs())
    inFlight = true
    noctalia.state.set("refresh_queued", false)
    noctalia.state.set("polling", true)

    local function finish()
        inFlight = false
        noctalia.state.set("polling", false)
        if pendingRefresh then refresh() end
    end
    local function publish(decoded)
        local function send()
            noctalia.state.set("report", scrub(decoded))
            noctalia.state.set("error", failure(""))
            finish()
        end
        if noctalia.getConfig("vercel_opencode") == true then
            for _, entry in ipairs(decoded.entries) do
                if entry.id == "vercel" or entry.id == "custom:vercel" then return send() end
            end
            local function merge(result)
                local entry = result and result.exitCode == 0 and noctalia.json.decode(result.stdout)
                table.insert(decoded.entries, entry or {
                    id = "vercel", display_name = "Vercel AI Gateway", plan = "Token Pass", status = "error",
                    error = "Cannot read Token Pass. Check the OpenCode gateway key, pass status, jq and curl.",
                })
                send()
            end
            if not noctalia.runAsync(VERCEL_COMMAND, merge, 10000) then merge(nil) end
        else
            send()
        end
    end

    local started = noctalia.runAsync(COMMAND, function(result)
        local decoded = result ~= nil and not result.timedOut
            and noctalia.json.decode(result.stdout or "") or nil
        if type(decoded) == "table" and type(decoded.entries) == "table" then
            -- A failed vendor still comes back as an entry with
            -- `status = "error"`, so a non-zero exit is no reason to drop
            -- the report.
            if supergrokFailed(decoded) then
                local grokStarted = noctalia.runAsync(GROK_COMMAND, function(grokResult)
                    applyGrokUsage(decoded, grokResult)
                    publish(decoded)
                end, 20000)
                if grokStarted then return end
            end
            publish(decoded)
        else
            noctalia.state.set("error", classify(result))
            finish()
        end
    end, 30000)

    -- A refusal to spawn never calls back, and the poller would sit in flight
    -- forever.
    if not started then
        inFlight = false
        pendingRefresh = false
        noctalia.state.set("refresh_queued", false)
        noctalia.state.set("polling", false)
        noctalia.state.set("error", failure("spawn_failed"))
    end
end

noctalia.state.watch("command", function(value)
    if type(value) == "table" and value.action == "refresh" then refresh() end
end)

function update()
    -- A read in flight answers on its own callback; the tick only starts them.
    if inFlight then return end
    refresh()
end

function onConfigChanged()
    noctalia.setUpdateInterval(intervalMs())
    refresh()
end

function onIpc(event, _payload)
    if event == "refresh" then refresh() end
end

noctalia.setUpdateInterval(intervalMs())
refresh()
