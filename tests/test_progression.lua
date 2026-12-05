-- SPDX-License-Identifier: Apache-2.0
-- Native Lua 5.1 fixtures. The runner passes a freshly loaded addon namespace.
-- No WoW installation, network calls, or gameplay mutations are required.
local ns = ...
local assertions = 0

local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end

local function equal(actual, expected, message)
    expect(actual == expected, message .. ": expected " .. tostring(expected) ..
        ", got " .. tostring(actual))
end

local collectors = {}
for _, entry in ipairs(ns.collectors) do collectors[entry.id] = entry end

local function collect(id)
    local entry = assert(collectors[id], "Missing progression collector: " .. id)
    local section = ns.Report.section(entry.id, entry.title)
    entry.collect(section, {})
    return section
end

local function blocks(section, kind)
    local result = {}
    for _, block in ipairs(section.blocks) do
        if block.kind == kind then result[#result + 1] = block end
    end
    return result
end

local function fields(section, label)
    local result = {}
    for _, block in ipairs(section.blocks) do
        if block.kind == "field" and block.label == label then
            result[#result + 1] = block.value
        end
    end
    return result
end

local ids = {"quests", "completed_quests", "talents", "spellbook", "skills", "reputation", "lockouts"}

-- Force the missing-capability scenario regardless of the runner's defaults.
C_QuestLog, C_ClassTalents, C_Traits, C_SpellBook = nil, nil, nil, nil
C_SkillInfo, C_Reputation, C_Spell, Enum = nil, nil, nil, nil
GetNumSavedInstances, GetSavedInstanceInfo, GetSavedInstanceEncounterInfo = nil, nil, nil
GetNumTalentTabs, GetNumTalents, GetTalentInfo, GetTalentTabInfo = nil, nil, nil, nil
GetSpellInfo = nil
for _, id in ipairs(ids) do
    local section = collect(id)
    equal(section.status, "unsupported", id .. " without an API")
    equal(section.count, 0, id .. " without an API has no records")
end

-- A redacted table element makes a sparse array after Util sanitizes it.
local restricted = {}
issecretvalue = function(value) return value == restricted end
canaccessvalue = function(value) return value ~= restricted end
canaccesstable = function() return true end

local mutations = 0
local function forbidden()
    mutations = mutations + 1
    error("A read-only collector attempted a mutation or network request")
end

C_QuestLog = {
    GetNumQuestLogEntries = function() return 4, 3 end,
    GetInfo = function(index)
        if index == 1 then return {isHeader = true, title = "Zone", isCollapsed = false} end
        return {
            questID = 99 + index, title = "Quest [literal] | " .. index,
            level = 22, difficultyLevel = 23, suggestedGroup = 3,
            isHidden = false, isHeader = false,
        }
    end,
    IsComplete = function(id) return id == 102 end,
    IsFailed = function() return false end,
    GetQuestWatchType = function(id) if id == 101 then return 0 end end,
    GetQuestTagInfo = function() return {tagName = "Dungeon", isElite = true} end,
    GetQuestObjectives = function(id)
        if id == 101 then
            return {
                [1] = {text = "First | objective", type = "monster", numFulfilled = 2, numRequired = 8, finished = false},
                [2] = restricted,
                [3] = {text = "Second objective", type = "item", numFulfilled = 1, numRequired = 1, finished = true},
            }
        end
        return {}
    end,
    GetRequiredMoney = function() return 0 end,
    GetAllCompletedQuestIDs = function()
        return {[1] = 7, [2] = restricted, [4] = 3, [7] = 7, [9] = 11}
    end,
    RequestLoadQuestByID = forbidden,
    SetSelectedQuest = forbidden,
    ExpandQuestHeader = forbidden,
}

C_ClassTalents = {
    GetActiveConfigID = function() return 88 end,
    HasUnspentTalentPoints = function() return false, 0, 0 end,
}
C_Traits = {
    GetConfigInfo = function() return {name = "My build", treeIDs = {1}} end,
    GetTreeNodes = function() return {11, 12, 13} end,
    GetNodeInfo = function(_, id)
        if id == 13 then return {activeRank = 0, currentRank = 0} end
        return {
            activeRank = id == 11 and 2 or 0,
            currentRank = id == 11 and 2 or 1,
            maxRanks = 5, activeEntry = {entryID = id + 1000, rank = 2},
        }
    end,
    GetEntryInfo = function(_, id)
        if id == 1011 then return {definitionID = 5001} end
        return {subTreeID = 4}
    end,
    GetDefinitionInfo = function() return {spellID = 20, overrideName = "Improved healing"} end,
    GetTraitDescription = function(_, rank) return "Rank " .. rank .. " description." end,
    GetStagedChanges = function() return {12}, {}, {} end,
    SetSelection = forbidden,
    CommitConfig = forbidden,
}
C_Spell = {GetSpellName = function(id) return "Spell " .. id end,
    GetSpellInfo = function() return {castTime=1500} end}
GetSpellBaseCooldown = function() return 6000, 1500 end
Enum = {SpellBookSpellBank = {Player = 0, Pet = 1}}
C_SpellBook = {
    GetNumSpellBookSkillLines = function() return 1 end,
    GetSpellBookSkillLineInfo = function()
        return {name = "Holy", itemIndexOffset = 0, numSpellBookItems = 3}
    end,
    GetSpellBookItemInfo = function(slot, bank)
        if bank == 1 then
            return {spellID = 30, actionID = 30, name = "Pet bite", subName = "Rank 1", isPassive = false, isOffSpec = false}
        end
        if slot == 3 then
            return {actionID = 99, name = "Flyout", subName = "", isPassive = false, isOffSpec = false}
        end
        return {spellID = 19 + slot, actionID = 19 + slot, name = "Spell " .. slot,
            subName = "Rank 2", isPassive = false, isOffSpec = false}
    end,
    IsSpellKnown = function(id) return id ~= 21 end,
    GetSpellBookItemDescription = function() return "Spell text." end,
    GetSpellBookItemPowerCost = function(slot, bank)
        return {{name=bank == 1 and "FOCUS" or "MANA", cost=40, minCost=30,
            costPercent=5, costPerSec=1, requiredAuraID=123, hasRequiredAura=false}}
    end,
    HasPetSpells = function() return 1, "Pet" end,
}
C_SkillInfo = {
    GetNumSkillLines = function() return 2 end,
    GetSkillLineInfo = function(index)
        if index == 1 then return {isHeader = true, name = "Professions", isCollapsed = false} end
        return {name = "Engineering", skillID = 202, rank = 150, maxRank = 225,
            tempPoints = 0, modifier = 0, isHeader = false}
    end,
    ExpandSkillHeader = forbidden,
    SetSelectedSkill = forbidden,
}
C_Reputation = {
    GetNumFactions = function() return 2 end,
    GetFactionDataByIndex = function(index)
        if index == 1 then return {isHeader = true, name = "Horde", isCollapsed = false} end
        return {name = "Darkspear Trolls", factionID = 530, reaction = 5,
            currentStanding = 4000, currentReactionThreshold = 3000, nextReactionThreshold = 9000,
            isHeader = false, isWatched = true, atWarWith = false}
    end,
    ExpandFactionHeader = forbidden,
}
GetNumSavedInstances = function() return 1 end
GetSavedInstanceInfo = function()
    return "Zul Farrak", 132, 86400, 1, true, false, 0, false, 5, "Normal", 2, 1, nil, 209
end
GetSavedInstanceEncounterInfo = function(_, index)
    -- The second return is an artwork ID, not a boss ID.
    return "Boss " .. index, 100000 + index, index == 1
end
RequestRaidInfo = forbidden

local snapshots = {}
for _, id in ipairs(ids) do snapshots[id] = collect(id) end
local quest = snapshots.quests
equal(quest.count, 3, "Accepted quests exclude headers")
equal(fields(quest, "Quest-log group")[1], "Zone", "Quest retains its original log heading")
equal(quest.status, "partial", "Restricted objective marks quest section partial")
local objectives = blocks(quest, "table")[1].rows
equal(#objectives, 2, "Sparse objectives retain later readable entries")
equal(objectives[2][1], "Second objective", "Objective after redacted slot is preserved")
local tracked = fields(quest, "Tracked")
equal(tracked[1], "Yes", "Watch enum zero means tracked")
equal(tracked[2], "No", "Successful nil watch means untracked")
equal(tracked[3], "No", "Untracked quests are still included")
equal(fields(quest, "Objectives complete / ready to turn in")[2], "Yes", "Completion flag is retained")

equal(snapshots.completed_quests.count, 3, "Completed IDs are deduplicated")
equal(snapshots.completed_quests.status, "partial", "Redacted completion flag marks partial")
equal(blocks(snapshots.completed_quests, "text")[1].text, "3, 7, 11", "Completed IDs sort across sparse holes")

local talents = snapshots.talents
equal(talents.count, 2, "Only selected or staged talent nodes are retained")
equal(talents.status, "partial", "Pending edits are identified")
local talentRows = blocks(talents, "table")[1].rows
equal(talentRows[2][6], "0", "Active rank zero is preserved")
equal(talentRows[2][7], "1", "Staged current rank is reported separately")
equal(talentRows[1][4], "Improved healing", "Definition name is resolved")
equal(fields(talents, "Unspent class points")[1], "0", "Zero unspent points is known data")

local book = snapshots.spellbook
equal(book.count, 4, "Player spells, flyout and pet spell are included")
local spellRows = blocks(book, "table")[1].rows
equal(spellRows[2][6], "No", "Spellbook membership does not mean known")
equal(spellRows[3][6], "Not a spell", "Flyout action is not misclassified as a spell")
equal(spellRows[4][1], "Pet", "Pet bank is enumerated")
local mechanics = blocks(book, "table")[2].rows
equal(#mechanics, 2, "Only known active spells have mechanics")
equal(mechanics[1][5], "1.5", "Cast milliseconds converted to seconds")
equal(tonumber(mechanics[1][6]), 6, "Base cooldown milliseconds converted to seconds")
expect(mechanics[1][8]:find("MANA 40 (min 30)", 1, true), "Power cost is rank/slot-specific")
expect(mechanics[1][8]:find("requires aura 123 (present: No)", 1, true), "Conditional costs retain their condition")
equal(snapshots.skills.count, 1, "Profession rank is retained")
equal(snapshots.reputation.count, 1, "Reputation header is omitted")
equal(blocks(snapshots.reputation, "table")[1].rows[1][3], "Friendly", "Reputation reaction is readable")

local lockout = snapshots.lockouts
equal(lockout.count, 1, "Saved instance is retained")
local bosses = blocks(lockout, "table")[2]
equal(#bosses.headers, 3, "Artwork IDs are not exported as boss IDs")
equal(bosses.headers[3], "Killed", "Encounter table reports kill state")
equal(bosses.rows[1][3], "Yes", "Killed encounter is recognized")
equal(bosses.rows[2][3], "No", "Alive encounter remains false")

local sections = {}
for _, id in ipairs(ids) do sections[#sections + 1] = snapshots[id] end
local markdown = ns.Report.render({sections = sections, client = "Fixture", locale = "enUS", timestamp = "Fixture", elapsed = 0})
expect(markdown:find("Quest \\[literal\\] \\|", 1, true), "Quest Markdown punctuation is escaped")
expect(markdown:find("First \\| objective", 1, true), "Objective pipes cannot create table columns")
expect(markdown:find("3, 7, 11", 1, true), "Completed ID list reaches rendered Markdown")
equal(mutations, 0, "Populated collection never mutates game state or requests data")

-- Missing counts/data must not be mistaken for known empty collections.
C_QuestLog.GetNumQuestLogEntries = function() return nil, nil end
C_SkillInfo.GetNumSkillLines = function() return nil end
GetNumSavedInstances = function() return nil end
for _, id in ipairs({"quests", "skills", "lockouts"}) do
    equal(collect(id).status, "partial", id .. " nil count remains partial")
end
C_QuestLog.GetNumQuestLogEntries = function() return 1, 1 end
C_QuestLog.GetInfo = function() error("Unavailable fixture API") end
quest = collect("quests")
equal(quest.status, "partial", "Throwing quest API is isolated")
equal(quest.count, 0, "Throwing quest API does not invent records")

C_QuestLog.GetInfo = function() return {isHeader = true, isCollapsed = true, title = "Zone"} end
quest = collect("quests")
equal(quest.status, "partial", "Collapsed quests expose incomplete enumeration")
equal(quest.count, 0, "Collapsed header is not treated as a quest")
equal(mutations, 0, "Collapsed quest header is never expanded")

GetNumSavedInstances = function() return 1 end
GetSavedInstanceInfo = function() return nil end
lockout = collect("lockouts")
equal(lockout.count, 0, "Nil lockout records are not fabricated")
equal(lockout.status, "partial", "Nil lockout record is partial")

C_QuestLog.GetAllCompletedQuestIDs = function() return {1, 2, "bad", 2, 0, -1, 3} end
local completed = collect("completed_quests")
equal(completed.count, 3, "Invalid completed IDs are excluded")
equal(completed.status, "partial", "Invalid completed IDs expose incomplete data")

C_Traits.GetNodeInfo = function() return {} end
talents = collect("talents")
equal(talents.count, 0, "Unavailable node ranks do not invent selections")
equal(talents.status, "partial", "Unavailable node ranks are partial")

C_ClassTalents, C_Traits = nil, nil
GetNumTalentTabs = function() return 1 end
GetNumTalents = function() return 1 end
GetTalentInfo = function() return nil end
talents = collect("talents")
equal(talents.count, 0, "Unavailable legacy talents are not fabricated")
equal(talents.status, "partial", "Unavailable legacy talents are partial")
GetTalentInfo = function() return "Improved Test", 1, 1, 1, 2, 5 end
talents = collect("talents")
equal(talents.count, 1, "Legacy purchased talents remain supported")
equal(talents.status, "complete", "Readable legacy talents are complete")
equal(blocks(talents, "table")[1].rows[1][3], "2", "Legacy rank index is correct")

-- Genuine zero counts are empty, while restricted/missing values stay distinct.
C_QuestLog.GetNumQuestLogEntries = function() return 0, 0 end
C_QuestLog.GetAllCompletedQuestIDs = function() return {} end
C_SpellBook.GetNumSpellBookSkillLines = function() return 0 end
C_SpellBook.HasPetSpells = function() end
C_SkillInfo.GetNumSkillLines = function() return 0 end
C_Reputation.GetNumFactions = function() return 0 end
GetNumSavedInstances = function() return 0 end
for _, id in ipairs({"quests", "completed_quests", "spellbook", "skills", "reputation", "lockouts"}) do
    local section = collect(id)
    equal(section.count, 0, id .. " has a known zero count")
    equal(section.status, "empty", id .. " genuine empty state")
end
equal(mutations, 0, "All progression fixtures remain read-only")

print("progression: " .. assertions .. " assertions passed")
return assertions
