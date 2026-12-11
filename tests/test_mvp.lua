-- End-to-end fixtures for the real collectors, scheduler and native-UI adapter.
local ns = ...
local W, R, U = TestWoW, ns.Report, ns.Util
local assertions = 0
local function check(value, message)
    assertions = assertions + 1
    assert(value, message)
end
local function contains(text, needle) return text:find(needle, 1, true) ~= nil end
local function rendered(id, ctx) return W.markdown(ns, W.section(ns, id, ctx)) end

local class, hasPet = "Priest", false
UnitName = function(unit) return unit == "pet" and "Pip" or "Dixie" end
GetRealmName = function() return "Fixture Realm" end
UnitRace = function() return "Human", "Human" end
UnitClass = function() return class, class:upper() end
UnitFactionGroup = function() return "Alliance", "Alliance" end
UnitLevel = function() return 35 end
UnitXP = function() return 12345 end
UnitXPMax = function() return 67890 end
GetXPExhaustion = function() return nil end
GetMoney = function() return 123456 end
GetZoneText = function() return "Stormwind City" end
GetSubZoneText = function() return "Cathedral Square" end
GetBindLocation = function() return "Goldshire" end
GetInstanceInfo = function() return "Stormwind City", "none", 0, "", 0, 0, false, 0 end
GetGuildInfo = function() return nil end
C_Map = {GetBestMapForUnit=function() return 84 end,
    GetPlayerMapPosition=function() return {x=0.45678, y=0.12345, GetXY=function() error("No method copying needed") end} end}
UnitHealthMax = function() return 1200 end
UnitPowerType = function() return 0, "MANA" end
UnitPowerMax = function() return 2100 end
UnitStat = function(_, i) return i * 10, i * 10 + 5, 5, 0 end
UnitArmor = function() return 300, 350, 325, 50 end
UnitAttackPower = function() return 50, 10, 0 end
UnitRangedAttackPower = UnitAttackPower
UnitAttackSpeed = function() return 2.5, nil, 1.8 end
UnitDamage = function() return 15, 25, 0, 0, 1, 0, 1 end
for _, name in ipairs({"GetCritChance", "GetRangedCritChance", "GetMeleeHaste", "GetRangedHaste",
    "UnitSpellHaste", "GetDodgeChance", "GetParryChance", "GetBlockChance", "GetHitModifier"}) do
    _G[name] = function() return 3.5 end
end
GetSpellBonusHealing = function() return 42 end
GetManaRegen = function() return 12, 4 end
GetPowerRegen = function() return 12, 4 end
GetHealthRegen = function() return 7.298013, 1.2 end
GetHealthRegenFromSpirit = function() return 5.5, 0 end
GetSpellBonusDamage = function(school) return school * 5 end
GetSpellCritChance = function() return 4.25 end
UnitResistance = function() return 1, 2, 3, 4 end
UnitExists = function(unit) return unit == "pet" and hasPet end
UnitCreatureFamily = function() return "Imp" end
C_UnitAuras = { GetAuraDataByIndex = function(_, index, filter)
    if index == 1 and filter == "HELPFUL" then
        return { name = "Power Word: Fortitude", spellId = 1243, applications = 1, expirationTime = W.clock + 600 }
    end
end }

local linkA = "|cff00ff00|Hitem:100:0:0:0:0:0:1:0:35|h[Scholar's Hood]|h|r"
local linkB = "|cff00ff00|Hitem:100:0:0:0:0:0:999:0:35|h[Scholar's Hood of Spirit]|h|r"
local potion = "|cffffffff|Hitem:200:0:0:0:0:0:0:0:35|h[Healing Potion]|h|r"
local cached, loads = true, 0
local ids = {[1] = 100}
GetInventoryItemID = function(_, slot) return ids[slot] end
GetInventoryItemLink = function(_, slot) return ids[slot] and linkA end
GetInventoryItemCount = function() return 1 end
GetInventoryItemDurability = function() return 24, 30 end
GetInventorySlotInfo = function() return nil end
local queries = {}
C_Item = {
    GetItemInfo = function(query)
        queries[#queries + 1] = query
        local id = type(query) == "number" and query or tonumber(query:match("item:(%d+)"))
        if id == 200 and not cached then return end
        local link = id == 200 and potion or query == linkB and linkB or linkA
        local name = id == 200 and "Healing Potion" or query == linkB and "Scholar's Hood of Spirit" or "Scholar's Hood"
        return name, link, 2, 35, 30, "Armor", "Cloth", 1, "INVTYPE_HEAD", 123, 1000, 4, 1, 2, 0, nil, false, ""
    end,
    GetItemStats = function(link)
        if link == potion then return {} end
        return { ITEM_MOD_INTELLECT_SHORT = link == linkA and 7 or 4,
            ITEM_MOD_SPIRIT_SHORT = link == linkB and 8 or 2 }
    end,
    GetDetailedItemLevelInfo = function() return 35 end,
    GetItemSpell = function(link) if link == potion then return "Healing", 439 end end,
    RequestLoadItemDataByID = function(id)
        loads = loads + 1
        check(id == 200, "Only an observed uncached item is requested")
        C_Timer.After(0.05, function() cached = true end)
    end,
}
ITEM_MOD_INTELLECT_SHORT, ITEM_MOD_SPIRIT_SHORT = "Intellect", "Spirit"
C_Spell = {GetSpellDescription = function(id) if id == 439 then return "Restores 120 to 160 health." end end}
C_Container = {
    GetContainerNumSlots = function(bag) return bag == 0 and 3 or bag == 1 and 4 or 0 end,
    GetBagName = function(bag) return bag == 0 and "Backpack" or nil end,
    GetContainerNumFreeSlots = function(bag) return bag == 0 and 1 or 4 end,
    GetContainerItemInfo = function(bag, slot)
        if bag == 0 and slot == 1 then return {itemID=100, itemName="Scholar's Hood of Spirit", hyperlink=linkB, stackCount=1, isBound=false, isLocked=false} end
        if bag == 0 and slot == 2 then return {itemID=200, itemName="Healing Potion", hyperlink=potion, stackCount=5, isBound=false, isLocked=false} end
    end,
    GetContainerItemDurability = function(bag, slot) if slot == 1 then return 30, 30 end end,
}
C_TooltipInfo = {
    GetInventoryItem = function() return {lines={{leftText="Scholar's Hood"}, {leftText="+7 Intellect"}, {leftText="Equip: Restores 2 mana per 5 sec."}}} end,
    GetBagItem = function(_, slot) return {lines={{leftText=slot == 1 and "+8 Spirit" or "Use: Restores health."}}} end,
    GetUnitBuff = function() return {lines={{leftText="Power Word: Fortitude"}, {leftText="Stamina increased.\n\n10 minutes remaining."}}} end,
    GetUnitDebuff = function() return {lines={}} end,
}
GetNumSavedInstances = function() return 0 end
GetSavedInstanceInfo = function() return nil end
RequestRaidInfo = function() C_Timer.After(0.02, function() W.event("UPDATE_INSTANCE_INFO") end) end

local character = rendered("character")
check(contains(character, "Dixie") and contains(character, "Priest"), "Priest identity")
check(contains(character, "12g 34s 56c"), "Money units")
check(contains(character, "Map X, Y (0-100): 45.68, 12.35"), "Readable map coordinates")
local positionFn = C_Map.GetPlayerMapPosition
C_Map.GetPlayerMapPosition = function() return {x={__secret=true}, y=0.1} end
check(contains(rendered("character"), "Map X, Y (0-100): Unavailable"), "Restricted coordinate is not exported")
C_Map.GetPlayerMapPosition = positionFn
check(contains(character, "Rested experience: None reported"), "A successful nil can represent absent rested XP")
local stats = rendered("statistics")
check(contains(stats, "Current health: Unavailable (restricted by client)"), "Restricted live health is explicit")
check(contains(stats, "| Holy | 10 | 4.25% | 3 |"), "Resistance uses effective return three")
check(contains(stats, "Effective armor: 350"), "Armor tuple mapping")
check(contains(stats, "Current (API)"), "No unverified base attribute label")
check(contains(stats, "| GetHealthRegen() | 1 | healthRegen | 7.298013 |"), "Diagnostic health regeneration preserves raw value and source")
check(contains(stats, "| GetHealthRegen() | 2 | combatHealthRegen | 1.2 |"), "Combat return has explicit API provenance")
check(contains(stats, "| GetHealthRegenFromSpirit() | 2 | combatHealthRegen | 0 |"), "Spirit diagnostic retains zero and source")
check(not contains(stats, "Primary resource base regeneration"), "Do not duplicate mana regeneration")
check(contains(rendered("auras"), "Stamina increased.\n\n10 minutes remaining."), "Tooltip blank lines survive")
check(W.section(ns, "pet").status == "empty", "Unsummoned pet is empty")
class, hasPet = "Warlock", true
check(contains(rendered("character"), "Warlock"), "Warlock identity")
check(contains(rendered("pet"), "Pip") and contains(rendered("pet"), "Imp"), "Summoned warlock pet")

local equipment = rendered("equipment")
local bags = rendered("bags")
check(contains(equipment, "item:100:0:0:0:0:0:1:0:35"), "Equipped variant is preserved")
check(contains(bags, "item:100:0:0:0:0:0:999:0:35"), "Bag variant with same ID is preserved")
check(contains(equipment, "| Intellect | 7 |"), "Equipped stats")
check(contains(bags, "| Spirit | 8 |"), "Bag suffix stats")
check(contains(bags, "Count: 5") and contains(bags, "Associated item spell ID: 439"), "Consumable count and use spell")
check(W.section(ns, "bags").count == 2, "Empty slots are not invented records")
for _, query in ipairs(queries) do check(type(query) == "string", "Full links, not just IDs, select item variants") end

-- Associated item-spell descriptions and conservative inventory grouping.
check(contains(bags, "Restores 120 to 160 health."), "Public associated spell description")
local originalInfo, originalDurability = C_Container.GetContainerItemInfo, C_Container.GetContainerItemDurability
C_Container.GetContainerItemInfo = function(bag, slot)
    if bag == 0 and slot == 3 then
        return {itemID=200, itemName="Healing Potion", hyperlink=potion, stackCount=7, isBound=false, isLocked=false}
    end
    return originalInfo(bag, slot)
end
local merged = rendered("bags")
check(contains(merged, "Count: 12") and contains(merged, "0:2 x5, 0:3 x7"), "Identical readable stacks merge across slots")
check(contains(merged, "Item groups: 2") and contains(merged, "Occupied slots: 3"), "Groups preserve distinct slot counts")
local duplicateInfo = C_Container.GetContainerItemInfo
C_Container.GetContainerItemInfo = function(bag, slot)
    local info = duplicateInfo(bag, slot)
    if info and slot == 3 then info.isBound = true end
    return info
end
check(contains(rendered("bags"), "Item groups: 3"), "Different binding prevents merging")
C_Container.GetContainerItemInfo = function(bag, slot)
    local info = duplicateInfo(bag, slot)
    if info and slot == 3 then info.isLocked = true end
    return info
end
check(contains(rendered("bags"), "Item groups: 3"), "Different client lock flags prevent merging")
C_Container.GetContainerItemInfo = function(bag, slot)
    local info = duplicateInfo(bag, slot)
    if info and slot == 3 then info.isLocked = nil end
    return info
end
check(contains(rendered("bags"), "Item groups: 3"), "Incomplete records do not merge")
C_Container.GetContainerItemInfo = duplicateInfo
C_Container.GetContainerItemDurability = function(bag, slot)
    if slot == 3 then return 20, 30 end
    return originalDurability(bag, slot)
end
check(contains(rendered("bags"), "Item groups: 3"), "Different durability prevents merging")
C_Container.GetContainerItemDurability = originalDurability
C_Container.GetContainerItemInfo = originalInfo
ItemLocation = {CreateFromBagAndSlot=function(_,bag,slot) return {bag=bag,slot=slot} end}
C_Spell.GetSpellDescriptionForItemLocation = function(id, loc)
    assert(id == 439 and loc.bag == 0 and loc.slot == 2)
    return "Restores 155 health for this item."
end
local specific = rendered("bags")
check(contains(specific, "Associated spell description (item location): Restores 155 health for this item."), "Location-specific description")
C_Spell.GetSpellDescriptionForItemLocation = function() return {__secret=true} end
local denied = rendered("bags")
check(contains(denied, "Associated spell description (item location): Unavailable") and not contains(denied, "120 to 160"), "No alternate description after denied specific query")
C_Spell.GetSpellDescriptionForItemLocation = nil
ItemLocation = nil

-- Restriction and failure paths retain uncertainty rather than claiming emptiness.
local normalInfo = C_Container.GetContainerItemInfo
C_Container.GetContainerItemInfo = function() return {__secret=true} end
check(W.section(ns, "bags").status == "partial", "Restricted slots remain partial")
C_Container.GetContainerItemInfo = function() error("simulated item API failure") end
check(W.section(ns, "bags").status == "partial", "Failed slots remain partial")
C_Container.GetContainerItemInfo = normalInfo

-- First full pass resolves an uncached observed item through one bounded request.
cached, loads = false, 0
SlashCmdList.FOREVERRIPOSTE("")
check(ns.UI.GetReport() == "", "No premature half-built report")
W.runTimers()
local report = ns.UI.GetReport()
check(contains(report, "Dixie") and contains(report, "Healing Potion"), "Full export completes")
check(contains(report, "<!-- End of Forever Riposte snapshot -->"), "End marker present")
check(not contains(report, "still lack full details"), "Loaded item resolves before final export")
check(loads == 1, "Each observed missing item requested once per export")
check(not contains(report, "refresh has not been confirmed"), "Instance cache update confirmed")
check(W.mutations == 0, "No gameplay mutations or forbidden health reads")

-- Real UI adapter flows over mock widgets, distinct from visual verification.
local edit, selectAll, refresh, previous, nextButton, close
for _, frame in ipairs(W.frames) do
    if frame.kind == "EditBox" then edit = frame end
    if frame.kind == "Button" then
        if frame.text == "Select all" then selectAll = frame end
        if frame.text == "Refresh" then refresh = frame end
        if frame.text == "Previous" then previous = frame end
        if frame.text == "Next" then nextButton = frame end
        if frame.text == "Close" then close = frame end
    end
end
check(edit and selectAll and refresh and close and not previous and not nextButton, "Single-copy controls created")
local large = string.rep("Synthetic UTF-8: 猫 🐾\n", 5000) .. "<!-- End of Forever Riposte snapshot -->\n"
ns.UI.SetReport(large)
check(edit.text == large and selectAll.enabled, "One widget retains all bytes")
selectAll.scripts.OnClick()
check(edit.focus and edit.selection[1] == 0 and edit.selection[2] == nil, "Select all uses native full selection")
edit.text = "accidental typing"
edit.scripts.OnTextChanged(edit, true)
check(edit.text == large, "Accidental edits cannot change the report")
-- Model a client with an unexpected edit box limit. Do not silently export
-- a truncated string, and preserve the original report in addon memory.
local setText = edit.SetText
edit.SetText = function(self, value) setText(self, value:sub(1, 24000)) end
ns.UI.SetReport(large)
check(not selectAll.enabled and edit.text == "" and ns.UI.GetReport() == large, "Unexpected native truncation is detected and not offered for copy")
edit.SetText = setText
ns.UI.SetReport(large)
check(edit.text == large and selectAll.enabled, "A later successful report restores the copy control")
close.scripts.OnClick()
check(not ForeverRiposteExportFrame.shown and not edit.focus, "Closing releases edit focus")
ns.UI.SetReport(report)

-- Combat cancellation, stale callbacks, errors, and persistent missing data.
W.combat = true
ns.Refresh()
check(#W.timers == 0 and ns.UI.GetReport() == report, "Combat prevents collection and preserves report")
W.combat = false
ns.Refresh()
W.runOne()
W.combat = true
W.event("PLAYER_REGEN_DISABLED")
W.runTimers()
check(ns.UI.GetReport() == report and refresh.enabled, "Combat abort preserves the prior report and clears busy")
W.combat = false

local originals = ns.collectors
local runs = 0
ns.collectors = {{id="fixture", title="Fixture", collect=function(s)
    runs = runs + 1
    R.field(s, "Value", runs)
end}}
ns.Refresh()
ns.Refresh()
W.runTimers()
check(runs == 1, "New refresh invalidates callbacks from an older refresh")

ns.collectors = {
    {id="failure", title="Failing section", collect=function() error("synthetic") end},
    {id="after", title="Following section", collect=function(s) R.field(s, "Still collected", true) end},
}
ns.Refresh()
W.runTimers()
check(contains(ns.UI.GetReport(), "| Failing section | error |"), "Collector errors are isolated")
check(contains(ns.UI.GetReport(), "Still collected: Yes"), "Collection continues after a failure")

ns.collectors = originals
cached, loads = false, 0
C_Item.RequestLoadItemDataByID = function() loads = loads + 1 end
RequestRaidInfo = function() end
ns.Refresh()
W.event("BAG_UPDATE_DELAYED")
local callbacks = W.runTimers()
check(loads == 1 and callbacks < 100, "Missing data retries stay bounded")
check(contains(ns.UI.GetReport(), "1 item IDs still lack full details"), "Pending item coverage is explicit")
check(contains(ns.UI.GetReport(), "Character state changed during collection"), "Snapshot consistency caveat")
check(contains(ns.UI.GetReport(), "refresh has not been confirmed"), "Unconfirmed lockout freshness is explicit")
check(W.mutations == 0, "No gameplay side effects across all paths")
print("MVP integration: " .. assertions .. " assertions passed")
return assertions
