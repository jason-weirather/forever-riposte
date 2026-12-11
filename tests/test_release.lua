-- SPDX-License-Identifier: Apache-2.0
-- Release-level behavior: actual Core, renderer, copy UI and formatting.
local ns = ...
local W, R, U = TestWoW, ns.Report, ns.Util
local checks = 0
local function check(ok, message) checks = checks + 1; assert(ok, message) end
local function has(text, value) return text:find(value, 1, true) ~= nil end

check(U.clean("37 |4minute:minutes; remaining") == "37 minutes remaining", "English plural")
check(U.clean("1 |4hour:hrs;.") == "1 hour.", "English singular")
check(U.clean("0 |4minute:minutes;") == "0 minutes", "Zero is not singular")
check(U.clean("1.5 |4minute:minutes;") == "1.5 minutes", "Fraction is not singular")
check(U.clean("5 |4Min:Min; Cooldown") == "5 Min Cooldown", "Equal alternatives")
check(U.clean("A few |4minute:minutes;") == "A few minute/minutes", "Ambiguous grammar keeps alternatives")
local locale = GetLocale
GetLocale = function() return "ruRU" end
check(U.clean("2 |4one:few:many;") == "2 one/few/many", "Other locales are not guessed")
GetLocale = locale
check(U.clean({__secret=true}) == "", "Restricted text never enters grammar parsing")

local tooltipSection = R.section("tooltip", "Tooltip")
R.text(tooltipSection, "A synthetic readable effect")
tooltipSection.blocks[1].tooltipMeta = {source="structured + native tooltip", nativeAdded=1, nativeAttempted=true}
local diagnostic = {mode="full", sections={tooltipSection}}
check(has(R.render(diagnostic), "Tooltip text source: structured + native tooltip"), "Full diagnostics explain tooltip text provenance")
diagnostic.mode = "compact"
check(not has(R.render(diagnostic), "Tooltip text source:"), "Compact hides repeated provenance metadata")

RequestRaidInfo = nil
local observed = {}
ns.collectors = {{ id="fixture", title="Fixture", collect=function(s, ctx)
    observed[#observed + 1] = ctx.mode
    R.field(s, "Mode", ctx.mode)
end }}
SlashCmdList.FOREVERRIPOSTE("")
W.runTimers()
local compact = ns.UI.GetReport()
check(observed[1] == "compact" and has(compact, "- View: Compact"), "Default slash command is compact")
check(has(compact, "<!-- End of Forever Riposte snapshot -->"), "Compact report has end marker")
SlashCmdList.FOREVERRIPOSTE("full")
W.runTimers()
local full = ns.UI.GetReport()
check(observed[2] == "full" and has(full, "- View: Full details and diagnostics"), "Full command uses full mode")
check(has(full, "<!-- End of Forever Riposte snapshot -->"), "Full report also has end marker")
SlashCmdList.FOREVERRIPOSTE("refresh")
W.runTimers()
check(observed[3] == "full", "Refresh preserves selected mode")
SlashCmdList.FOREVERRIPOSTE("")
W.runTimers()
check(observed[4] == "compact", "Bare slash command returns to compact")

local toggle, edit
for _, frame in ipairs(W.frames) do
    if frame.kind == "Button" and frame.text == "Full details" then toggle = frame end
    if frame.kind == "EditBox" then edit = frame end
end
check(toggle ~= nil, "Mode button is available")
toggle.scripts.OnClick()
check(not toggle.enabled, "Mode button disabled during collection")
toggle.scripts.OnClick()
W.runTimers()
check(#observed == 5 and observed[5] == "full", "Busy button cannot start a second collection")
check(toggle.text == "Compact view" and edit.text == ns.UI.GetReport(), "Mode button changes label without splitting copy")
local before = ns.UI.GetReport()
W.combat = true
toggle.scripts.OnClick()
check(ns.GetMode() == "full" and ns.UI.GetReport() == before, "Combat prevents mode collection and preserves report")
W.combat = false
ns.Refresh("invalid")
check(#W.timers == 0 and ns.UI.GetReport() == before, "Invalid mode cannot replace report")

-- Missing spell data may resolve during the bounded retry. Requests only use
-- observed IDs; duplicate requests and invalid/restricted identifiers are ignored.
local requested, ready, passes = {}, false, 0
C_Spell = {RequestLoadSpellData=function(id)
    requested[#requested + 1] = id
    C_Timer.After(0.05, function() ready = true end)
end}
ns.collectors = {{ id="spellfixture", title="Spell fixture", collect=function(s, ctx)
    passes = passes + 1
    if not ready then
        ctx.requestSpell(123)
        ctx.requestSpell(123)
        ctx.requestSpell({__secret=true})
        ctx.requestSpell(0)
        ctx.requestSpell(-1)
        ctx.requestSpell(1.5)
        R.field(s, "Description", nil, "not loaded")
    else R.field(s, "Description", "Synthetic effect now loaded") end
end}}
ns.Refresh("compact")
W.runTimers()
check(#requested == 1 and requested[1] == 123 and passes == 2, "One observed request resolves on retry")
check(has(ns.UI.GetReport(), "Synthetic effect now loaded"), "Loaded text reaches final report")

requested, passes = {}, 0
C_Spell.RequestLoadSpellData = function(id) requested[#requested + 1] = id end
ns.collectors = {{ id="bounded", title="Bounded spell data", collect=function(s, ctx)
    passes = passes + 1
    for id = 1, 601 do ctx.requestSpell(id) end
    R.note(s, "Still unavailable", "partial")
end}}
ns.Refresh()
local timers = W.runTimers()
check(#requested == 500 and passes == 3 and timers < 20, "Requests and total retries are bounded")
check(has(ns.UI.GetReport(), "601 observed spell IDs still lack readable descriptions"), "Missing data stays explicit")

requested, passes = {}, 0
local stable = ns.UI.GetReport()
ns.Refresh()
W.runOne()
W.combat = true
W.event("PLAYER_REGEN_DISABLED")
W.runTimers()
check(#requested == 500 and passes == 1, "Combat cancels further spell-loading passes")
check(ns.UI.GetReport() == stable, "Canceled collection preserves exact previous report")
W.combat = false
check(W.mutations == 0, "No gameplay mutation in release flows")
print("release flows: " .. checks .. " assertions passed")
