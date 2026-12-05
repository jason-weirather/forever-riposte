-- SPDX-License-Identifier: Apache-2.0
local _, ns = ...
local U, R = ns.Util, ns.Report

local function field(s, name, fn, ...)
    local value, reason = U.one(fn, ...)
    R.field(s, name, value, reason)
    return value
end

local function outputs(s, fn, labels, ...)
    local values, reason = U.call(fn, ...)
    for i, label in ipairs(labels) do
        R.field(s, label, values and values[i], values and values.issues[i] or reason)
    end
end

ns.RegisterCollector("character", "Character and location", function(s)
    field(s, "Name", UnitName, "player")
    field(s, "Realm", GetRealmName)
    field(s, "Race", UnitRace, "player")
    field(s, "Class", UnitClass, "player")
    field(s, "Faction", UnitFactionGroup, "player")
    field(s, "Level", UnitLevel, "player")
    field(s, "Experience", UnitXP, "player")
    field(s, "Experience required for next level", UnitXPMax, "player")
    local rested, restedReason = U.one(GetXPExhaustion)
    if rested == nil and not restedReason then rested = "None reported" end
    R.field(s, "Rested experience", rested, restedReason)
    local money, reason = U.one(GetMoney)
    R.field(s, "Money", U.money(money), reason)
    field(s, "Zone", GetZoneText)
    local subzone = U.one(GetSubZoneText)
    if type(subzone) == "string" and subzone ~= "" then R.field(s, "Subzone", subzone) end
    field(s, "Hearth / bind location", GetBindLocation)
    if C_Map then field(s, "Map ID", C_Map.GetBestMapForUnit, "player") end
    local instance, instanceReason = U.call(GetInstanceInfo)
    if instance then
        R.field(s, "Current instance or world area", instance[1], instance.issues[1])
        R.field(s, "Instance type", instance[2], instance.issues[2])
        if instance[2] ~= "none" then
            R.field(s, "Difficulty", instance[4] or instance[3])
            R.field(s, "Instance map ID", instance[8])
        end
    else R.note(s, "Instance context: " .. U.text(nil, instanceReason), "partial") end
    local guild, guildReason = U.one(GetGuildInfo, "player")
    R.field(s, "Guild", guild or (not guildReason and "None reported" or nil), guildReason)
    s.count = 1
end)

ns.RegisterCollector("statistics", "Character statistics", function(s)
    R.note(s, "Current character-sheet values. School-specific bonuses are kept separate; item tooltips are not summed into an unbuffed baseline.")
    field(s, "Maximum health", UnitHealthMax, "player")
    -- The shipped Forever declaration makes UnitHealth unconditionally secret.
    -- Do not request it or attempt to reconstruct it through other API routes.
    R.field(s, "Current health", nil, "restricted")
    local power = U.call(UnitPowerType, "player")
    R.field(s, "Primary resource", power and power[2])
    field(s, "Maximum primary resource", UnitPowerMax, "player")
    field(s, "Maximum mana", UnitPowerMax, "player", 0)
    R.field(s, "Current resource", "Not collected; live resource values may be restricted")
    local rows = {}
    for i, name in ipairs({ "Strength", "Agility", "Stamina", "Intellect", "Spirit" }) do
        local v, reason = U.call(UnitStat, "player", i)
        rows[#rows + 1] = { name, U.text(v and v[1], reason), U.text(v and v[2], reason),
            U.text(v and v[3], reason), U.text(v and v[4], reason) }
        if reason or not v then s.status = "partial" end
    end
    R.table(s, { "Attribute", "Current/base", "Effective", "Positive modifier", "Negative modifier" }, rows)
    outputs(s, UnitArmor, { "Base armor", "Effective armor", "Real armor", "Armor bonus" }, "player")
    outputs(s, UnitAttackPower, { "Base melee attack power", "Melee attack power positive modifier", "Melee attack power negative modifier" }, "player")
    outputs(s, UnitRangedAttackPower, { "Base ranged attack power", "Ranged attack power positive modifier", "Ranged attack power negative modifier" }, "player")
    outputs(s, UnitAttackSpeed, { "Main-hand speed (seconds)", "Off-hand speed (seconds)" }, "player")
    outputs(s, UnitDamage, { "Main-hand minimum damage", "Main-hand maximum damage", "Off-hand minimum damage", "Off-hand maximum damage" }, "player")
    local percentStats = {
        { "Melee critical chance", "GetCritChance" }, { "Ranged critical chance", "GetRangedCritChance" },
        { "Melee haste", "GetMeleeHaste" }, { "Ranged haste", "GetRangedHaste" },
        { "Spell haste", "UnitSpellHaste", "player" },
        { "Dodge chance", "GetDodgeChance" }, { "Parry chance", "GetParryChance" },
        { "Block chance", "GetBlockChance" }, { "Hit modifier", "GetHitModifier" },
    }
    for _, spec in ipairs(percentStats) do
        local value, reason
        if spec[3] then value, reason = U.one(_G[spec[2]], spec[3])
        else value, reason = U.one(_G[spec[2]]) end
        R.field(s, spec[1], U.percent(value), reason)
    end
    field(s, "Bonus healing", GetSpellBonusHealing)
    outputs(s, GetManaRegen, { "Mana regeneration outside casting (per second)", "Mana regeneration while casting (per second)" })
    if type(GetPowerRegen) == "function" then
        outputs(s, GetPowerRegen, { "Primary resource regeneration outside combat (per second)", "Primary resource regeneration in combat (per second)" })
    end
    if type(GetHealthRegen) == "function" then field(s, "Health regeneration (per second)", GetHealthRegen) end
    local schools = { "Physical", "Holy", "Fire", "Nature", "Frost", "Shadow", "Arcane" }
    rows = {}
    for i, school in ipairs(schools) do
        local damage, damageReason = U.one(GetSpellBonusDamage, i)
        local crit, critReason = U.one(GetSpellCritChance, i)
        local resistance, resistanceReason = U.call(UnitResistance, "player", i - 1)
        rows[#rows + 1] = { school, U.text(damage, damageReason), U.text(U.percent(crit), critReason),
            U.text(resistance and resistance[3], resistanceReason) }
    end
    R.table(s, { "School", "Bonus spell damage", "Spell critical chance", "Effective resistance" }, rows)
    if type(GetCombatRating) == "function" then
        rows = {}
        local ratingNames = { "CR_DEFENSE_SKILL", "CR_DODGE", "CR_PARRY", "CR_BLOCK", "CR_HIT_MELEE", "CR_HIT_RANGED", "CR_HIT_SPELL", "CR_CRIT_MELEE", "CR_CRIT_RANGED", "CR_CRIT_SPELL", "CR_HASTE_MELEE", "CR_HASTE_RANGED", "CR_HASTE_SPELL", "CR_EXPERTISE", "CR_RESILIENCE_CRIT_TAKEN" }
        for _, name in ipairs(ratingNames) do
            local index = U.number(_G[name])
            if index then
                local value, reason = U.one(GetCombatRating, index)
                rows[#rows + 1] = { name, U.text(value, reason) }
            end
        end
        if #rows > 0 then R.table(s, { "Client rating key", "Rating" }, rows) end
    end
end)

-- C_TooltipInfo gives accessible native lines without scanning a visible tooltip
-- modified by another addon. Hidden/secret fields have already been removed.
function ns.AddTooltip(s, data, reason)
    if reason then R.note(s, "Some tooltip information is unavailable: " .. reason .. ".", "partial") end
    if type(data) ~= "table" or type(data.lines) ~= "table" then
        R.note(s, "Tooltip text is unavailable or has not loaded.", "partial")
        return false
    end
    local found = false
    for _, key in ipairs(U.keys(data.lines)) do
        local line = data.lines[key]
        if type(line) == "table" then
            local left = U.clean(line.leftText)
            local right = U.clean(line.rightText)
            if left ~= "" or right ~= "" then
                R.text(s, left ~= "" and (left .. (right ~= "" and (" — " .. right) or "")) or right)
                found = true
            end
        end
    end
    if not found then R.note(s, "No readable tooltip text was returned.", "partial") end
    return found
end

ns.RegisterCollector("auras", "Readable buffs and debuffs", function(s)
    if not C_UnitAuras or type(C_UnitAuras.GetAuraDataByIndex) ~= "function" then
        R.note(s, "The aura query API is unavailable on this client.", "unsupported")
        return
    end
    local count = 0
    for _, filter in ipairs({ "HELPFUL", "HARMFUL" }) do
        R.heading(s, filter == "HELPFUL" and "Buffs" or "Debuffs")
        local found = 0
        for index = 1, 255 do
            local aura, reason = U.one(C_UnitAuras.GetAuraDataByIndex, "player", index, filter)
            if not aura then
                if reason then R.note(s, "Aura enumeration stopped: " .. reason .. ".", "partial") end
                break
            end
            if type(aura) ~= "table" then R.note(s, "Aura data is unavailable.", "partial"); break end
            found, count = found + 1, count + 1
            R.heading(s, (filter == "HELPFUL" and "Buff: " or "Debuff: ") .. U.text(aura.name))
            R.field(s, "Spell ID", aura.spellId)
            R.field(s, "Applications", aura.applications)
            local expiration = U.number(aura.expirationTime)
            if expiration and expiration > 0 then R.field(s, "Remaining at collection", U.duration(expiration - U.now()))
            elseif expiration == 0 then R.field(s, "Duration", "No expiration reported")
            else R.field(s, "Duration", nil, "restricted or unavailable") end
            if reason then R.note(s, "Some aura fields are unavailable.", "partial") end
            local fn = C_TooltipInfo and (filter == "HELPFUL" and C_TooltipInfo.GetUnitBuff or C_TooltipInfo.GetUnitDebuff)
            local tooltip, why = U.one(fn, "player", index, filter)
            ns.AddTooltip(s, tooltip, why)
            if index == 255 then R.note(s, "Aura scan reached its bounded limit; additional auras may exist.", "partial") end
        end
        if found == 0 then R.text(s, "No readable entries returned for this filter.") end
    end
    s.count = count
    if count == 0 and s.status == "complete" then s.status = "empty" end
end)

ns.RegisterCollector("pet", "Current pet", function(s)
    local exists, reason = U.one(UnitExists, "pet")
    if reason then R.note(s, "Pet presence: " .. U.text(nil, reason), "partial"); return end
    if not exists then R.note(s, "No currently summoned pet reported.", "empty"); s.count = 0; return end
    field(s, "Name", UnitName, "pet")
    field(s, "Level", UnitLevel, "pet")
    field(s, "Creature family", UnitCreatureFamily, "pet")
    field(s, "Maximum health", UnitHealthMax, "pet")
    field(s, "Maximum resource", UnitPowerMax, "pet")
    R.note(s, "Only the currently summoned pet is represented; stable/collection contents are outside this MVP.")
    s.count = 1
end)
