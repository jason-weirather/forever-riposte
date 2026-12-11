-- SPDX-License-Identifier: Apache-2.0
-- Read-only progression collectors. Every game API result crosses Util's
-- secret-value boundary before it is inspected, sorted, or rendered.
local _, ns = ...
local U, R = ns.Util, ns.Report

local function text(value, reason)
    return U.text(value, reason)
end

local function yesno(value)
    if value == true then return "Yes" end
    if value == false then return "No" end
    return text(nil)
end

-- Sanitization can leave holes in arrays. ipairs/# must not silently discard
-- readable entries after a restricted or unavailable element.
local function array(value)
    local keys, result = {}, {}
    if type(value) ~= "table" then return result end
    for key in pairs(value) do
        if type(key) == "number" and key >= 1 and key == math.floor(key) then
            keys[#keys + 1] = key
        end
    end
    table.sort(keys)
    for _, key in ipairs(keys) do result[#result + 1] = value[key] end
    return result
end

local function issue(issues, label, reason)
    if reason then issues[label .. ": " .. text(nil, reason)] = true end
end

local function call(issues, label, fn, ...)
    local values, reason = U.call(fn, ...)
    issue(issues, label, reason)
    return values, reason
end

local function one(issues, label, fn, ...)
    local value, reason = U.one(fn, ...)
    issue(issues, label, reason)
    return value, reason
end

local function finish(section, issues)
    local messages = {}
    for message in pairs(issues) do messages[#messages + 1] = message end
    table.sort(messages)
    if #messages > 0 then
        R.note(section, table.concat(messages, "; "), "partial")
    end
end

local function count(section, value, maximum, label)
    value = U.number(value)
    if not value or value < 0 or value ~= math.floor(value) then
        R.note(section, label .. " count is unavailable.", "partial")
        return 0
    end
    if value > maximum then
        R.note(section, label .. " exceeded the scan limit of " .. maximum ..
            "; this section is incomplete.", "partial")
        return maximum
    end
    return value
end

local function empty(section, issues, message)
    if next(issues) or section.status == "partial" then
        R.note(section, "No readable records were returned.", "partial")
    else
        R.note(section, message, "empty")
    end
end

local function spellName(issues, spellID)
    if not spellID then return nil end
    if C_Spell and type(C_Spell.GetSpellName) == "function" then
        return one(issues, "Spell names", C_Spell.GetSpellName, spellID)
    elseif C_Spell and type(C_Spell.GetSpellInfo) == "function" then
        local info = one(issues, "Spell names", C_Spell.GetSpellInfo, spellID)
        return type(info) == "table" and info.name or nil
    elseif type(GetSpellInfo) == "function" then
        return one(issues, "Spell names", GetSpellInfo, spellID)
    end
end

ns.RegisterCollector("quests", "Active quests", function(section)
    section.count = 0
    local api, issues = C_QuestLog, {}
    if not api or type(api.GetNumQuestLogEntries) ~= "function" or
        type(api.GetInfo) ~= "function" then
        R.note(section, "The current quest-log API is not available.", "unsupported")
        return
    end

    local sizes = call(issues, "Quest-log counts", api.GetNumQuestLogEntries)
    local total = count(section, sizes and sizes[1], 2000, "Quest-log entry")
    local reported = sizes and U.number(sizes[2])
    if reported then R.field(section, "Accepted quests reported by client", reported) end
    local quests, seen, collapsed, header = {}, {}, 0, nil
    for index = 1, total do
        local info = one(issues, "Quest-log entries", api.GetInfo, index)
        if type(info) == "table" then
            if info.isHeader then
                header = type(info.title) == "string" and info.title or nil
                if info.isCollapsed then collapsed = collapsed + 1 end
            else
                local id = U.number(info.questID)
                if id and id > 0 and not seen[id] then
                    seen[id] = true
                    info.logHeader = header
                    quests[#quests + 1] = info
                elseif not id then
                    issues["One or more quest IDs were unavailable."] = true
                end
            end
        else
            issues["One or more quest-log entries were unavailable."] = true
        end
    end
    table.sort(quests, function(a, b) return a.questID < b.questID end)
    section.count = #quests
    R.field(section, "Readable quest records", #quests)
    if reported and #quests < reported then
        R.note(section, "Fewer quests were readable than the client reported. " ..
            "No quest selection or collapsed header was changed.", "partial")
    end
    if collapsed > 0 then
        R.field(section, "Collapsed quest headers", collapsed)
    end

    for _, info in ipairs(quests) do
        local id = info.questID
        R.heading(section, text(info.title) .. " (quest " .. id .. ")")
        if info.logHeader then R.field(section, "Quest-log group", info.logHeader) end
        R.field(section, "Level", info.difficultyLevel or info.level)
        if U.number(info.suggestedGroup) and info.suggestedGroup > 0 then
            R.field(section, "Suggested group size", info.suggestedGroup)
        end
        local complete, completeReason = one(issues, "Quest completion", api.IsComplete, id)
        local failed, failedReason = one(issues, "Quest failure state", api.IsFailed, id)
        R.field(section, "Quest complete (client flag)", complete, completeReason)
        R.field(section, "Failed", failed, failedReason)

        if type(api.GetQuestWatchType) == "function" then
            local watched, reason = one(issues, "Quest tracking", api.GetQuestWatchType, id)
            -- A successful nil is the documented absence of a quest watch.
            if reason and watched == nil then
                R.field(section, "Tracked", nil, reason)
            else
                R.field(section, "Tracked", watched ~= nil)
            end
        else
            R.field(section, "Tracked", nil, "unsupported")
        end
        if type(api.GetQuestTagInfo) == "function" then
            local tag = one(issues, "Quest tags", api.GetQuestTagInfo, id)
            if type(tag) == "table" then
                R.field(section, "Type", tag.tagName)
                if tag.isElite ~= nil then R.field(section, "Elite", tag.isElite) end
            end
        end
        if info.isHidden ~= nil then R.field(section, "Hidden quest", info.isHidden) end

        local objectives, reason = one(issues, "Quest objectives", api.GetQuestObjectives, id)
        if type(objectives) == "table" then
            local rows = {}
            for _, objective in ipairs(array(objectives)) do
                if type(objective) == "table" then
                    rows[#rows + 1] = {
                        text(objective.text), text(objective.type),
                        text(objective.numFulfilled), text(objective.numRequired),
                        yesno(objective.finished),
                    }
                end
            end
            if #rows > 0 then
                R.table(section, {"Objective", "Type", "Done", "Required", "Complete"}, rows)
            else
                R.text(section, "No objective rows were reported for this quest.")
            end
        else
            R.field(section, "Objectives", nil, reason or "unavailable")
        end
        if type(api.GetRequiredMoney) == "function" then
            local money = one(issues, "Quest required money", api.GetRequiredMoney, id)
            if U.number(money) and money > 0 then
                R.field(section, "Required money (copper)", money)
            end
        end
    end
    R.note(section, "This lists accepted quests, including their tracked status. " ..
        "Objective counts do not override the client's explicit completion flags: an objective can show 1/1 and still be incomplete. " ..
        "A completion flag is distinct from a quest being turned in. " ..
        "Quest-log groups are client headings, not necessarily objective or turn-in locations. Full narrative and reward-item details are not collected in this version.")
    if #quests == 0 then empty(section, issues, "No active quests were reported.") end
    finish(section, issues)
end)

ns.RegisterCollector("completed_quests", "Completed quest flags", function(section)
    section.count = 0
    local issues = {}
    if not C_QuestLog or type(C_QuestLog.GetAllCompletedQuestIDs) ~= "function" then
        R.note(section, "Completed quest IDs are not exposed by this client.", "unsupported")
        return
    end
    local ids, reason = one(issues, "Completed quest flags", C_QuestLog.GetAllCompletedQuestIDs)
    if type(ids) ~= "table" then
        R.field(section, "Completed quest IDs", nil, reason or "unavailable")
        finish(section, issues)
        return
    end
    local sorted, seen = {}, {}
    for _, id in ipairs(array(ids)) do
        id = U.number(id)
        if id and id > 0 and id == math.floor(id) and not seen[id] then
            seen[id] = true
            sorted[#sorted + 1] = id
        elseif not id or id <= 0 or id ~= math.floor(id) then
            issues["One or more completed quest IDs were invalid or unavailable."] = true
        end
    end
    table.sort(sorted)
    section.count = #sorted
    R.field(section, "Reported completed IDs", #sorted)
    R.note(section, "These are the client's current completion flags, not a chronological " ..
        "quest journal. They do not provide completion dates, repeat counts, or proof that " ..
        "an absent ID has never been completed. Names are not bulk-requested.")
    for start = 1, #sorted, 50 do
        local line = {}
        for index = start, math.min(start + 49, #sorted) do
            line[#line + 1] = tostring(sorted[index])
        end
        R.text(section, table.concat(line, ", "))
    end
    if #sorted == 0 then empty(section, issues, "No completed quest flags were reported.") end
    finish(section, issues)
end)

local function legacyTalents(section, issues)
    if type(GetNumTalentTabs) ~= "function" or type(GetNumTalents) ~= "function" or
        type(GetTalentInfo) ~= "function" then return false end
    R.field(section, "Source", "Legacy active talent API")
    local tabs = count(section, one(issues, "Talent tree count", GetNumTalentTabs), 20, "Talent tree")
    local rows = {}
    for tab = 1, tabs do
        local tabName
        if type(GetTalentTabInfo) == "function" then
            tabName = one(issues, "Talent tree names", GetTalentTabInfo, tab, false, false)
        end
        local n = count(section, one(issues, "Talent count", GetNumTalents, tab), 500, "Talent")
        for index = 1, n do
            local info = call(issues, "Talent entries", GetTalentInfo, tab, index, false, false)
            local rank = info and U.number(info[5])
            if rank and rank > 0 then
                rows[#rows + 1] = {text(tabName or tab), text(info[1]), text(rank), text(info[6])}
            elseif not rank then
                issues["One or more legacy talent ranks were unavailable."] = true
            end
        end
    end
    section.count = #rows
    if #rows > 0 then R.table(section, {"Tree", "Talent", "Rank", "Maximum"}, rows)
    else empty(section, issues, "No purchased talents were reported.") end
    return true
end

ns.RegisterCollector("talents", "Talents", function(section)
    section.count = 0
    local issues, class, traits = {}, C_ClassTalents, C_Traits
    if not class or not traits or type(class.GetActiveConfigID) ~= "function" or
        type(traits.GetConfigInfo) ~= "function" or type(traits.GetTreeNodes) ~= "function" or
        type(traits.GetNodeInfo) ~= "function" then
        if not legacyTalents(section, issues) then
            R.note(section, "No supported talent configuration API is available.", "unsupported")
        end
        finish(section, issues)
        return
    end
    local configID, configReason = one(issues, "Active talent configuration", class.GetActiveConfigID)
    configID = U.number(configID)
    if not configID then
        R.field(section, "Active configuration", nil, configReason or "unavailable")
        R.note(section, "The client did not supply an active talent configuration. " ..
            "This can occur before talents are available or while data is loading.", "partial")
        finish(section, issues)
        return
    end
    R.field(section, "Active configuration ID", configID)
    local config = one(issues, "Talent configuration", traits.GetConfigInfo, configID)
    if type(config) ~= "table" then
        R.note(section, "The active configuration's details are unavailable.", "partial")
        finish(section, issues)
        return
    end
    R.field(section, "Configuration name", config.name)
    if type(class.HasUnspentTalentPoints) == "function" then
        local unspent = call(issues, "Unspent talent points", class.HasUnspentTalentPoints)
        if unspent then
            R.field(section, "Has unspent class or specialization points", unspent[1])
            R.field(section, "Unspent class points", unspent[2])
            R.field(section, "Unspent specialization points", unspent[3])
        end
    end
    if type(traits.GetStagedChanges) == "function" then
        local pending = call(issues, "Pending talent changes", traits.GetStagedChanges, configID)
        if pending and (#array(pending[1]) + #array(pending[2]) + #array(pending[3])) > 0 then
            R.note(section, "The active configuration has pending edits. Active and current " ..
                "ranks are shown separately; pending edits have not been committed by this addon.", "partial")
        end
    end

    local rows, descriptions, seen = {}, {}, {}
    local trees = array(config.treeIDs)
    if #trees == 0 then issues["No readable talent tree IDs were supplied."] = true end
    for _, treeID in ipairs(trees) do
        treeID = U.number(treeID)
        if treeID then
            local nodeIDs = one(issues, "Talent tree nodes", traits.GetTreeNodes, treeID)
            if type(nodeIDs) ~= "table" then
                issues["One or more talent trees could not be enumerated."] = true
            end
            for _, nodeID in ipairs(array(nodeIDs)) do
                nodeID = U.number(nodeID)
                if nodeID and not seen[nodeID] then
                    seen[nodeID] = true
                    local node = one(issues, "Talent node details", traits.GetNodeInfo, configID, nodeID)
                    if type(node) == "table" then
                        local active = type(node.activeEntry) == "table" and node.activeEntry or {}
                        local activeRank = U.number(node.activeRank) or U.number(active.rank)
                        local currentRank = U.number(node.currentRank)
                        if not activeRank and not currentRank then
                            issues["One or more talent node ranks were unavailable."] = true
                        end
                        if (activeRank and activeRank > 0) or (currentRank and currentRank > 0) then
                            local entryID = U.number(active.entryID)
                            local entry, definition
                            if entryID then
                                entry = one(issues, "Talent entries", traits.GetEntryInfo, configID, entryID)
                            end
                            local definitionID = type(entry) == "table" and U.number(entry.definitionID)
                            if definitionID then
                                definition = one(issues, "Talent definitions", traits.GetDefinitionInfo, definitionID)
                            end
                            local spellID = type(definition) == "table" and U.number(definition.spellID)
                            local name = type(definition) == "table" and definition.overrideName
                            if not name or name == "" then name = spellName(issues, spellID) end
                            name = name or ("Node " .. nodeID)
                            rows[#rows + 1] = {text(treeID), text(nodeID), text(entryID), text(name),
                                text(spellID), text(activeRank), text(currentRank), text(node.maxRanks)}
                            local description = type(definition) == "table" and definition.overrideDescription
                            if entryID and type(traits.GetTraitDescription) == "function" then
                                description = one(issues, "Talent descriptions", traits.GetTraitDescription,
                                    entryID, activeRank or currentRank or 0) or description
                            end
                            if type(description) == "string" and description ~= "" then
                                descriptions[#descriptions + 1] = {name, description}
                            end
                        end
                    else issues["One or more talent nodes were unavailable."] = true end
                end
            end
        end
    end
    section.count = #rows
    if #rows > 0 then
        R.table(section, {"Tree ID", "Node ID", "Entry ID", "Talent", "Spell ID", "Active rank",
            "Current rank", "Maximum"}, rows)
        for _, detail in ipairs(descriptions) do
            R.heading(section, detail[1])
            R.text(section, detail[2])
        end
    else empty(section, issues, "No selected talents were reported in the active configuration.") end
    R.note(section, "Only the active configuration is read. Other loadouts are not activated or changed.")
    finish(section, issues)
end)

ns.RegisterCollector("spellbook", "Spellbook", function(section, ctx)
    section.count = 0
    local api, issues = C_SpellBook, {}
    local banks = Enum and Enum.SpellBookSpellBank
    if not api or not banks or type(api.GetNumSpellBookSkillLines) ~= "function" or
        type(api.GetSpellBookSkillLineInfo) ~= "function" or
        type(api.GetSpellBookItemInfo) ~= "function" then
        R.note(section, "The current spellbook API is not available.", "unsupported")
        return
    end
    local playerBank = U.number(banks.Player)
    if not playerBank then
        R.note(section, "The player spellbook bank identifier is unavailable.", "unsupported")
        return
    end
    local rows, descriptions, mechanics, seen = {}, {}, {}, {}
    local function append(slot, bank, category)
        local key = bank .. ":" .. slot
        if seen[key] then return end
        seen[key] = true
        local info = one(issues, "Spellbook entries", api.GetSpellBookItemInfo, slot, bank)
        if type(info) ~= "table" then
            issues["One or more spellbook entries were unavailable."] = true
            return
        end
        local spellID = U.number(info.spellID)
        local known
        if spellID and type(api.IsSpellKnown) == "function" then
            known = one(issues, "Known spell status", api.IsSpellKnown, spellID, bank)
            if known == nil then issues["Some known-spell flags were unavailable."] = true end
        elseif spellID then issues["The known-spell status API is unavailable."] = true end
        rows[#rows + 1] = {text(category), text(slot), text(info.name), text(info.subName),
            text(spellID or info.actionID), spellID and yesno(known) or "Not a spell",
            yesno(info.isPassive), yesno(info.isOffSpec)}
        if spellID and known == true and info.isPassive == false then
            local cast, cd, gcd, costsText
            local spellInfo, spellWhy = one(issues, "Spell cast/range data", C_Spell and C_Spell.GetSpellInfo, spellID)
            if type(spellInfo) == "table" then
                cast = U.number(spellInfo.castTime)
            end
            if not cast then issue(issues, "Spell cast time", spellWhy or "not reported") end
            local cooldown, cdWhy = call(issues, "Base spell cooldown", GetSpellBaseCooldown, spellID)
            if cooldown then cd, gcd = U.number(cooldown[1]), U.number(cooldown[2]) end
            if not cd or not gcd then issue(issues, "Base cooldown/GCD", cdWhy or "not reported") end
            local costs, costWhy
            if type(api.GetSpellBookItemPowerCost) == "function" then
                costs, costWhy = one(issues, "Spellbook power costs", api.GetSpellBookItemPowerCost, slot, bank)
            else
                costs, costWhy = one(issues, "Spell power costs", C_Spell and C_Spell.GetSpellPowerCost, spellID)
            end
            local parts = {}
            if type(costs) == "table" then
                for _, cost in ipairs(array(costs)) do
                    if type(cost) == "table" then
                        local label = text(cost.name or cost.type)
                        if not U.number(cost.cost) or (not cost.name and not U.number(cost.type)) then
                            issue(issues, "Power cost fields", "not reported")
                        end
                        local summary = label .. " " .. text(cost.cost)
                        if U.number(cost.minCost) and cost.minCost ~= cost.cost then summary = summary .. " (min " .. text(cost.minCost) .. ")" end
                        if U.number(cost.costPercent) and cost.costPercent ~= 0 then summary = summary .. "; " .. text(cost.costPercent) .. "% base max" end
                        if U.number(cost.costPerSec) and cost.costPerSec ~= 0 then summary = summary .. "; " .. text(cost.costPerSec) .. "% base max/sec" end
                        if U.number(cost.requiredAuraID) and cost.requiredAuraID > 0 then summary = summary .. "; requires aura " .. text(cost.requiredAuraID) .. " (present: " .. yesno(cost.hasRequiredAura) .. ")" end
                        parts[#parts + 1] = summary
                    end
                end
            end
            costsText = #parts > 0 and table.concat(parts, "; ") or "No cost entries returned (not assumed free)"
            if costWhy then costsText = costsText .. "; " .. text(nil, costWhy) end
            mechanics[#mechanics + 1] = {text(category), text(info.name), text(info.subName), text(spellID),
                text(cast and cast / 1000), text(cd and cd / 1000), text(gcd and gcd / 1000), costsText}
        end
        if type(api.GetSpellBookItemDescription) == "function" then
            local description, descriptionReason = one(issues, "Spell descriptions", api.GetSpellBookItemDescription, slot, bank)
            if type(description) == "string" and description ~= "" then
                descriptions[#descriptions + 1] = {text(info.name) .. " (" .. text(spellID or info.actionID) .. ")", description}
            elseif spellID and known == true then
                issues["One or more known spell descriptions were not readable or not reported."] = true
                -- A successful empty description can be uncached (SPELL_TEXT_UPDATE).
                -- Never try a load request after a denied or failed description read.
                if not descriptionReason and (description == nil or description == "") and
                    ctx and type(ctx.requestSpell) == "function" then
                    ctx.requestSpell(spellID)
                end
            end
        end
    end
    local lines = count(section, one(issues, "Spellbook categories", api.GetNumSpellBookSkillLines), 100, "Spellbook category")
    for index = 1, lines do
        local line = one(issues, "Spellbook category details", api.GetSpellBookSkillLineInfo, index)
        if type(line) == "table" then
            local offset = U.number(line.itemIndexOffset)
            local n = count(section, line.numSpellBookItems, 2000, "Spellbook item")
            if offset and offset >= 0 and offset == math.floor(offset) then
                for slot = offset + 1, offset + n do append(slot, playerBank, line.name) end
            else issues["A spellbook category offset was unavailable."] = true end
        else issues["One or more spellbook categories were unavailable."] = true end
    end
    if type(api.HasPetSpells) == "function" and U.number(banks.Pet) then
        local pet = call(issues, "Pet spellbook", api.HasPetSpells)
        if pet and U.number(pet[1]) then
            local n = count(section, pet[1], 500, "Pet spell")
            for slot = 1, n do append(slot, banks.Pet, "Pet") end
        end
    end
    section.count = #rows
    if #rows > 0 then
        R.table(section, {"Category", "Slot", "Spell / action", "Rank / subtext", "Spell / action ID",
            "Known", "Passive", "Off-spec"}, rows)
        if #mechanics > 0 then
            R.heading(section, "Known active spell mechanics")
            R.table(section, {"Category", "Spell", "Rank", "ID", "Cast (s)", "Base cooldown (s)", "Base GCD (s)", "Reported power costs"}, mechanics)
            R.note(section, "Cast time and power costs are current API values, cooldowns/GCD are unmodified base values. " ..
                "A zero cast time does not imply an immediately completed effect: channel time, effect duration and interruption conditions are not separate fields in this export. " ..
                "Read the spell description for those conditions. No live cooldown or secret combat state is queried; tooltips can contain additional conditions and reagent costs.")
        end
        for _, detail in ipairs(descriptions) do
            R.heading(section, detail[1])
            R.text(section, detail[2])
        end
    else empty(section, issues, "No spellbook entries were reported.") end
    R.note(section, "Spellbook membership and knowing a spell are reported separately. " ..
        "Flyout containers are retained as actions; their contents and temporary abilities " ..
        "outside the spellbook are not exhaustively enumerated. Description amounts are client text; whether they include current gear or talent bonuses has not been validated.")
    finish(section, issues)
end)

-- Skill parents are client-provided identities, not a table of guessed profession
-- aliases. Only records whose complete displayed state agrees can share a row.
local function sameSkillState(a, b)
    for _, key in ipairs({"name", "rank", "maxRank", "tempPoints", "modifier", "description"}) do
        if a[key] ~= b[key] then return false end
    end
    return true
end

local function skillComplete(info, reason)
    if reason or info.isHeader ~= false or type(info.name) ~= "string" or info.name == "" then return false end
    local id = U.number(info.skillID)
    if not id or id <= 0 or id ~= math.floor(id) then return false end
    for _, key in ipairs({"rank", "maxRank", "tempPoints", "modifier"}) do
        if U.number(info[key]) == nil then return false end
    end
    return true
end

local function groupSkills(records)
    local representative, byID, conflicted = {}, {}, {}
    for index, record in ipairs(records) do
        representative[index] = index
        local id = U.number(record.info.skillID)
        if id and id > 0 and id == math.floor(id) then
            if not byID[id] then byID[id] = index
            else
                local prior = records[byID[id]]
                if not prior.complete or not record.complete or not sameSkillState(prior.info, record.info) then
                    conflicted[id] = true
                end
            end
        end
    end
    local function root(index)
        while representative[index] ~= index do
            representative[index] = representative[representative[index]]
            index = representative[index]
        end
        return index
    end
    local function join(a, b)
        a, b = root(a), root(b)
        if a ~= b then representative[math.max(a, b)] = math.min(a, b) end
    end
    for index, record in ipairs(records) do
        local info = record.info
        if record.complete and not conflicted[info.skillID] then
            join(index, byID[info.skillID])
            local parent = U.number(info.parentSkillLineID)
            local parentIndex = parent and parent > 0 and byID[parent]
            if parentIndex and not conflicted[parent] then
                local parentRecord = records[parentIndex]
                if parentRecord.complete and sameSkillState(info, parentRecord.info) then join(index, parentIndex) end
            end
        end
    end
    local groups, byRoot = {}, {}
    for index, record in ipairs(records) do
        local key = root(index)
        local group = byRoot[key]
        if not group then
            group = {info = record.info, index = record.index, categories = {}, seenCategories = {}, sources = 0}
            byRoot[key], groups[#groups + 1] = group, group
        end
        if not group.seenCategories[record.category] then
            group.seenCategories[record.category] = true
            group.categories[#group.categories + 1] = record.category
        end
        group.sources = group.sources + 1
    end
    return groups, next(conflicted) ~= nil
end

ns.RegisterCollector("skills", "Professions and skills", function(section, ctx)
    section.count = 0
    local api, issues = C_SkillInfo, {}
    if not api or type(api.GetNumSkillLines) ~= "function" or type(api.GetSkillLineInfo) ~= "function" then
        R.note(section, "The current skill-line API is not available.", "unsupported")
        return
    end
    local n = count(section, one(issues, "Skill-line count", api.GetNumSkillLines), 2000, "Skill-line")
    local records, category, collapsed = {}, "", 0
    for index = 1, n do
        local info, reason = one(issues, "Skill-line details", api.GetSkillLineInfo, index)
        if type(info) == "table" then
            if info.isHeader then
                category = info.name or ""
                if info.isCollapsed then collapsed = collapsed + 1 end
            else
                local complete = skillComplete(info, reason)
                if not complete then issues["One or more skill-line identities or rank fields were incomplete; their rows remain separate."] = true end
                records[#records + 1] = {info = info, index = index, category = text(category), complete = complete}
            end
        else issues["One or more skill-line records were unavailable."] = true end
    end
    local rows = {}
    local groups, conflicted = groupSkills(records)
    if conflicted then issues["Conflicting or incomplete records share a skill ID; their rows remain separate."] = true end
    if ctx and ctx.mode == "full" then
        for _, record in ipairs(records) do
            local info = record.info
            rows[#rows + 1] = {record.category, text(info.name), text(info.skillID), text(info.parentSkillLineID),
                text(record.index), text(info.rank), text(info.maxRank), text(info.tempPoints), text(info.modifier)}
        end
        if #rows > 0 then R.table(section, {"Category", "Skill", "ID", "Parent skill ID", "Source row", "Rank", "Maximum", "Temporary points", "Modifier"}, rows) end
    else
        local showTemp, showModifier = false, false
        local names = {}
        for _, group in ipairs(groups) do
            if group.info.tempPoints ~= 0 then showTemp = true end
            if group.info.modifier ~= 0 then showModifier = true end
            local name = text(group.info.name)
            names[name] = (names[name] or 0) + 1
        end
        local headers = {"Category", "Skill", "Rank / maximum"}
        if showTemp then headers[#headers + 1] = "Temporary points" end
        if showModifier then headers[#headers + 1] = "Modifier" end
        for _, group in ipairs(groups) do
            local info = group.info
            local name = text(info.name)
            if names[name] > 1 then
                name = name .. " (ID " .. text(info.skillID) .. ", source row " .. group.index .. ")"
            end
            local row = {table.concat(group.categories, "; "), name, text(info.rank) .. " / " .. text(info.maxRank)}
            if showTemp then row[#row + 1] = text(info.tempPoints) end
            if showModifier then row[#row + 1] = text(info.modifier) end
            rows[#rows + 1] = row
        end
        if #rows > 0 then R.table(section, headers, rows) end
        if #rows < #records then
            R.note(section, (#records - #rows) .. " repeated skill rows share an ID or an observed client parent/child link and identical readable name/rank/modifiers. " ..
                "Source IDs and original rows are available in /riposte full.")
        end
    end
    section.count = #rows
    if #rows == 0 then
        empty(section, issues, "No skill lines were reported.")
    end
    if collapsed > 0 then
        R.note(section, "Some skill headers are collapsed. Only returned rows are included; " ..
            "the addon does not expand or modify the skill UI.", "partial")
    end
    R.note(section, "Profession ranks are included through the skill list. " ..
        "Recipe catalogs, reagents and craftability are not collected in this version.")
    finish(section, issues)
end)

ns.RegisterCollector("reputation", "Reputation", function(section)
    section.count = 0
    local api, issues = C_Reputation, {}
    if not api or type(api.GetNumFactions) ~= "function" or type(api.GetFactionDataByIndex) ~= "function" then
        R.note(section, "The current reputation API is not available.", "unsupported")
        return
    end
    local n = count(section, one(issues, "Faction count", api.GetNumFactions), 3000, "Faction")
    local rows, collapsed = {}, 0
    local reactions = {"Hated", "Hostile", "Unfriendly", "Neutral", "Friendly", "Honored", "Revered", "Exalted"}
    for index = 1, n do
        local info = one(issues, "Faction details", api.GetFactionDataByIndex, index)
        if type(info) == "table" then
            if info.isHeader and info.isCollapsed then collapsed = collapsed + 1 end
            if not info.isHeader or info.isHeaderWithRep then
                local reaction = U.number(info.reaction)
                rows[#rows + 1] = {text(info.name), text(info.factionID),
                    text(reaction and reactions[reaction] or info.reaction), text(info.currentStanding),
                    text(info.currentReactionThreshold), text(info.nextReactionThreshold),
                    yesno(info.isWatched), yesno(info.atWarWith)}
            end
        else issues["One or more faction records were unavailable."] = true end
    end
    section.count = #rows
    if #rows > 0 then
        R.table(section, {"Faction", "ID", "Standing", "Reputation", "Standing floor", "Next threshold",
            "Watched", "At war"}, rows)
    else empty(section, issues, "No reputation rows were reported.") end
    if collapsed > 0 then
        R.note(section, "Some faction headers are collapsed. Hidden descendants may be absent; " ..
            "no reputation UI state was changed.", "partial")
    end
    finish(section, issues)
end)

ns.RegisterCollector("lockouts", "Dungeon and raid lockouts", function(section)
    section.count = 0
    local issues = {}
    if type(GetNumSavedInstances) ~= "function" or type(GetSavedInstanceInfo) ~= "function" then
        R.note(section, "Saved instance information is not available.", "unsupported")
        return
    end
    local n = count(section, one(issues, "Saved instance count", GetNumSavedInstances), 500, "Saved instance")
    local rows, encounters = {}, {}
    for index = 1, n do
        local info = call(issues, "Saved instance details", GetSavedInstanceInfo, index)
        if info and info[1] ~= nil then
            rows[#rows + 1] = {text(info[1]), text(info[10] or info[4]), yesno(info[8]),
                text(info[3]), yesno(info[5]), yesno(info[6]), text(info[12]), text(info[11])}
            if type(GetSavedInstanceEncounterInfo) == "function" and U.number(info[11]) then
                local total = count(section, info[11], 200, "Instance encounter")
                for encounter = 1, total do
                    local boss = call(issues, "Saved encounter details", GetSavedInstanceEncounterInfo, index, encounter)
                    if boss and boss[1] ~= nil then
                        -- Return 2 is artwork, not an encounter identifier.
                        encounters[#encounters + 1] = {text(info[1]), text(boss[1]), yesno(boss[3])}
                    else
                        issues["One or more saved encounter records were unavailable."] = true
                    end
                end
            end
        else
            issues["One or more saved instance records were unavailable."] = true
        end
    end
    section.count = #rows
    if #rows > 0 then
        R.table(section, {"Instance", "Difficulty", "Raid", "Reset in seconds", "Locked", "Extended",
            "Encounters complete", "Encounters total"}, rows)
        if #encounters > 0 then
            R.heading(section, "Reported encounter states")
            R.table(section, {"Instance", "Encounter", "Killed"}, encounters)
        end
    else empty(section, issues, "No saved lockouts were reported by the current client cache.") end
    R.note(section, "This is reported lockout state, not lifetime dungeon completion history. " ..
        "Ordinary dungeon runs may have no persistent lockout. Instance information loads " ..
        "asynchronously; refresh after the client receives its instance update if this looks incomplete.")
    finish(section, issues)
end)
