-- SPDX-License-Identifier: Apache-2.0
local _, ns = ...
ns.VERSION = "0.1.0"
ns.FORMAT_VERSION = 1
ns.Util = {}
ns.collectors = {}
local U = ns.Util

function ns.RegisterCollector(id, title, collect)
    ns.collectors[#ns.collectors + 1] = { id = id, title = title, collect = collect }
end

local function pack(...)
    return { n = select("#", ...), ... }
end

-- Secrets must be checked before comparing, stringifying, indexing or copying.
-- No rendering function ever needs to accept a raw game API result.
function U.readable(value)
    if type(issecretvalue) == "function" then
        local ok, secret = pcall(issecretvalue, value)
        if not ok or secret then return false end
    end
    if type(canaccessvalue) == "function" then
        local ok, allowed = pcall(canaccessvalue, value)
        if not ok or not allowed then return false end
    end
    return true
end

local function copy(value, depth, seen, budget)
    if not U.readable(value) then return nil, "restricted" end
    local kind = type(value)
    if kind == "nil" or kind == "string" or kind == "boolean" then return value end
    if kind == "number" then
        if value ~= value or value == math.huge or value == -math.huge then
            return nil, "invalid number"
        end
        return value
    end
    if kind ~= "table" then return nil, "unsupported value" end
    if type(canaccesstable) == "function" then
        local ok, allowed = pcall(canaccesstable, value)
        if not ok or not allowed then return nil, "restricted" end
    end
    if depth > 12 or seen[value] then return nil, "incomplete data" end
    seen[value] = true
    local result, reason = {}, nil
    local ok = pcall(function()
        for key, child in pairs(value) do
            budget.n = budget.n + 1
            if budget.n > 50000 then
                reason = "incomplete data"
                break
            end
            if U.readable(key) and (type(key) == "string" or type(key) == "number") then
                local clean, childReason = copy(child, depth + 1, seen, budget)
                if clean ~= nil then result[key] = clean end
                if childReason then reason = reason or childReason end
            else
                reason = reason or "restricted"
            end
        end
    end)
    seen[value] = nil
    if not ok then return nil, "restricted or inaccessible table" end
    return result, reason
end

function U.copy(value)
    return copy(value, 0, {}, { n = 0 })
end

-- Preserves multiple returns (including nil holes). Values are detached,
-- accessible copies; secret or inaccessible fields are omitted with a reason.
function U.call(fn, ...)
    if type(fn) ~= "function" then return nil, "unsupported" end
    local raw = pack(pcall(fn, ...))
    if not raw[1] then return nil, "API call failed" end
    local result = { n = raw.n - 1, issues = {} }
    local partial
    for i = 2, raw.n do
        local value, reason = U.copy(raw[i])
        result[i - 1] = value
        if reason then
            result.issues[i - 1] = reason
            partial = "partial"
        end
    end
    return result, partial
end

function U.one(fn, ...)
    local values, reason = U.call(fn, ...)
    if not values then return nil, reason end
    return values[1], values.issues[1]
end

function U.number(value)
    if U.readable(value) and type(value) == "number" and value == value
        and value ~= math.huge and value ~= -math.huge then
        return value
    end
end

function U.clean(value)
    if not U.readable(value) or type(value) ~= "string" then return "" end
    return (value:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[%w_]+:", "")
        :gsub("|r", ""):gsub("|H.-|h(.-)|h", "%1")
        :gsub("|T.-|t", ""):gsub("|A.-|a", "")
        :gsub("|n", "\n"):gsub("\r\n", "\n"):gsub("\r", "\n")
        :gsub("[%z\1-\8\11\12\14-\31\127]", ""))
end

function U.text(value, reason)
    if not U.readable(value) then return "Unavailable (restricted by client)" end
    if value == nil then
        if reason == "restricted" then return "Unavailable (restricted by client)" end
        return reason and ("Unavailable (" .. U.clean(reason) .. ")") or "Unavailable"
    end
    if type(value) == "boolean" then return value and "Yes" or "No" end
    if type(value) == "number" then
        if not U.number(value) then return "Unavailable (invalid number)" end
        return tostring(value)
    end
    if type(value) == "string" then
        local text = U.clean(value)
        return text ~= "" and text or "Unavailable (not reported)"
    end
    return "Unavailable (unsupported value)"
end

function U.percent(value)
    value = U.number(value)
    return value and string.format("%.2f%%", value) or nil
end

function U.money(value)
    value = U.number(value)
    if not value then return nil end
    return string.format("%dg %ds %dc", math.floor(value / 10000),
        math.floor(value / 100) % 100, math.floor(value) % 100)
end

function U.duration(value)
    value = U.number(value)
    if not value then return nil end
    value = math.max(0, math.floor(value))
    return string.format("%dd %dh %dm %ds", math.floor(value / 86400),
        math.floor(value / 3600) % 24, math.floor(value / 60) % 60, value % 60)
end

function U.keys(t)
    local keys = {}
    if type(t) ~= "table" then return keys end
    for key in pairs(t) do
        if type(key) == "number" or type(key) == "string" then keys[#keys + 1] = key end
    end
    table.sort(keys, function(a, b)
        if type(a) == type(b) then return a < b end
        return type(a) < type(b)
    end)
    return keys
end

function U.inCombat()
    local locked, reason = U.one(InCombatLockdown)
    if reason then return true end
    if locked then return true end
    local fighting, fightingReason = U.one(UnitAffectingCombat, "player")
    if fightingReason then return true end
    return fighting == true
end

function U.now()
    return U.one(GetTime) or 0
end

function U.timestamp()
    local seconds = U.one(GetServerTime) or U.one(time)
    local stamp = seconds and U.one(date, "!%Y-%m-%dT%H:%M:%SZ", seconds)
    return stamp or "Unavailable"
end
