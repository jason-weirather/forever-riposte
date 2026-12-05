-- SPDX-License-Identifier: Apache-2.0
local _, ns = ...
local U, R, UI = ns.Util, ns.Report, ns.UI
local generation, collecting, changes = 0, false, 0
local raidReady = false
local MAX_PASSES = 3

local function say(message)
    if DEFAULT_CHAT_FRAME and type(DEFAULT_CHAT_FRAME.AddMessage) == "function" then
        DEFAULT_CHAT_FRAME:AddMessage("|cff80cfffForever Riposte:|r " .. message)
    end
end

local function later(delay, fn)
    if C_Timer and type(C_Timer.After) == "function" then C_Timer.After(delay, fn)
    else fn() end
end

local function stopForCombat()
    generation = generation + 1
    collecting = false
    UI.SetBusy(nil)
    say("Collection stopped because combat started. Your previous report is unchanged. Use /riposte again after combat.")
end

local function clientLabel()
    local v = U.call(GetBuildInfo)
    if not v then return "Unavailable", nil end
    return U.text(v[1]) .. " (build " .. U.text(v[2]) .. "; interface " .. U.text(v[4]) .. ")", v[4]
end

function ns.Refresh()
    if U.inCombat() then
        say("Collect a snapshot out of combat. Use /riposte again after combat.")
        return
    end
    UI.Show()
    generation = generation + 1
    local token, started = generation, U.now()
    local initialChanges = changes
    local requested, requestCount = {}, 0
    collecting, raidReady = true, false
    UI.SetBusy("Collecting character snapshot...")
    -- A standard read request for the player's instance-save cache, once per
    -- explicit export. It does not enter/reset an instance or alter a lockout.
    local raidRequest = U.call(RequestRaidInfo)
    local raidRequested = raidRequest ~= nil
    local pass = 0

    local function valid()
        if token ~= generation then return false end
        if U.inCombat() then stopForCombat(); return false end
        return true
    end

    local runPass
    runPass = function()
        if not valid() then return end
        pass = pass + 1
        local client, interface = clientLabel()
        local snapshot = {
            client = client, locale = U.one(GetLocale), timestamp = U.timestamp(),
            sections = {}, elapsed = 0,
        }
        local ctx = { pendingItems = {}, pendingItemCount = 0 }
        function ctx.requestItem(id)
            id = U.number(id)
            if not id or id <= 0 or id ~= math.floor(id) then return end
            if not ctx.pendingItems[id] then
                ctx.pendingItems[id] = true
                ctx.pendingItemCount = ctx.pendingItemCount + 1
            end
            if requested[id] or requestCount >= 500 then return end
            requested[id] = true
            requestCount = requestCount + 1
            U.call(C_Item and C_Item.RequestLoadItemDataByID, id)
        end

        local index = 1
        local function step()
            if not valid() then return end
            local collector = ns.collectors[index]
            if collector then
                local section = R.section(collector.id, collector.title)
                snapshot.sections[#snapshot.sections + 1] = section
                UI.SetBusy("Collecting: " .. collector.title .. "...")
                local ok = pcall(collector.collect, section, ctx)
                if not ok then
                    R.note(section, "The collector failed. This section is incomplete; please report the section name and client build.", "error")
                end
                if collector.id == "lockouts" and raidRequested and not raidReady then
                    R.note(section, "The instance-save refresh has not been confirmed by the client; these values may be cached. Refresh again if needed.", "partial")
                end
                index = index + 1
                -- Yield between sections so the client can deliver item/cache
                -- events and draw frames. Individual scans are also bounded.
                later(0.01, step)
                return
            end

            if pass < MAX_PASSES and (ctx.pendingItemCount > 0 or (raidRequested and not raidReady)) then
                UI.SetBusy("Waiting briefly for item and instance data...")
                later(0.5, runPass)
                return
            end
            local notices = {}
            if ctx.pendingItemCount > 0 then
                notices[#notices + 1] = ctx.pendingItemCount .. " item IDs still lack full details. Their entries are retained; refresh after the client loads them."
            end
            if changes ~= initialChanges then
                notices[#notices + 1] = "Character state changed during collection. Sections may reflect different moments; refresh while standing still for a more consistent report."
            end
            if interface and interface ~= 16001 then
                notices[#notices + 1] = "This build differs from the addon's initial interface 16001 target. Check unavailable sections against the actual client."
            end
            notices[#notices + 1] = "This is a bounded, best-effort snapshot, not an atomic game-state transaction."
            snapshot.notice = table.concat(notices, " ")
            snapshot.elapsed = math.max(0, U.now() - started)
            local ok, markdown = pcall(R.render, snapshot)
            collecting = false
            if ok then
                UI.SetReport(markdown, snapshot)
            else
                UI.SetBusy(nil)
                say("The report could not be formatted. Your previous report is unchanged. Please report the client build and what you were doing.")
            end
        end
        step()
    end
    later(0.15, runPass)
end

function ns.Open()
    ns.Refresh()
end

local events = CreateFrame("Frame")
for _, event in ipairs({
    "PLAYER_REGEN_DISABLED", "UPDATE_INSTANCE_INFO", "PLAYER_EQUIPMENT_CHANGED",
    "BAG_UPDATE_DELAYED", "QUEST_LOG_UPDATE", "TRAIT_CONFIG_UPDATED",
    "PLAYER_TALENT_UPDATE", "PLAYER_LEVEL_UP", "UNIT_AURA", "UNIT_PET",
}) do
    -- Older clients may reject an event name. Failure here does not prevent
    -- capability-detected collection or the more conservative combat guard.
    pcall(events.RegisterEvent, events, event)
end
events:SetScript("OnEvent", function(_, event, unit)
    if event == "PLAYER_REGEN_DISABLED" then
        if collecting then stopForCombat() end
    elseif event == "UPDATE_INSTANCE_INFO" then
        raidReady = true
    elseif collecting then
        if event ~= "UNIT_AURA" and event ~= "UNIT_PET" then changes = changes + 1
        else
            local safeUnit = U.copy(unit)
            if safeUnit == "player" then changes = changes + 1 end
        end
    end
end)

SLASH_FOREVERRIPOSTE1 = "/riposte"
SLASH_FOREVERRIPOSTE2 = "/friposte"
SlashCmdList.FOREVERRIPOSTE = function(message)
    local command = string.lower((message or ""):match("^%s*(.-)%s*$"))
    if command == "" or command == "refresh" then ns.Open()
    else say("Use /riposte (or /friposte) to open a fresh Markdown snapshot out of combat. /riposte refresh collects again; select and copy every report part in order.") end
end
