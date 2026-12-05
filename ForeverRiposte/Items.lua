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

local function item(s, ctx, id, link, fallbackName)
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
        local properties = {
            {3, "Quality ID"}, {4, "Base item level"}, {5, "Required level"},
            {6, "Type"}, {7, "Subtype"}, {8, "Maximum stack size"},
            {12, "Class ID"}, {13, "Subclass ID"}, {14, "Binding type ID"},
        }
        for _, property in ipairs(properties) do
            R.field(s, property[2], values[property[1]], values.issues[property[1]])
        end
        if values[9] and values[9] ~= "" then R.field(s, "Equip location key", values[9]) end
        R.field(s, "Vendor value per item", U.money(values[11]), values.issues[11])
        if values[16] then R.field(s, "Item set ID", values[16]) end
        if values[17] ~= nil then R.field(s, "Crafting reagent", values[17]) end
        if type(values[18]) == "string" and values[18] ~= "" then R.field(s, "Description", values[18]) end
        local detailed = api("GetDetailedItemLevelInfo")
        if type(detailed) == "function" then
            local level, why = U.one(detailed, query)
            if level or why then R.field(s, "Effective item level", level, why) end
        end
    end
    if link then
        local stats, why = U.one(api("GetItemStats"), link)
        if type(stats) == "table" then
            local rows = {}
            for _, key in ipairs(U.keys(stats)) do
                local label = type(key) == "string" and U.copy(_G[key]) or nil
                rows[#rows + 1] = { key, type(label) == "string" and label or key, U.text(stats[key]) }
            end
            if #rows > 0 then R.table(s, { "Client stat key", "Stat", "Value" }, rows)
            else R.text(s, "No structured stat entries reported; readable effects follow in the tooltip.") end
        elseif why then R.note(s, "Structured item stats: " .. U.text(nil, why), "partial") end
        if why and type(stats) == "table" then R.note(s, "Some structured item stats are unavailable.", "partial") end
    end
    if query and type(api("GetItemSpell")) == "function" then
        local spell, why = U.call(api("GetItemSpell"), query)
        if spell and spell[1] then
            R.field(s, "Associated item spell", spell[1])
            R.field(s, "Associated item spell ID", spell[2])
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
            item(s, ctx, id, link)
            if linkReason then R.note(s, "Item link: " .. U.text(nil, linkReason), "partial") end
            local quantity, quantityReason = U.one(GetInventoryItemCount, "player", slot)
            R.field(s, "Count", quantity, quantityReason)
            durability(s, GetInventoryItemDurability, slot)
            local tooltip, tooltipReason = U.one(C_TooltipInfo and C_TooltipInfo.GetInventoryItem, "player", slot)
            ns.AddTooltip(s, tooltip, tooltipReason)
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
    local found = 0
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
                    R.heading(s, "Bag " .. bag .. ", slot " .. slot .. ": " .. U.text(info.itemName or info.itemID))
                    R.field(s, "Count", info.stackCount)
                    if info.isBound ~= nil then R.field(s, "Bound", info.isBound) end
                    item(s, ctx, info.itemID, info.hyperlink, info.itemName)
                    if reason then R.note(s, "Some container item fields are unavailable.", "partial") end
                    durability(s, api.GetContainerItemDurability, bag, slot)
                    local tooltip, why = U.one(C_TooltipInfo and C_TooltipInfo.GetBagItem, bag, slot)
                    ns.AddTooltip(s, tooltip, why)
                elseif reason or info ~= nil then
                    R.field(s, "Bag " .. bag .. ", slot " .. slot, nil, reason or "unavailable")
                end
            end
        end
    end
    s.count = found
    if found == 0 and s.status == "complete" then s.status = "empty" end
    R.note(s, "Only the backpack and equipped carried bags are queried. Bank, keyring, mailbox and account storage are outside this MVP.")
end)
