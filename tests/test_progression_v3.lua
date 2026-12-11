-- SPDX-License-Identifier: Apache-2.0
-- Synthetic source rows; no player's export or account information is embedded.
local ns = ...
local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end
local function equal(actual, expected, message)
    expect(actual == expected, message .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual))
end
local function collect(id, mode, requestSpell)
    for _, entry in ipairs(ns.collectors) do
        if entry.id == id then
            local section = ns.Report.section(entry.id, entry.title)
            entry.collect(section, {mode = mode or "compact", requestSpell = requestSpell})
            return section
        end
    end
    error("Missing collector " .. id)
end
local function tables(section)
    local found = {}
    for _, block in ipairs(section.blocks) do
        if block.kind == "table" then found[#found + 1] = block end
    end
    return found
end
local function field(section, label)
    for _, block in ipairs(section.blocks) do
        if block.kind == "field" and block.label == label then return block.value end
    end
end
local function notes(section)
    local found = {}
    for _, block in ipairs(section.blocks) do
        if block.kind == "note" then found[#found + 1] = block.text end
    end
    return table.concat(found, "\n")
end

local mutations = 0
local function forbidden()
    mutations = mutations + 1
    error("The collector attempted to change the skill or quest UI")
end
local function skill(id, parent, name, rank)
    return {skillID = id, parentSkillLineID = parent, name = name, isHeader = false,
        rank = rank or 20, maxRank = 75, tempPoints = 0, modifier = 0, description = "Synthetic skill."}
end
local records = {
    {isHeader = true, isCollapsed = false, name = "Professions"},
    skill(500, 50, "Workshop"), -- child appears before parent in the real enumeration
    skill(50, 0, "Workshop"),
    skill(60, 0, "Foraging"),
    skill(600, 60, "Foraging"),
    skill(60, 0, "Foraging"), -- exact same ID and complete displayed state
}
C_SkillInfo = {
    GetNumSkillLines = function() return #records end,
    GetSkillLineInfo = function(index) return records[index] end,
    ExpandSkillHeader = forbidden, CollapseSkillHeader = forbidden,
    SetSelectedSkill = forbidden, AbandonSkill = forbidden,
}
local compact, full = collect("skills"), collect("skills", "full")
equal(compact.status, "complete", "Linked complete skills remain complete")
equal(compact.count, 2, "Parent-child links and identical repeated IDs collapse")
equal(full.count, 5, "Full mode preserves every original non-header row")
equal(#tables(compact)[1].headers, 3, "All-known-zero modifiers need no repeated columns")
equal(tables(compact)[1].rows[1][2], "Workshop", "Compact skill has a readable name without source IDs")
equal(tables(compact)[1].rows[1][3], "20 / 75", "Compact skill retains current rank and cap")
equal(tables(full)[1].rows[1][3], "500", "Full mode retains child ID")
equal(tables(full)[1].rows[1][4], "50", "Full mode retains authoritative parent ID")
equal(tables(full)[1].rows[1][5], "2", "Full source indices include skipped headers")
expect(notes(compact):find("3 repeated skill rows", 1, true), "Compaction is disclosed")

records = {skill(70, 0, "Same name"), skill(71, 0, "Same name")}
compact = collect("skills")
equal(compact.count, 2, "Equal names and ranks without a client link are not merged")
expect(tables(compact)[1].rows[1][2]:find("ID 70", 1, true), "Unmerged same-name identities remain distinguishable")
expect(tables(compact)[1].rows[2][2]:find("ID 71", 1, true), "Both unrelated IDs are distinguishable")

records = {skill(80, 0, "Linked"), skill(800, 80, "Linked", 21)}
compact = collect("skills")
equal(compact.count, 2, "A linked child with a different rank stays separate")
records[2].rank = 20
records[2].modifier = 3
compact = collect("skills")
equal(compact.count, 2, "A linked child with a different modifier stays separate")
equal(tables(compact)[1].headers[4], "Modifier", "Nonzero modifiers remain visible")
equal(tables(compact)[1].rows[2][4], "3", "Modifier value is retained")
records[2].modifier = 0
records[2].description = "A distinct description."
equal(collect("skills").count, 2, "Different descriptions do not collapse")

records = {skill(90, 0, "Incomplete"), skill(900, 90, "Incomplete")}
records[2].tempPoints = nil
compact = collect("skills")
equal(compact.count, 2, "Missing rank modifiers are not interpreted as zero or merged")
equal(compact.status, "partial", "Missing required rank fields are explicit")
equal(tables(compact)[1].headers[4], "Temporary points", "Unavailable modifiers remain visible")
equal(tables(compact)[1].rows[2][4], "Unavailable", "Unavailable is preserved")

local restricted = setmetatable({}, {__tostring = function() error("Secret string conversion") end})
issecretvalue = function(value) return value == restricted end
canaccessvalue = function(value) return value ~= restricted end
canaccesstable = function() return true end
records = {skill(100, 0, "Restricted"), skill(1000, 100, "Restricted")}
records[2].parentSkillLineID = restricted
compact = collect("skills")
equal(compact.count, 2, "A denied parent link is never inferred from the name")
equal(compact.status, "partial", "A denied parent link remains partial")
expect(not notes(compact):find("repeated skill rows", 1, true), "Denied relations are not claimed as deduplicated")

records = {skill(110, 0, "Conflicting", 20), skill(110, 0, "Conflicting", 21), skill(1100, 110, "Conflicting", 20)}
compact, full = collect("skills"), collect("skills", "full")
equal(compact.count, 3, "Conflicting same-ID records prevent parent-link consolidation")
equal(compact.status, "partial", "Conflicting skill records are called out")
equal(full.status, "partial", "Diagnostics retain the same conflict warning")

C_QuestLog = {
    GetNumQuestLogEntries = function() return 1, 1 end,
    GetInfo = function() return {questID = 1234, title = "Synthetic skill objective", level = 8,
        isHeader = false, isHidden = false} end,
    IsComplete = function() return false end,
    IsFailed = function() return false end,
    GetQuestWatchType = function() return nil end,
    GetQuestObjectives = function() return {{text = "Raise a skill to 20", type = "object",
        numFulfilled = 1, numRequired = 1, finished = false}} end,
    GetRequiredMoney = function() return 0 end,
    SetSelectedQuest = forbidden, ExpandQuestHeader = forbidden,
}
local quest = collect("quests")
equal(field(quest, "Quest complete (client flag)"), "No", "Quest flag stays false even with 1/1 objective")
equal(tables(quest)[1].rows[1][3], "1", "Numeric objective count is retained")
equal(tables(quest)[1].rows[1][4], "1", "Numeric objective target is retained")
equal(tables(quest)[1].rows[1][5], "No", "Explicit objective completion stays false")
expect(notes(quest):find("Objective counts do not override", 1, true), "Report explains conflicting count/flag values")
C_QuestLog.IsComplete = function() return restricted end
quest = collect("quests")
expect(field(quest, "Quest complete (client flag)"):find("Unavailable", 1, true), "Restricted completion remains unavailable")
equal(quest.status, "partial", "Restricted completion is not a completed quest")

Enum = {SpellBookSpellBank = {Player = 0, Pet = 1}}
C_SpellBook = {
    GetNumSpellBookSkillLines = function() return 1 end,
    GetSpellBookSkillLineInfo = function() return {name = "Synthetic", itemIndexOffset = 0, numSpellBookItems = 1} end,
    GetSpellBookItemInfo = function() return {spellID = 123, name = "Sustained effect", subName = "Rank 1",
        isPassive = false, isOffSpec = false} end,
    IsSpellKnown = function() return true end,
    GetSpellBookItemPowerCost = function() return {{name = "MANA", cost = 10}} end,
    GetSpellBookItemDescription = function() return "An effect that lasts several seconds." end,
}
C_Spell = {GetSpellInfo = function() return {castTime = 0} end}
GetSpellBaseCooldown = function() return 10000, 1500 end
local spellbook = collect("spellbook")
equal(tables(spellbook)[2].rows[1][5], "0", "Zero reported cast time is preserved")
expect(notes(spellbook):find("zero cast time does not imply an immediately completed effect", 1, true), "Zero cast time is not equated with effect duration")
expect(notes(spellbook):find("channel time, effect duration and interruption conditions", 1, true), "Missing duration/channel fields are explicit")
expect(notes(spellbook):find("whether they include current gear or talent bonuses has not been validated", 1, true), "Description scaling remains unvalidated")
local requests = {}
local function requestSpell(id) requests[#requests + 1] = id end
C_SpellBook.GetSpellBookItemDescription = function() return "" end
spellbook = collect("spellbook", "compact", requestSpell)
equal(#requests, 1, "A successful empty known description can request its observed spell ID")
equal(requests[1], 123, "Spell request retains the observed ID")
equal(spellbook.status, "partial", "Missing spell text is incomplete even with a readable spell record")
C_SpellBook.GetSpellBookItemDescription = function() return restricted end
collect("spellbook", "compact", requestSpell)
equal(#requests, 1, "A denied description never triggers a load request")
C_SpellBook.GetSpellBookItemDescription = function() error("Rejected by fixture") end
collect("spellbook", "compact", requestSpell)
equal(#requests, 1, "A failed description read never triggers a load request")
C_SpellBook.GetSpellBookItemDescription = function() return "" end
C_SpellBook.IsSpellKnown = function() return false end
collect("spellbook", "compact", requestSpell)
equal(#requests, 1, "Unknown spell records do not request data")
equal(mutations, 0, "No progression fixture changes UI state or gameplay")
print("progression v3: " .. assertions .. " assertions passed")
return assertions
