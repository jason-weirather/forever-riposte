-- Focused regression tests for tooltip supplementation and honest stat/aura coverage.
local ns = ...
local W, R = TestWoW, ns.Report
local assertions = 0
local function check(value, message)
    assertions = assertions + 1
    assert(value, message)
end
local function contains(text, fragment) return text:find(fragment, 1, true) ~= nil end
local secret = { __secret = true }
local native = { lines = {}, calls = 0, reads = 0, clears = 0 }
local createFrame = CreateFrame

-- This fixture models only the owned tooltip's supported operations. It is
-- deliberately not a game renderer and cannot prove live-client compatibility.
CreateFrame = function(kind, name, parent, template)
    if kind ~= "GameTooltip" then return createFrame(kind, name, parent, template) end
    check(name == "ForeverRiposteScanTooltip", "Use only the addon's own tooltip")
    check(template == "GameTooltipTemplate", "Use the native tooltip template")
    local frame = { name = name, shown = false }
    _G[name] = frame
    function frame:SetOwner(owner, anchor)
        check(owner == UIParent and anchor == "ANCHOR_NONE", "No shared-tooltip positioning changes")
    end
    function frame:SetAlpha(alpha) self.alpha = alpha end
    function frame:Hide() self.shown = false end
    function frame:ClearLines() native.clears = native.clears + 1 end
    function frame:NumLines() return native.count or #native.lines end
    local function set(self, ...)
        native.calls = native.calls + 1
        self.shown = true
        check(self.alpha == 0, "Helper must be invisible before any setter displays it")
        if native.fail then error("synthetic native setter failure") end
        for index = 1, 512 do
            local row = native.lines[index]
            _G[name .. "TextLeft" .. index] = row and { GetText = function()
                native.reads = native.reads + 1
                return row[1]
            end } or nil
            _G[name .. "TextRight" .. index] = row and row[2] and { GetText = function()
                native.reads = native.reads + 1
                return row[2]
            end } or nil
        end
    end
    frame.SetBagItem, frame.SetInventoryItem = set, set
    frame.SetUnitBuff, frame.SetUnitDebuff = set, set
    frame.SetSpellByID, frame.SetSpellBookItem = set, set
    return frame
end

local raw = { lines = {
    {type=22, leftText="Synthetic flask"},
    {type=44, leftText="Use: Restores 10 health."},
} }
C_TooltipInfo = {
    GetBagItem = function() return raw end,
    GetUnitBuff = function() return raw end,
    GetUnitDebuff = function() return raw end,
}
native.lines = {{"Synthetic flask"}, {"Use: Restores 10 health."}, {"Additional native requirement"}}
local lines, reason, metadata = ns.ReadTooltip(C_TooltipInfo.GetBagItem, 0, 1)
check(reason == nil and #lines == 3, "Retain structured lines and add unique readable native text")
check(metadata.nativeAdded == 1 and metadata.effectLines == 1, "Separate identified effect text from supplemental lines")
check(metadata.source == "structured + native tooltip", "Expose tooltip provenance")
check(metadata.entries[3].type == nil, "Never infer a type for supplemental native text")
check(not ForeverRiposteScanTooltip.shown, "Native helper hidden after the query")

local before = native.calls
raw = {lines={{leftText="Public title"}, {type=44, leftText=secret,
    args={{field="leftText", stringVal="Must never be read as fallback"}}}}}
native.lines = {{"Must never be read as fallback"}}
lines, reason, metadata = ns.ReadTooltip(C_TooltipInfo.GetBagItem, 0, 1)
check(native.calls == before, "Denied raw fields must never trigger native fallback")
check(#lines == 1 and lines[1] == "Public title" and reason ~= nil, "Preserve only readable raw text")
check(metadata.blocked, "Denied metadata blocks further effect fallbacks")

raw = secret
lines, reason, metadata = ns.ReadTooltip(C_TooltipInfo.GetBagItem, 0, 1)
check(lines == nil and reason == "restricted" and native.calls == before, "Entire restricted tooltip remains restricted")
raw = nil
lines, reason = ns.ReadTooltip(C_TooltipInfo.GetBagItem, 0, 1)
check(lines == nil and native.calls == before, "Absent raw tooltip is not silently replaced with another query route")

raw = {lines={{type=22, leftText="Readable title"}}}
native.lines = {{secret}}
lines, reason, metadata = ns.ReadTooltip(C_TooltipInfo.GetBagItem, 0, 1)
check(#lines == 1 and reason ~= nil and metadata.blocked, "All-secret native output still reports a gap")
check(lines[1] == "Readable title", "Secret FontString output is never rendered or stringified")
local section = R.section("native", "Native restriction")
ns.AddTooltip(section, C_TooltipInfo.GetBagItem, 0, 1)
check(section.status == "partial", "Secret-only native output cannot look complete")

native.count = secret
before = native.reads
lines, reason = ns.ReadTooltip(C_TooltipInfo.GetBagItem, 0, 1)
check(reason ~= nil and native.reads == before, "Restricted line counts are not used for iteration")
native.count = 900
native.lines = {}
for i = 1, 512 do native.lines[i] = {"Synthetic line " .. i} end
before = native.reads
lines, reason = ns.ReadTooltip(C_TooltipInfo.GetBagItem, 0, 1)
check(native.reads - before == 512 and #lines == 513, "Native text scan obeys the explicit bound")
check(contains(reason, "scan limit"), "Scan truncation is reported")

native.count, native.fail = nil, true
lines, reason = ns.ReadTooltip(C_TooltipInfo.GetBagItem, 0, 1)
check(#lines == 1 and contains(reason, "query failed"), "Native failure preserves raw text with an explicit issue")
check(not ForeverRiposteScanTooltip.shown, "Helper hidden even after native failure")
native.fail, native.lines = false, {{"Readable title"}}
before, W.combat = native.calls, true
lines, reason, metadata = ns.ReadTooltip(C_TooltipInfo.GetBagItem, 0, 1)
check(native.calls == before and metadata.nativeAdded == 0, "Never create or populate a helper during combat")
W.combat = false

raw = {lines={{leftText="Readable title"}, {type=19}}}
native.lines = {{"Readable title"}, {"Unclassified native text"}}
lines, reason, metadata = ns.ReadTooltip(C_TooltipInfo.GetBagItem, 0, 1)
check(reason ~= nil and metadata.nativeAdded == 1, "Native additions do not falsely certify unresolved typed lines")
check(metadata.effectLines == 0, "Native body text is not guessed to be a typed effect")

-- Names and duration rows alone do not satisfy aura-effect coverage.
local aura = { name="Synthetic Blessing", spellId=10, applications=0, expirationTime=0 }
C_UnitAuras = { GetAuraDataByIndex = function(_, index, filter)
    if index == 1 and filter == "HELPFUL" then return aura end
end }
raw = {lines={{type=13,leftText="Synthetic Blessing"}, {type=0,leftText="5 minutes remaining"}}}
native.lines = {{"Synthetic Blessing"}, {"5 minutes remaining"}}
local requests = {}
section = W.section(ns, "auras", {requestSpell=function(id) requests[#requests+1] = id end})
local markdown = W.markdown(ns, section)
check(section.status == "partial", "Names and timers alone must report partial aura effects")
check(contains(markdown, "| Aura records | complete | 1 |"), "Aura record collection can be complete independently")
check(contains(markdown, "| Identified aura effect text | partial | 0 / 1 |"), "Missing aura effect coverage is visible")
check(#requests == 1 and requests[1] == 10, "Request only an observed aura spell to populate missing text")

raw = {lines={{type=13,leftText="Synthetic Blessing"}, {type=34,leftText="Spirit increased by 3."}}}
native.lines = {{"Synthetic Blessing"}, {"Spirit increased by 3."}}
section = W.section(ns, "auras")
markdown = W.markdown(ns, section)
check(section.status == "complete", "Readable typed aura body can complete implemented effect coverage")
check(contains(markdown, "| Identified aura effect text | complete | 1 / 1 |"), "Typed effect count is independent of names")
aura.applications = secret
section = W.section(ns, "auras")
check(contains(W.markdown(ns,section), "| Aura records | partial | 1 |"), "Restricted aura record data is not complete")
aura.applications = 0

-- The suspicious combat return is retained verbatim in diagnostics, never scaled.
GetHealthRegen = function() return 7.598123456, 151.951 end
GetHealthRegenFromSpirit = function() return 8.442, 1.688 end
UnitArmor = function() return 300, 303, 303, 3 end
UnitResistance = function(_, index) return 0, 0, index == 0 and 303 or 5 end
GetSpellBonusDamage, GetSpellCritChance = function() return 27 end, function() return 5 end
section = W.section(ns, "statistics", {mode="full"})
markdown = W.markdown(ns,section)
check(contains(markdown, "| GetHealthRegen() | 1 | healthRegen | 7.598123456 |"), "Diagnostic source and exact return precision retained")
check(contains(markdown, "| GetHealthRegen() | 2 | combatHealthRegen | 151.951 |"), "Suspicious second return is not corrected by guessing")
check(contains(markdown, "| GetHealthRegenFromSpirit() | 2 | combatHealthRegen | 1.688 |"), "Source APIs cannot be confused")
check(contains(markdown, "Effective armor: 303") and not contains(markdown, "| Physical |"), "Armor is separate from magical resistance")
section = W.section(ns, "statistics", {mode="compact"})
markdown = W.markdown(ns,section)
check(not contains(markdown, "151.951") and contains(markdown, "raw API function names and return indices"), "Compact report defers unvalidated health regen to diagnostics")
check(W.mutations == 0, "Tooltip and stat collectors do not mutate gameplay")
print("Character/tooltip regression assertions: " .. assertions)
