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
        R.field(s, label, values and U.decimal(values[i]), values and values.issues[i] or reason)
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
    if C_Map then
        local mapID = field(s, "Map ID", C_Map.GetBestMapForUnit, "player")
        if U.number(mapID) then
            local position, why = U.project(C_Map.GetPlayerMapPosition, function(vector)
                local x, xr = U.readField(vector, "x")
                local y, yr = U.readField(vector, "y")
                x, y = U.number(x), U.number(y)
                if not x or not y or x < 0 or y < 0 or x > 1 or y > 1 then
                    return nil, xr or yr or "coordinates not exposed"
                end
                return string.format("%.2f, %.2f", x * 100, y * 100)
            end, mapID, "player")
            R.field(s, "Map X, Y (0-100)", position, why)
        end
    end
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
        rows[#rows + 1] = { name, U.text(v and v[1], v and v.issues[1] or reason), U.text(v and v[2], v and v.issues[2] or reason),
            U.text(v and v[3], v and v.issues[3] or reason), U.text(v and v[4], v and v.issues[4] or reason) }
        if reason or not v then s.status = "partial" end
    end
    R.table(s, { "Attribute", "Current (API)", "Effective", "Positive modifier", "Negative modifier" }, rows)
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
    if power and type(power[2]) == "string" and power[2] ~= "MANA" and type(GetPowerRegen) == "function" then
        outputs(s, GetPowerRegen, { "Primary resource base regeneration (per second)", "Primary resource casting regeneration (per second)" })
    end
    if type(GetHealthRegen) == "function" then
        outputs(s, GetHealthRegen, { "Health regeneration (API healthRegen)", "Combat health regeneration (API combatHealthRegen)" })
        if type(GetHealthRegenFromSpirit) == "function" then
            outputs(s, GetHealthRegenFromSpirit, { "Spirit health regeneration (API healthRegen)", "Spirit combat health regeneration (API combatHealthRegen)" })
        end
        R.note(s, "Health regeneration values are native API returns; exact units and racial/buff contributions require live-client verification. Spirit returns, when present, are shown separately, not summed or subtracted.")
    end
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
                if value ~= 0 or reason then rows[#rows + 1] = { name, U.text(value, reason) } end
            end
        end
        if #rows > 0 then R.table(s, { "Client rating key", "Rating" }, rows) end
        R.note(s, "Reported zero combat ratings are omitted; unavailable ratings are not treated as zero.")
    end
end)

-- Extract only native readable text. Some client tooltip lines expose the
-- public text as TooltipDataArg entries, not direct leftText/rightText fields.
-- A denied direct field is never looked up through another representation.
local function tooltipSide(line, side)
    local value, why = U.readField(line, side)
    if why then return nil, why end
    if value ~= nil then
        if type(value) == "string" then return U.clean(value) end
        return nil, "unsupported text field"
    end
    local args, argReason = U.readField(line, "args")
    if argReason then return nil, argReason end
    if args == nil then return nil end
    local indices, issue = U.publicIndices(args, 512)
    if not indices then return nil, issue end
    for _, index in ipairs(indices) do
        local arg, err = U.readField(args, index)
        if err then issue = issue or err
        else
            local field, fieldReason = U.readField(arg, "field")
            if fieldReason then issue = issue or fieldReason end
            if field == side then
                local text, textReason = U.readField(arg, "stringVal")
                if type(text) == "string" then return U.clean(text), issue or textReason end
                return nil, textReason or "text argument not reported"
            end
        end
    end
    return nil, issue
end

function ns.ReadTooltip(fn, ...)
    return U.project(fn, function(data)
        local lines, why = U.readField(data, "lines")
        if not U.tableReadable(lines) then return nil, why or "tooltip lines not reported" end
        local indices, issue = U.publicIndices(lines, 512)
        if not indices then return nil, issue end
        local result = {}
        for _, index in ipairs(indices) do
            local line, lineReason = U.readField(lines, index)
            if lineReason then issue = issue or lineReason
            elseif U.tableReadable(line) then
                local left, lr = tooltipSide(line, "leftText")
                local right, rr = tooltipSide(line, "rightText")
                issue = issue or lr or rr
                left, right = left or "", right or ""
                if left ~= "" or right ~= "" then
                    result[#result + 1] = left ~= "" and (left .. (right ~= "" and (" — " .. right) or "")) or right
                elseif not lr and not rr then
                    local kind, kr = U.readField(line, "type")
                    -- Blank and decorative lines need not have text. Other
                    -- typed lines can require native UI processing; flag this.
                    if kr or (kind ~= nil and kind ~= 0 and kind ~= 1 and kind ~= 11) then
                        issue = issue or kr or "native typed line has no readable text"
                    end
                end
            else issue = issue or "inaccessible tooltip line" end
        end
        if #result == 0 then return nil, issue or "no readable tooltip text" end
        return result, issue
    end, ...)
end

function ns.AddTooltip(s, fn, ...)
    local lines, why = ns.ReadTooltip(fn, ...)
    if lines then
        R.text(s, table.concat(lines, "\n"))
    end
    if why or not lines then
        R.note(s, "Tooltip text incomplete: " .. (why or "not reported") .. ".", "partial")
    end
    return lines ~= nil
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
            ns.AddTooltip(s, fn, "player", index, filter)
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
