-- SPDX-License-Identifier: Apache-2.0
local _, ns = ...
local U, R = ns.Util, ns.Report

local function api(name)
    if C_Item and type(C_Item[name]) == "function" then return C_Item[name] end
    return _G[name]
end

local function durability(s, fn, ...)
    local values, reason = U.call(fn, ...)
    if reason then R.field(s, "Durability", nil, reason)
    elseif values and values[1] ~= nil then
        R.field(s, "Durability", U.text(values[1]) .. " / " .. U.text(values[2]))
    end
end

local function item(s, ctx, id, link, fallbackName, equipped, bag, slot)
    local meta = {id=id, name=fallbackName, stats={}, statIdentity={}}
    s.itemMeta = meta
    R.field(s, "Item ID", id)
    -- Keep the complete variant, including enchant, suffix and bonus fields.
    -- The clickable WoW markup itself is deliberately not exported.
    local itemString = type(link) == "string" and link:match("|H(item:[^|]+)|h") or nil
    if not itemString and type(link) == "string" and link:match("^item:") then itemString = link end
    meta.variant = itemString
    R.field(s, "Item string / variant", itemString, not itemString and "not loaded or unavailable" or nil)
    local query = link or id
    local values, reason
    if query then values, reason = U.call(api("GetItemInfo"), query) end
    local name = values and values[1]
    meta.name = name or fallbackName
    R.field(s, "Name", name or fallbackName)
    if not name then
        R.note(s, "Item details are pending, restricted, or unavailable; this item is still included.", "partial")
        -- Only a successful, unrestricted cache miss may request loading.
        -- A denied name/property or failed call is not a missing-cache signal.
        if values and name == nil and not reason and U.number(id) and id > 0 and id == math.floor(id) and ctx and ctx.requestItem then
            ctx.requestItem(id)
        end
    end
    if reason then R.note(s, "Some item properties are unavailable: " .. reason .. ".", "partial") end
    if values and name then
        local quality = U.number(values[3])
        meta.quality, meta.setID = quality, U.number(values[16])
        local qualities = {[0]="Poor", "Common", "Uncommon", "Rare", "Epic", "Legendary", "Artifact", "Heirloom", "WoW Token"}
        local qualityName = quality and U.copy(_G["ITEM_QUALITY" .. quality .. "_DESC"])
        if type(qualityName) ~= "string" then qualityName = qualities[quality] or quality end
        R.field(s, "Quality", qualityName, values.issues[3])
        R.field(s, "Required level", values[5], values.issues[5])
        R.field(s, "Type", values[6] or values[12], values.issues[6])
        R.field(s, "Subtype", values[7] or values[13], values.issues[7])
        R.field(s, "Binding type ID", values[14], values.issues[14])
        if not equipped and values[9] and values[9] ~= "" then R.field(s, "Equip location key", values[9]) end
        R.field(s, "Vendor value per item", U.money(values[11]), values.issues[11])
        if values[16] then R.field(s, "Item set ID", values[16]) end
        if values[17] == true then R.field(s, "Crafting reagent", true) end
        if type(values[18]) == "string" and values[18] ~= "" then R.field(s, "Description", values[18]) end
        local level, why = U.one(api("GetDetailedItemLevelInfo"), query)
        if level ~= nil and level == values[4] then
            R.field(s, "Item level (base and effective)", level)
        else
            R.field(s, "Base item level", values[4], values.issues[4])
            R.field(s, "Effective item level", level, why)
        end
    end
    if link then
        local stats, why = U.one(api("GetItemStats"), link)
        if type(stats) == "table" then
            local rows = {}
            for _, key in ipairs(U.keys(stats)) do
                local label = type(key) == "string" and U.copy(_G[key]) or nil
                label = type(label) == "string" and label or key
                local exact = U.text(stats[key])
                rows[#rows + 1] = {label, U.decimal(stats[key]) or exact}
                meta.stats[#meta.stats + 1] = {label=label, value=exact, number=U.number(stats[key])}
                -- Display rounding must never make different item properties
                -- compare equal when deciding whether stacks can be grouped.
                local keyText = type(key) == "string" and key or string.format("%.17g", key)
                local numericValue = U.number(stats[key])
                local valueText = numericValue and string.format("%.17g", numericValue) or
                    (type(stats[key]) == "string" and stats[key] or exact)
                meta.statIdentity[#meta.statIdentity + 1] = type(key) .. ":" .. #keyText .. ":" .. keyText .. ":" .. type(stats[key]) .. ":" .. #valueText .. ":" .. valueText
            end
            if #rows > 0 then R.table(s, { "Stat", "Value" }, rows) end
        elseif why then R.note(s, "Structured item stats: " .. U.text(nil, why), "partial") end
        if why and type(stats) == "table" then R.note(s, "Some structured item stats are unavailable.", "partial") end
    end
    if query and type(api("GetItemSpell")) == "function" then
        local spell, why = U.call(api("GetItemSpell"), query)
        if spell and spell[1] then
            R.field(s, "Associated item spell", spell[1])
            R.field(s, "Associated item spell ID", spell[2], spell.issues[2])
            -- Prefer the documented item-location-specific description when
            -- supported. The location is constructed only from observed indices;
            -- no raw restricted item handles or tooltip metadata are passed.
            if U.number(spell[2]) then
                local description, descReason, label
                local locationFn = ItemLocation and (equipped and ItemLocation.CreateFromEquipmentSlot or ItemLocation.CreateFromBagAndSlot)
                local specific = C_Spell and C_Spell.GetSpellDescriptionForItemLocation
                if type(locationFn) == "function" and type(specific) == "function" then
                    local ok, rawLocation
                    if equipped then ok, rawLocation = pcall(locationFn, ItemLocation, slot)
                    else ok, rawLocation = pcall(locationFn, ItemLocation, bag, slot) end
                    if ok and U.tableReadable(rawLocation) then
                        description, descReason = U.one(specific, spell[2], rawLocation)
                        label = "Associated spell description (item location)"
                    else descReason = "item location unavailable" end
                else
                    description, descReason = U.one(C_Spell and C_Spell.GetSpellDescription, spell[2])
                    label = "Associated spell description (not item-specific)"
                end
                if type(description) == "string" and U.clean(description) ~= "" then
                    R.field(s, label, description, descReason)
                else
                    R.field(s, label or "Associated spell description", nil, descReason or "not loaded or not reported")
                    if not descReason and spell[2] > 0 and spell[2] == math.floor(spell[2]) and ctx and ctx.requestSpell then
                        ctx.requestSpell(spell[2])
                    end
                end
            end
        elseif why then R.note(s, "Item spell: " .. U.text(nil, why), "partial") end
    end
end

local function compact(ctx)
    return ctx and ctx.mode == "compact"
end

local function append(s, detail)
    for _, block in ipairs(detail.blocks) do s.blocks[#s.blocks + 1] = block end
    if detail.status ~= "complete" and s.status == "complete" then s.status = "partial" end
end

local function tooltip(s, fn, ...)
    local first = #s.blocks + 1
    ns.AddTooltip(s, fn, ...)
    for i = first, #s.blocks do
        if s.blocks[i].kind == "text" then s.blocks[i].itemTooltip = true end
    end
end

local function paragraphs(text)
    local result, lines = {}, {}
    local function flush()
        if #lines > 0 then result[#result + 1] = {text=table.concat(lines, "\n"), count=#lines}; lines={} end
    end
    for line in (text .. "\n"):gmatch("(.-)\n") do
        if line:match("^[ \t]*$") then flush() else lines[#lines + 1] = line end
    end
    flush()
    return result
end

-- Shared text is an exact, lossless presentation reference. No localized
-- wording, bonus activation, or set membership is inferred from text parsing.
local function sharedSetText(records)
    local indexed, candidates, shared = {}, {}, {}
    for _, record in ipairs(records) do
        local meta = record.detail and record.detail.itemMeta
        local id = meta and meta.setID
        if id and id > 0 and id == math.floor(id) then
            indexed[id] = indexed[id] or {}
            local seen = {}
            for _, block in ipairs(record.detail.blocks) do
                if block.itemTooltip then
                    for _, part in ipairs(paragraphs(block.text)) do
                        if part.count >= 2 and #part.text >= 80 and not seen[part.text] then
                            seen[part.text] = true
                            local candidate = indexed[id][part.text]
                            if not candidate then
                                candidate = {id=id, text=part.text, count=0}
                                indexed[id][part.text] = candidate
                                candidates[#candidates + 1] = candidate
                            end
                            candidate.count = candidate.count + 1
                        end
                    end
                end
            end
        end
    end
    local number = {}
    for _, candidate in ipairs(candidates) do
        if candidate.count >= 2 then
            number[candidate.id] = (number[candidate.id] or 0) + 1
            candidate.reference = "Item set " .. candidate.id .. ", shared text " .. number[candidate.id]
            shared[#shared + 1] = candidate
        end
    end
    return indexed, shared
end

local metadata = {
    ["Quality"]="Quality", ["Type"]="Type", ["Subtype"]="Subtype",
    ["Required level"]="Requires level", ["Item level (base and effective)"]="Item level",
    ["Base item level"]="Base item level", ["Effective item level"]="Effective item level",
    ["Vendor value per item"]="Vendor/item", ["Bound"]="Bound", ["Crafting reagent"]="Crafting reagent",
}

local function compactDetail(detail, shared)
    local result = R.section(detail.id, detail.title)
    local meta, properties = detail.itemMeta or {}, {}
    local function tooltipText(block)
        local text = block.text
        local entry = block.tooltipMeta and block.tooltipMeta.entries and block.tooltipMeta.entries[1]
        -- ItemName (22) is an authoritative classification in the pinned API.
        -- Only the exact leading one-line name is redundant with our heading.
        -- Never drop matching text inside an effect, nested or multiline entry.
        if entry and entry.source == "structured" and entry.index == 1 and entry.type == 22 and
            type(meta.name) == "string" and entry.text == U.clean(meta.name) and not entry.text:find("\n", 1, true) then
            if text == entry.text then return "" end
            local prefix = entry.text .. "\n"
            if text:sub(1, #prefix) == prefix then text = text:sub(#prefix + 1) end
        end
        -- There is no authoritative stat-line classification in this target.
        -- Even an exact '+7 Intellect' line can be a temporary effect amount,
        -- with its conditions in adjacent lines. Preserve all such text.
        return text
    end
    for _, block in ipairs(detail.blocks) do
        local omit = false
        if block.kind == "field" then
            local valid = not block.value:match("^Unavailable")
            if (block.label == "Name" and meta.name) or (block.label == "Item ID" and U.number(meta.id)) then
                omit = true -- The caller's heading/overview carries identity.
            elseif block.label == "Item string / variant" and meta.variant then omit = true
            elseif valid and (block.label == "Binding type ID" or block.label == "Equip location key") then omit = true
            elseif block.label == "Container locked (client flag)" and block.value == "No" then omit = true
            elseif metadata[block.label] then
                properties[#properties + 1] = metadata[block.label] .. ": " .. block.value
                omit = true
            end
        end
        if block.itemTooltip then
            for _, part in ipairs(paragraphs(tooltipText(block))) do
                local candidate = shared and shared[meta.setID] and shared[meta.setID][part.text]
                if candidate and candidate.reference then
                    R.text(result, "See " .. candidate.reference .. " below.")
                else R.text(result, part.text) end
            end
        elseif not omit then result.blocks[#result.blocks + 1] = block end
    end
    if #properties > 0 then
        table.insert(result.blocks, 1, {kind="field", label="Properties", value=table.concat(properties, "; ")})
    end
    result.status = detail.status
    return result
end

-- Bank capture uses the same item fields as carried bags. It saves detached
-- full details while the bank is accessible, then renders them without item
-- queries when the player is elsewhere. Inventory identity is validated by
-- Bank.lua independently from optional item/tooltip detail availability.
ns.Items = {}

function ns.Items.CollectStoredItem(ctx, info, bag, slot)
    local detail = R.section("stored_item", "Stored item details")
    local safe, reason = U.copy(info)
    if type(safe) ~= "table" then
        R.note(detail, "Stored item details are unavailable: " .. (reason or "not reported") .. ".", "partial")
        return detail
    end
    R.field(detail, "Bound", safe.isBound)
    R.field(detail, "Container locked (client flag)", safe.isLocked)
    item(detail, ctx, safe.itemID, safe.hyperlink, safe.itemName, false, bag, slot)
    if reason then R.note(detail, "Some stored item fields are unavailable.", "partial") end
    durability(detail, C_Container and C_Container.GetContainerItemDurability, bag, slot)
    tooltip(detail, C_TooltipInfo and C_TooltipInfo.GetBagItem, bag, slot)
    -- Bank records are kept per slot rather than merged. Do not persist
    -- duplicate internal comparison data or every tooltip entry's provenance.
    if detail.itemMeta then
        detail.itemMeta.stats, detail.itemMeta.statIdentity = nil, nil
    end
    for _, block in ipairs(detail.blocks) do
        if block.tooltipMeta then
            local metadata = block.tooltipMeta
            block.tooltipMeta = {
                source = metadata.source, nativeAdded = metadata.nativeAdded,
                nativeIssue = metadata.nativeIssue, nativeAttempted = metadata.nativeAttempted,
                entries = metadata.entries and metadata.entries[1] and {metadata.entries[1]} or {},
            }
        end
    end
    return detail
end

function ns.Items.AppendStoredItem(section, detail, ctx)
    -- No API calls belong in this path: saved stats/effects are observations
    -- from the bank visit, not freshly recalculated values for current gear.
    append(section, compact(ctx) and compactDetail(detail) or detail)
end

local equipment = {
    {1, "Head"}, {2, "Neck"}, {3, "Shoulder"}, {4, "Shirt"}, {5, "Chest"},
    {6, "Waist"}, {7, "Legs"}, {8, "Feet"}, {9, "Wrist"}, {10, "Hands"},
    {11, "Finger 1"}, {12, "Finger 2"}, {13, "Trinket 1"}, {14, "Trinket 2"},
    {15, "Back"}, {16, "Main hand"}, {17, "Off hand"}, {18, "Ranged"}, {19, "Tabard"},
}

ns.RegisterCollector("equipment", "Equipment and item details", function(s, ctx)
    if type(GetInventoryItemID) ~= "function" then
        R.note(s, "The equipment query API is unavailable.", "unsupported")
        return
    end
    local slots = {}
    for _, spec in ipairs(equipment) do slots[#slots + 1] = spec end
    local ammo = U.one(GetInventorySlotInfo, "AmmoSlot")
    if U.number(ammo) and ammo == 0 then slots[#slots + 1] = {0, "Ammunition"} end
    local found, records, overview = 0, {}, {}
    for _, spec in ipairs(slots) do
        local slot = spec[1]
        local detail = R.section("item", "Item details")
        local id, why = U.one(GetInventoryItemID, "player", slot)
        if why then
            R.field(detail, "Item", nil, why)
            overview[#overview + 1] = {spec[2], U.text(nil, why), "—"}
        elseif id == nil or id == 0 then
            R.text(detail, "Empty slot.")
            overview[#overview + 1] = {spec[2], "Empty slot", "—"}
        else
            found = found + 1
            local link, linkReason = U.one(GetInventoryItemLink, "player", slot)
            item(detail, ctx, id, link, nil, true, nil, slot)
            if linkReason then R.note(detail, "Item link: " .. U.text(nil, linkReason), "partial") end
            local quantity, quantityReason = U.one(GetInventoryItemCount, "player", slot)
            R.field(detail, "Count", quantity, quantityReason)
            durability(detail, GetInventoryItemDurability, slot)
            tooltip(detail, C_TooltipInfo and C_TooltipInfo.GetInventoryItem, "player", slot)
            overview[#overview + 1] = {spec[2], detail.itemMeta.name or U.text(nil, "name not loaded"), id}
        end
        records[#records + 1] = {slot=slot, slotName=spec[2], detail=detail, id=id, reason=why}
    end
    local shared, sharedBlocks
    if compact(ctx) then
        R.table(s, {"Slot", "Item", "Item ID"}, overview)
        shared, sharedBlocks = sharedSetText(records)
    end
    for _, record in ipairs(records) do
        if not compact(ctx) or record.detail.itemMeta or record.reason then
            local meta = record.detail.itemMeta
            local title = record.slotName .. " (slot " .. record.slot .. ")"
            if compact(ctx) and meta then title = record.slotName .. ": " .. U.text(meta.name or record.id) .. " (item " .. U.text(record.id) .. ")" end
            R.heading(s, title)
            append(s, compact(ctx) and compactDetail(record.detail, shared) or record.detail)
        end
    end
    if sharedBlocks and #sharedBlocks > 0 then
        R.note(s, "The following exact tooltip paragraphs are shared by equipped items with the same reported item-set ID. Counts and bonus wording are reproduced from the client; activation is not inferred.")
        for _, block in ipairs(sharedBlocks) do
            R.heading(s, block.reference)
            R.text(s, block.text)
        end
    end
    s.count = found
    if found == 0 and s.status == "complete" then s.status = "empty" end
    R.note(s, "Structured stats are the client's item fields. Tooltip text retains readable enchants, set bonuses and effects; no proc model or summed gear baseline is inferred.")
    if compact(ctx) then R.note(s, "Compact display omits raw item strings and diagnostic binding/equip keys. A typed leading item name is shown once. Stat text is retained even when it repeats a table value, because it can describe a conditional effect. Full mode retains all metadata.") end
end)

ns.RegisterCollector("bags", "Carried bags and items", function(s, ctx)
    local api = C_Container
    if not api or type(api.GetContainerNumSlots) ~= "function" or
        type(api.GetContainerItemInfo) ~= "function" then
        R.note(s, "The carried-container query API is unavailable.", "unsupported")
        return
    end
    local bags = {0, 1, 2, 3, 4}
    local reagent = Enum and Enum.BagIndex and U.number(Enum.BagIndex.ReagentBag)
    if reagent == 5 then bags[#bags + 1] = reagent end
    local found, groups, bySignature, bagRows = 0, {}, {}, {}
    for _, bag in ipairs(bags) do
        local slots, slotsReason = U.one(api.GetContainerNumSlots, bag)
        slots = U.number(slots)
        local name = U.one(api.GetBagName, bag)
        local bagName = (name or (bag == 0 and "Backpack" or "Bag")) .. " (bag " .. bag .. ")"
        if not compact(ctx) then R.heading(s, bagName) end
        if not slots or slots < 0 or slots ~= math.floor(slots) then
            R.field(s, compact(ctx) and (bagName .. " slots") or "Slots", nil, slotsReason or "unavailable")
        elseif slots == 0 then
            if compact(ctx) then bagRows[#bagRows + 1] = {bagName, 0, "—"}
            else R.text(s, "No container slots reported.") end
        else
            if not compact(ctx) then R.field(s, "Slots", slots, slotsReason) end
            local free, freeReason = U.one(api.GetContainerNumFreeSlots, bag)
            if compact(ctx) then
                bagRows[#bagRows + 1] = {bagName, slots, U.text(free, freeReason)}
                if slotsReason or freeReason or free == nil then R.note(s, bagName .. " has incomplete slot counts.", "partial") end
            else R.field(s, "Free slots", free, freeReason) end
            if slots > 200 then R.note(s, "This bag exceeds the 200-slot scan limit; the section is incomplete.", "partial") end
            for slot = 1, math.min(slots, 200) do
                local info, reason = U.one(api.GetContainerItemInfo, bag, slot)
                if type(info) == "table" then
                    found = found + 1
                    local detail = R.section("item", "Item details")
                    R.field(detail, "Bound", info.isBound)
                    R.field(detail, "Container locked (client flag)", info.isLocked)
                    item(detail, ctx, info.itemID, info.hyperlink, info.itemName, false, bag, slot)
                    if reason then R.note(detail, "Some container item fields are unavailable.", "partial") end
                    durability(detail, api.GetContainerItemDurability, bag, slot)
                    tooltip(detail, C_TooltipInfo and C_TooltipInfo.GetBagItem, bag, slot)
                    local quantity = U.number(info.stackCount)
                    if quantity and (quantity <= 0 or quantity ~= math.floor(quantity)) then
                        quantity = nil
                        R.note(detail, "Stack quantity was not a positive whole number.", "partial")
                    end
                    local signature
                    -- Never combine by base item ID alone. Require an exact
                    -- observed link, binding and matching readable properties,
                    -- durability, lock status, effects and descriptions. Unknown
                    -- quantities or partial records remain separate.
                    if detail.status == "complete" and U.number(info.itemID) and
                        type(info.hyperlink) == "string" and info.hyperlink:find("|Hitem:", 1, true) and
                        type(info.isBound) == "boolean" and quantity and quantity > 0 then
                        signature = info.hyperlink .. "\n" .. table.concat(detail.itemMeta.statIdentity, "\n") .. "\n" .. R.render({sections = {detail}, client="signature", locale="", timestamp="", elapsed=0})
                    end
                    local group = signature and bySignature[signature]
                    if not group then
                        group = { detail = detail, name = detail.itemMeta.name or info.itemName or info.itemID, id=U.number(info.itemID),
                            count = quantity, locations = {} }
                        groups[#groups + 1] = group
                        if signature then bySignature[signature] = group end
                    else group.count = group.count + quantity end
                    group.locations[#group.locations + 1] = string.format("%d:%d x%s", bag, slot, U.text(quantity))
                elseif reason or info ~= nil then
                    R.field(s, "Bag " .. bag .. ", slot " .. slot, nil, reason or "unavailable")
                end
            end
        end
    end
    if compact(ctx) then R.table(s, {"Container", "Slots", "Free"}, bagRows) end
    local totals, totalOrder = {}, {}
    for _, group in ipairs(groups) do
        if group.id and group.id > 0 and group.id == math.floor(group.id) then
            local total = totals[group.id]
            if not total then
                total = {id=group.id, name=group.name, known=0, unknown=0, groups=0}
                totals[group.id] = total
                totalOrder[#totalOrder + 1] = total
            end
            total.groups = total.groups + 1
            group.ordinal = total.groups
            if group.count and group.count >= 0 and group.count == math.floor(group.count) then total.known = total.known + group.count
            else total.unknown = total.unknown + 1 end
        end
    end
    local totalRows = {}
    for _, total in ipairs(totalOrder) do
        if total.groups > 1 then
            totalRows[#totalRows + 1] = {total.name, total.id, total.known, total.unknown, total.groups}
        end
    end
    if #totalRows > 0 then
        R.heading(s, "Observed totals for repeated item IDs")
        R.table(s, {"Item", "Item ID", "Known quantity", "Groups with unknown quantity", "Separate groups"}, totalRows)
        R.note(s, "Totals add readable quantities by base item ID, including separate variants and incomplete records. They do not mean those groups are interchangeable or that unreadable slots contain none. Unknown quantities are not counted as zero.")
    end
    R.heading(s, "Carried items (identical observed stacks grouped)")
    R.field(s, "Occupied slots", found)
    R.field(s, "Item groups", #groups)
    for _, group in ipairs(groups) do
        local title = U.text(group.name)
        if compact(ctx) then
            title = title .. " (item " .. U.text(group.id) .. ")"
            local total = group.id and totals[group.id]
            if total and total.groups > 1 then title = title .. " — group " .. group.ordinal .. " of " .. total.groups end
        end
        R.heading(s, title)
        R.field(s, "Count", group.count)
        R.field(s, "Locations (bag:slot x count)", table.concat(group.locations, ", "))
        append(s, compact(ctx) and compactDetail(group.detail) or group.detail)
    end
    s.count = found
    if found == 0 and s.status == "complete" then s.status = "empty" end
    R.note(s, "Only carried bags are queried here. Counts are occupied slots; groups retain all readable slot locations. Incomplete item records are not merged. The client lock flag can indicate a temporary transaction lock, not a user sell-protection setting. The character bank has its own last-observed section; keyring, mailbox and account storage are outside this version.")
    if compact(ctx) then R.note(s, "Compact display hides raw item strings and diagnostic keys, but grouping still compares full observed variants and exact readable properties. Distinct or incomplete groups remain separate; use full mode for the raw variants.") end
end)
