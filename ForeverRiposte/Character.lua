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

ns.RegisterCollector("statistics", "Character statistics", function(s, ctx)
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
    if not ctx or ctx.mode ~= "compact" then
        local regenRows = {}
        for _, name in ipairs({ "GetHealthRegen", "GetHealthRegenFromSpirit" }) do
            if type(_G[name]) == "function" then
                local values, reason = U.call(_G[name])
                for index, returnedName in ipairs({ "healthRegen", "combatHealthRegen" }) do
                    regenRows[#regenRows + 1] = { name .. "()", index, returnedName,
                        U.text(values and values[index], values and values.issues[index] or reason) }
                    if not values or values[index] == nil or reason then s.status = "partial" end
                end
            end
        end
        if #regenRows > 0 then
            R.heading(s, "Health regeneration diagnostics (unvalidated)")
            R.table(s, { "API function", "Return index", "Declared return name", "Raw value" }, regenRows)
            R.note(s, "These health-regeneration returns are diagnostic data, not verified health-per-second rates. Units, scaling and racial/buff contributions require a live-client comparison. Values are not divided, summed, or used to infer a racial bonus.")
        end
    else
        R.note(s, "Health regeneration is not yet validated; raw API function names and return indices are available in the full export.")
    end
    local schools = { "Physical", "Holy", "Fire", "Nature", "Frost", "Shadow", "Arcane" }
    rows = {}
    for i, school in ipairs(schools) do
        -- School 1 is physical: its resistance is armor, already reported by
        -- UnitArmor above. Do not label it as a magical resistance/spell crit.
        if i > 1 then
            local damage, damageReason = U.one(GetSpellBonusDamage, i)
            local crit, critReason = U.one(GetSpellCritChance, i)
            local resistance, resistanceReason = U.call(UnitResistance, "player", i - 1)
            rows[#rows + 1] = { school, U.text(U.decimal(damage), damageReason), U.text(U.percent(crit), critReason),
                U.text(resistance and U.decimal(resistance[3]), resistance and resistance.issues[3] or resistanceReason) }
            if damage == nil or crit == nil or not resistance or resistance[3] == nil or damageReason or critReason or resistanceReason then
                s.status = "partial"
            end
        end
    end
    R.table(s, { "Magic school", "Bonus spell damage", "Spell critical chance", "Effective resistance" }, rows)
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

local scanTooltip, scanUnavailable
local scanName = "ForeverRiposteScanTooltip"
local nativeAccessors = {
    { "GetBagItem", "SetBagItem" }, { "GetInventoryItem", "SetInventoryItem" },
    { "GetUnitBuff", "SetUnitBuff" }, { "GetUnitDebuff", "SetUnitDebuff" },
    { "GetSpellByID", "SetSpellByID" }, { "GetSpellBookItem", "SetSpellBookItem" },
}

local function nativeTooltip(fn, ...)
    if U.inCombat() then return nil, "native tooltip not read during combat" end
    local accessor
    for _, names in ipairs(nativeAccessors) do
        if C_TooltipInfo and type(fn) == "function" and fn == C_TooltipInfo[names[1]] then
            accessor = names[2]
            break
        end
    end
    if not accessor then return nil, "native accessor unavailable" end
    -- Only observed, already-public scalar arguments may be sent to a native
    -- tooltip. This is not an alternate way to request a denied secret value.
    for index = 1, select("#", ...) do
        local value = select(index, ...)
        if not U.readable(value) then return nil, "restricted argument" end
        local kind = type(value)
        if kind ~= "nil" and kind ~= "string" and kind ~= "number" and kind ~= "boolean" then
            return nil, "unsupported tooltip argument"
        end
    end
    if not scanTooltip then
        if scanUnavailable or type(CreateFrame) ~= "function" then return nil, "native tooltip unsupported" end
        if _G[scanName] ~= nil then scanUnavailable = true; return nil, "native tooltip name unavailable" end
        local ok, frame = pcall(CreateFrame, "GameTooltip", scanName, UIParent, "GameTooltipTemplate")
        if not ok or not U.readable(frame) then scanUnavailable = true; return nil, "native tooltip unavailable" end
        -- These methods belong to our own frame. A simulated/minimal client
        -- without the real tooltip implementation should simply use raw text.
        if not frame or type(frame.SetOwner) ~= "function" or type(frame.ClearLines) ~= "function" or
            type(frame.NumLines) ~= "function" or type(frame.SetAlpha) ~= "function" or type(frame.Hide) ~= "function" then
            if frame and type(frame.Hide) == "function" then pcall(frame.Hide, frame) end
            scanUnavailable = true
            return nil, "native tooltip unsupported"
        end
        scanTooltip = frame
        scanTooltip.supportsDataRefresh = false
        scanTooltip.supportsItemComparison = false
        if not pcall(scanTooltip.SetAlpha, scanTooltip, 0) then
            pcall(scanTooltip.Hide, scanTooltip)
            scanTooltip, scanUnavailable = nil, true
            return nil, "native tooltip unavailable"
        end
        pcall(scanTooltip.Hide, scanTooltip)
    end
    local tooltip = scanTooltip
    if type(tooltip[accessor]) ~= "function" then return nil, "native accessor unavailable" end
    local ok = pcall(tooltip.SetOwner, tooltip, UIParent, "ANCHOR_NONE")
    if ok then ok = pcall(tooltip.ClearLines, tooltip) end
    local called, result
    if ok then called, result = pcall(tooltip[accessor], tooltip, ...) end
    local lines, issue = {}, nil
    if not ok or not called then
        issue = "native tooltip query failed"
    elseif not U.readable(result) then
        issue = "restricted native tooltip result"
    elseif result == false then
        issue = "native tooltip not reported"
    else
        local count, why = U.one(tooltip.NumLines, tooltip)
        count = U.number(count)
        if not count or count < 0 or count ~= math.floor(count) then
            issue = why or "native tooltip line count unavailable"
        else
            if count > 512 then issue = "native tooltip scan limit reached" end
            for index = 1, math.min(count, 512) do
                local sides = {}
                for _, side in ipairs({ "Left", "Right" }) do
                    local font = _G[scanName .. "Text" .. side .. index]
                    if not U.readable(font) then issue = issue or "restricted native tooltip text"
                    elseif font ~= nil then
                        local text, textReason = U.one(function() return font:GetText() end)
                        if textReason then issue = issue or textReason
                        elseif type(text) == "string" then sides[side] = U.clean(text) end
                    end
                end
                local left, right = sides.Left or "", sides.Right or ""
                if left ~= "" or right ~= "" then
                    lines[#lines + 1] = left ~= "" and (left .. (right ~= "" and (" — " .. right) or "")) or right
                end
            end
        end
    end
    -- Never leave the helper displaying a different item or buff, even after
    -- an API failure. We do not operate on the player's shared GameTooltip.
    pcall(tooltip.Hide, tooltip)
    pcall(tooltip.ClearLines, tooltip)
    return #lines > 0 and lines or nil, issue, true
end

function ns.ReadTooltip(fn, ...)
    local metadata = { source = "structured", entries = {}, effectLines = 0, nativeAdded = 0, blocked = false }
    local lines, reason = U.project(fn, function(data)
        local lines, why = U.readField(data, "lines")
        if not U.tableReadable(lines) then metadata.blocked = true; return nil, why or "tooltip lines not reported" end
        local indices, issue = U.publicIndices(lines, 512)
        if not indices then metadata.blocked = true; return nil, issue end
        if issue then metadata.blocked = true end
        local result = {}
        for _, index in ipairs(indices) do
            local line, lineReason = U.readField(lines, index)
            if lineReason then metadata.blocked = true; issue = issue or lineReason
            elseif U.tableReadable(line) then
                local left, lr = tooltipSide(line, "leftText")
                local right, rr = tooltipSide(line, "rightText")
                local kind, kr = U.readField(line, "type")
                if lr or rr or kr then metadata.blocked = true end
                issue = issue or lr or rr or kr
                kind = U.number(kind)
                left, right = left or "", right or ""
                if left ~= "" or right ~= "" then
                    local text = left ~= "" and (left .. (right ~= "" and (" — " .. right) or "")) or right
                    result[#result + 1] = text
                    metadata.entries[#metadata.entries + 1] = { text = text, type = kind, index = index, source = "structured" }
                    if kind == 34 or kind == 44 or kind == 45 or kind == 46 then
                        metadata.effectLines = metadata.effectLines + 1
                    end
                elseif not lr and not rr then
                    -- Blank and decorative lines need not have text. Other
                    -- typed lines can require native UI processing; flag this.
                    if kr or (kind ~= nil and kind ~= 0 and kind ~= 1 and kind ~= 11 and kind ~= 23) then
                        issue = issue or kr or "native typed line has no readable text"
                    end
                end
            else metadata.blocked = true; issue = issue or "inaccessible tooltip line" end
        end
        if #result == 0 then return nil, issue or "no readable tooltip text" end
        return result, issue
    end, ...)
    -- Rendering is supplementary, never a retry through another route after a
    -- restriction or failed structured query. Native FontString:GetText can
    -- itself be secret; nativeTooltip checks that before using any result.
    if lines and not metadata.blocked then
        local native, why, attempted = nativeTooltip(fn, ...)
        metadata.nativeIssue, metadata.nativeAttempted = why, attempted or false
        if attempted and why then
            reason = reason or why
            metadata.blocked = true
        end
        if native then
            local seen = {}
            for _, text in ipairs(lines) do seen[text] = true end
            for _, text in ipairs(native) do
                if not seen[text] then
                    seen[text] = true
                    lines[#lines + 1] = text
                    metadata.entries[#metadata.entries + 1] = { text = text, source = "native tooltip" }
                    metadata.nativeAdded = metadata.nativeAdded + 1
                end
            end
            if metadata.nativeAdded > 0 then metadata.source = "structured + native tooltip" end
        end
    else
        metadata.blocked = true
    end
    return lines, reason, metadata
end

function ns.AddTooltip(s, fn, ...)
    local lines, why, metadata = ns.ReadTooltip(fn, ...)
    if lines then
        R.text(s, table.concat(lines, "\n"))
        local block = s.blocks[#s.blocks]
        block.tooltip, block.tooltipMeta = true, metadata
    end
    if why or not lines then
        R.note(s, "Tooltip text incomplete: " .. (why or "not reported") .. ".", "partial")
    end
    return lines ~= nil, lines, why, metadata
end

ns.RegisterCollector("auras", "Readable buffs and debuffs", function(s, ctx)
    if not C_UnitAuras or type(C_UnitAuras.GetAuraDataByIndex) ~= "function" then
        R.note(s, "The aura query API is unavailable on this client.", "unsupported")
        return
    end
    local count, effectCount, recordsComplete = 0, 0, true
    for _, filter in ipairs({ "HELPFUL", "HARMFUL" }) do
        R.heading(s, filter == "HELPFUL" and "Buffs" or "Debuffs")
        local found = 0
        for index = 1, 255 do
            local aura, reason = U.one(C_UnitAuras.GetAuraDataByIndex, "player", index, filter)
            if not aura then
                if reason then recordsComplete = false; R.note(s, "Aura enumeration stopped: " .. reason .. ".", "partial") end
                break
            end
            if type(aura) ~= "table" then recordsComplete = false; R.note(s, "Aura data is unavailable.", "partial"); break end
            found, count = found + 1, count + 1
            R.heading(s, (filter == "HELPFUL" and "Buff: " or "Debuff: ") .. U.text(aura.name))
            R.field(s, "Spell ID", aura.spellId)
            R.field(s, "Applications", aura.applications)
            local expiration = U.number(aura.expirationTime)
            if expiration and expiration > 0 then R.field(s, "Remaining at collection", U.duration(expiration - U.now()))
            elseif expiration == 0 then R.field(s, "Duration", "No expiration reported")
            else R.field(s, "Duration", nil, "restricted or unavailable") end
            if aura.name == nil or aura.spellId == nil or aura.applications == nil or expiration == nil then
                recordsComplete = false
            end
            if reason then recordsComplete = false; R.note(s, "Some aura fields are unavailable.", "partial") end
            local fn = C_TooltipInfo and (filter == "HELPFUL" and C_TooltipInfo.GetUnitBuff or C_TooltipInfo.GetUnitDebuff)
            local _, _, tooltipReason, metadata = ns.AddTooltip(s, fn, "player", index, filter)
            if metadata and metadata.effectLines > 0 and not tooltipReason then
                effectCount = effectCount + 1
            elseif not reason and ctx and type(ctx.requestSpell) == "function" and metadata and not metadata.blocked and U.number(aura.spellId) then
                -- Loading only an observed spell may populate its aura tooltip.
                -- A generic spell description is not an active aura magnitude.
                ctx.requestSpell(aura.spellId)
            end
            if index == 255 then recordsComplete = false; R.note(s, "Aura scan reached its bounded limit; additional auras may exist.", "partial") end
        end
        if found == 0 then R.text(s, "No readable entries returned for this filter.") end
    end
    R.heading(s, "Aura coverage")
    R.table(s, { "Scope", "Status", "Records" }, {
        { "Aura records", recordsComplete and (count == 0 and "empty" or "complete") or "partial", count },
        { "Identified aura effect text", recordsComplete and effectCount == count and (count == 0 and "empty" or "complete") or "partial", effectCount .. " / " .. count },
    })
    if effectCount < count then
        R.note(s, "Aura names and timers are not effect descriptions. Some effects were not returned as readable typed description lines; any other readable tooltip text is retained, but its completeness is unverified. Generic spell descriptions are not substituted for active aura magnitudes.", "partial")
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
