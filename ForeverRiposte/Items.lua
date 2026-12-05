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
    R.field(s, "Item ID", id)
    -- Keep the complete variant, including enchant, suffix and bonus fields.
    -- The clickable WoW markup itself is deliberately not exported.
    local itemString = type(link) == "string" and link:match("|H(item:[^|]+)|h")
    if not itemString and type(link) == "string" and link:match("^item:") then itemString = link end
    R.field(s, "Item string / variant", itemString, not itemString and "not loaded or unavailable" or nil)
    local query = link or id
    local values, reason
    if query then values, reason = U.call(api("GetItemInfo"), query) end
    local name = values and values[1]
    R.field(s, "Name", name or fallbackName)
    if not name then
        R.note(s, "Item details are pending, restricted, or unavailable; this item is still included.", "partial")
        if ctx and ctx.requestItem and id then ctx.requestItem(id) end
    end
    if reason then R.note(s, "Some item properties are unavailable: " .. reason .. ".", "partial") end
    if values and name then
        local quality = U.number(values[3])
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
                rows[#rows + 1] = { type(label) == "string" and label or key, U.text(stats[key]) }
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
                end
            end
        elseif why then R.note(s, "Item spell: " .. U.text(nil, why), "partial") end
    end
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
    local found = 0
    for _, spec in ipairs(slots) do
        local slot = spec[1]
        R.heading(s, spec[2] .. " (slot " .. slot .. ")")
        local id, why = U.one(GetInventoryItemID, "player", slot)
        if why then
            R.field(s, "Item", nil, why)
        elseif id == nil or id == 0 then
            R.text(s, "Empty slot.")
        else
            found = found + 1
            local link, linkReason = U.one(GetInventoryItemLink, "player", slot)
            item(s, ctx, id, link, nil, true, nil, slot)
            if linkReason then R.note(s, "Item link: " .. U.text(nil, linkReason), "partial") end
            local quantity, quantityReason = U.one(GetInventoryItemCount, "player", slot)
            R.field(s, "Count", quantity, quantityReason)
            durability(s, GetInventoryItemDurability, slot)
            ns.AddTooltip(s, C_TooltipInfo and C_TooltipInfo.GetInventoryItem, "player", slot)
        end
    end
    s.count = found
    if found == 0 and s.status == "complete" then s.status = "empty" end
    R.note(s, "Structured stats are the client's item fields. Tooltip text retains readable enchants, set bonuses and effects; no proc model or summed gear baseline is inferred.")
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
    local found, groups, bySignature = 0, {}, {}
    for _, bag in ipairs(bags) do
        local slots, slotsReason = U.one(api.GetContainerNumSlots, bag)
        slots = U.number(slots)
        local name = U.one(api.GetBagName, bag)
        R.heading(s, (name or (bag == 0 and "Backpack" or "Bag")) .. " (bag " .. bag .. ")")
        if not slots or slots < 0 or slots ~= math.floor(slots) then
            R.field(s, "Slots", nil, slotsReason or "unavailable")
        elseif slots == 0 then
            R.text(s, "No container slots reported.")
        else
            R.field(s, "Slots", slots, slotsReason)
            local free, freeReason = U.one(api.GetContainerNumFreeSlots, bag)
            R.field(s, "Free slots", free, freeReason)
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
                    ns.AddTooltip(detail, C_TooltipInfo and C_TooltipInfo.GetBagItem, bag, slot)
                    local quantity = U.number(info.stackCount)
                    local signature
                    -- Never combine by base item ID alone. Require an exact
                    -- observed link, binding and matching readable properties,
                    -- durability, lock status, effects and descriptions. Unknown
                    -- quantities or partial records remain separate.
                    if detail.status == "complete" and U.number(info.itemID) and
                        type(info.hyperlink) == "string" and info.hyperlink:find("|Hitem:", 1, true) and
                        type(info.isBound) == "boolean" and quantity and quantity > 0 then
                        signature = info.hyperlink .. "\n" .. R.render({sections = {detail}, client="signature", locale="", timestamp="", elapsed=0})
                    end
                    local group = signature and bySignature[signature]
                    if not group then
                        group = { detail = detail, name = info.itemName or info.itemID,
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
    R.heading(s, "Carried items (identical observed stacks grouped)")
    R.field(s, "Occupied slots", found)
    R.field(s, "Item groups", #groups)
    for _, group in ipairs(groups) do
        R.heading(s, U.text(group.name))
        R.field(s, "Count", group.count)
        R.field(s, "Locations (bag:slot x count)", table.concat(group.locations, ", "))
        for _, block in ipairs(group.detail.blocks) do s.blocks[#s.blocks + 1] = block end
        if group.detail.status ~= "complete" and s.status == "complete" then s.status = "partial" end
    end
    s.count = found
    if found == 0 and s.status == "complete" then s.status = "empty" end
    R.note(s, "Only carried bags are queried. Counts are occupied slots; groups retain all readable slot locations. Incomplete item records are not merged. The client lock flag can indicate a temporary transaction lock, not a user sell-protection setting. Bank, keyring, mailbox and account storage are outside this version.")
end)
