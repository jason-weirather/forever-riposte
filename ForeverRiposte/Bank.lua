-- SPDX-License-Identifier: Apache-2.0
-- Last observed current-character bank. No bank contents are queried away.
local addonName, ns = ...
local U, R = ns.Util, ns.Report
local B = {}
ns.Bank = B

local SCHEMA, MAX_TABS, MAX_SLOTS, MAX_ITEMS = 1, 20, 200, 2000
local MAX_BYTES, MAX_KEYS, CHUNK, MAX_ATTEMPTS = 4 * 1024 * 1024, 250000, 12, 3
local opened, generation, pending, initialized = false, 0, false, false
local db = nil

local function integer(value, minimum, maximum)
    value = U.number(value)
    if value and value == math.floor(value) and value >= minimum and value <= maximum then return value end
end

local function textField(value, key, limit, required)
    local text, why = U.readField(value, key)
    if why then return nil, why end
    if text == nil and not required then return nil end
    if type(text) ~= "string" or #text > limit or (required and text == "") then return nil, "invalid saved text" end
    return text
end

local function dense(value, maximum)
    local indices, why = U.publicIndices(value, maximum)
    if not indices or why then return nil, why or "invalid array" end
    for index, key in ipairs(indices) do if index ~= key then return nil, "sparse array" end end
    return indices
end

local function charge(value, budget, depth)
    if depth > 12 then return false end
    if type(value) == "string" then budget.bytes = budget.bytes + #value
    elseif type(value) == "table" then
        for key, child in pairs(value) do
            budget.keys = budget.keys + 1
            if budget.keys > MAX_KEYS or not charge(key, budget, depth + 1) or not charge(child, budget, depth + 1) then return false end
        end
    end
    return budget.bytes <= MAX_BYTES
end

local function validDetail(detail)
    if type(detail) ~= "table" or type(detail.blocks) ~= "table" or
        (detail.status ~= "complete" and detail.status ~= "partial") or not dense(detail.blocks,1000) then return false end
    local meta = detail.itemMeta
    if meta ~= nil then
        if type(meta) ~= "table" or (meta.name ~= nil and type(meta.name) ~= "string") or
            (meta.variant ~= nil and type(meta.variant) ~= "string") or
            (meta.id ~= nil and not U.number(meta.id)) or (meta.setID ~= nil and not U.number(meta.setID)) then return false end
    end
    for _, block in ipairs(detail.blocks) do
        if type(block) ~= "table" then return false end
        if block.kind == "field" then
            if type(block.label) ~= "string" or type(block.value) ~= "string" then return false end
        elseif block.kind == "text" or block.kind == "note" or block.kind == "heading" then
            if type(block.text) ~= "string" then return false end
        elseif block.kind == "table" then
            local headers, rows = dense(block.headers,32), dense(block.rows,1000)
            if not headers or not rows then return false end
            for _, column in ipairs(headers) do if type(block.headers[column]) ~= "string" then return false end end
            for _, index in ipairs(rows) do
                local row = block.rows[index]
                local cells = dense(row,32)
                if not cells or #cells ~= #headers then return false end
                for _, column in ipairs(cells) do
                    local value = row[column]
                    if type(value) ~= "string" and type(value) ~= "boolean" and not U.number(value) then return false end
                end
            end
        else return false end
        if block.itemTooltip and block.kind ~= "text" then return false end
        local tooltip = block.tooltipMeta
        if tooltip ~= nil then
            if type(tooltip) ~= "table" then return false end
            if tooltip.entries ~= nil then
                local entries = dense(tooltip.entries,1)
                if not entries then return false end
                for _, index in ipairs(entries) do
                    local entry = tooltip.entries[index]
                    if type(entry) ~= "table" or type(entry.text) ~= "string" or
                        (entry.source ~= nil and type(entry.source) ~= "string") or
                        (entry.index ~= nil and not U.number(entry.index)) or
                        (entry.type ~= nil and not U.number(entry.type)) then return false end
                end
            end
        end
    end
    return true
end

-- SavedVariables are local Lua data, but validate their shape and size before
-- rendering. Copy each item separately rather than overflowing U.copy's budget
-- on an otherwise legitimate large bank snapshot.
local function validateSnapshot(raw)
    if not U.tableReadable(raw) then return nil end
    local timestamp = textField(raw, "timestamp", 128, true)
    local observed = integer(U.readField(raw, "observed"), 0, 9007199254740991)
    local client = textField(raw, "client", 256, true)
    local rawTabs = U.readField(raw, "tabs")
    local indices = dense(rawTabs, MAX_TABS)
    if not timestamp or not observed or not client or not indices or #indices == 0 then return nil end
    local snapshot = {timestamp=timestamp, observed=observed, client=client, tabs={}, count=0, slots=0, partial=false}
    local ids, budget = {}, {bytes=0,keys=0}
    if not charge({timestamp=timestamp,observed=observed,client=client},budget,0) then return nil end
    for _, index in ipairs(indices) do
        local rawTab = U.readField(rawTabs, index)
        if not U.tableReadable(rawTab) then return nil end
        local id = integer(U.readField(rawTab, "id"), 1, 100000)
        local slots = integer(U.readField(rawTab, "slots"), 0, MAX_SLOTS)
        local free = integer(U.readField(rawTab, "free"), 0, MAX_SLOTS)
        local name = textField(rawTab, "name", 512, true)
        local rawItems = U.readField(rawTab, "items")
        local itemIndices = dense(rawItems, MAX_SLOTS)
        if not id or ids[id] or not slots or not free or free > slots or not name or not itemIndices or #itemIndices ~= slots - free then return nil end
        if index == 1 and slots == 0 then return nil end
        ids[id] = true
        local tab = {id=id,name=name,slots=slots,free=free,items={}}
        local rawBag,bagWhy = U.readField(rawTab,"bag")
        if bagWhy then return nil end
        if rawBag ~= nil then
            local bag, why = U.copy(rawBag)
            if why or type(bag) ~= "table" or not integer(bag.slot,2,MAX_TABS) or
                (bag.state ~= "present" and bag.state ~= "empty" and bag.state ~= "unavailable") or
                (bag.state == "present" and (type(bag.link) ~= "string" or bag.link == "")) or
                (bag.link ~= nil and (type(bag.link) ~= "string" or #bag.link > 4096)) or
                (bag.name ~= nil and (type(bag.name) ~= "string" or #bag.name > 1024)) or
                (bag.warning ~= nil and (type(bag.warning) ~= "string" or #bag.warning > 1024)) then return nil end
            tab.bag=bag
            if bag.state=="unavailable" then snapshot.partial=true end
        end
        if not charge({id=id,name=name,slots=slots,free=free,bag=tab.bag},budget,0) then return nil end
        local occupied = {}
        for _, itemIndex in ipairs(itemIndices) do
            local rawItem = U.readField(rawItems, itemIndex)
            if not U.tableReadable(rawItem) then return nil end
            local slot = integer(U.readField(rawItem, "slot"), 1, slots)
            local itemID = integer(U.readField(rawItem, "id"), 1, 9007199254740991)
            local count = integer(U.readField(rawItem, "count"), 1, 9007199254740991)
            local link, linkWhy = textField(rawItem, "link", 4096, false)
            local nameValue, nameWhy = textField(rawItem, "name", 1024, false)
            local detail, why = U.copy(U.readField(rawItem, "detail"))
            if not slot or occupied[slot] or not itemID or not count or linkWhy or nameWhy or why or not validDetail(detail) then return nil end
            local entry = {slot=slot,id=itemID,count=count,link=link,name=nameValue,detail=detail}
            if not charge(entry, budget, 0) then return nil end
            occupied[slot] = true
            tab.items[#tab.items+1] = entry
            snapshot.count = snapshot.count + 1
            if snapshot.count > MAX_ITEMS then return nil end
            if detail.status ~= "complete" then snapshot.partial = true end
        end
        snapshot.slots = snapshot.slots + slots
        snapshot.tabs[#snapshot.tabs+1] = tab
    end
    return snapshot
end

local function initialize()
    if initialized then return end
    initialized = true
    local raw = ForeverRiposteBankDB
    db = {schema=SCHEMA}
    if not U.readable(raw) then
        db.warning = "The saved bank data is inaccessible. Open your character bank to rebuild it."
    elseif raw ~= nil then
        if U.tableReadable(raw) and U.readField(raw, "schema") == SCHEMA then
            local saved = U.readField(raw, "snapshot")
            if saved ~= nil then
                db.snapshot = validateSnapshot(saved)
                if not db.snapshot then db.warning = "The saved bank snapshot was invalid or exceeded its bounds. Open your character bank to rebuild it." end
            end
            if U.readField(raw, "dirty") == true then db.dirty = true end
            local warning = textField(raw, "warning", 2048, false)
            if warning then db.warning = db.warning or warning end
        else db.warning = "The saved bank schema is unavailable or unsupported. Open your character bank to rebuild it." end
    end
    ForeverRiposteBankDB = db
end

local function characterType()
    return Enum and Enum.BankType and U.number(Enum.BankType.Character)
end

local function accessible()
    if not opened then return false, "Character bank is closed." end
    if U.inCombat() then return false, "Bank capture is paused during combat." end
    local kind = characterType()
    if kind == nil or not C_Bank or type(C_Bank.CanViewBank) ~= "function" then return false, "Character-bank access API is unavailable." end
    local allowed, why = U.one(C_Bank.CanViewBank, kind)
    if why then return false, "Character-bank access could not be verified: " .. why .. "." end
    if allowed ~= true then return false, "This interaction does not currently expose the character bank." end
    return true
end

local function after(delay, fn)
    if C_Timer and type(C_Timer.After) == "function" then C_Timer.After(delay, fn); return true end
    return false
end

local function fail(message)
    pending = false
    db.warning = message .. " The previous bank snapshot, if any, is retained."
end

-- Equipped bank bags are separate from the items inside them. Record their
-- identity when available; an optional bag-link failure must not erase a fully
-- observed inventory. Only a verified absent bag can explain zero capacity.
local function bankBag(id,firstBank)
    local socket=integer(id-firstBank+1,2,MAX_TABS)
    if not socket then return nil,false end
    local bag={slot=socket,state="unavailable"}
    local bagBased,why=U.one(C_Bank and C_Bank.ShouldUsePlayerBagsInBank)
    if not why and bagBased==false then return nil,false end
    local factory=ItemLocation and ItemLocation.CreateFromBagAndSlot
    local bankBags=Enum and Enum.BagIndex and U.number(Enum.BagIndex.Characterbanktab)
    if why or bagBased~=true or type(factory)~="function" or bankBags==nil then
        bag.warning="Equipped bank-bag metadata is unavailable."
        return bag,false
    end
    local ok,location=pcall(factory,ItemLocation,bankBags,socket)
    if not ok or not U.tableReadable(location) then
        bag.warning="Equipped bank-bag location is unavailable."
        return bag,false
    end
    local exists,existsWhy=U.one(C_Item and C_Item.DoesItemExist,location)
    if existsWhy or (exists~=true and exists~=false) then
        bag.warning="Equipped bank-bag presence is restricted or unavailable."
        return bag,false
    end
    if exists==false then bag.state="empty"; return bag,true end
    local link,linkWhy=U.one(C_Item and C_Item.GetItemLink,location)
    if linkWhy or type(link)~="string" or link=="" or #link>4096 then
        bag.warning="Equipped bank-bag item link is restricted or unavailable."
        return bag,false
    end
    bag.state,bag.link,bag.name="present",link,U.clean(link)
    return bag,false
end

local function readLayout()
    local kind = characterType()
    if not C_Bank or not C_Container or type(C_Bank.FetchPurchasedBankTabIDs) ~= "function" or
        type(C_Bank.FetchNumPurchasedBankTabs) ~= "function" or type(C_Bank.FetchPurchasedBankTabData) ~= "function" or
        type(C_Container.GetContainerNumSlots) ~= "function" or type(C_Container.GetContainerNumFreeSlots) ~= "function" or
        type(C_Container.GetContainerItemInfo) ~= "function" then return nil, "Required character-bank APIs are unavailable.", false end
    local ids, idWhy = U.one(C_Bank.FetchPurchasedBankTabIDs, kind)
    local purchased, countWhy = U.one(C_Bank.FetchNumPurchasedBankTabs, kind)
    local data, dataWhy = U.one(C_Bank.FetchPurchasedBankTabData, kind)
    if idWhy or countWhy or dataWhy then return nil, "Bank tab metadata is restricted or inaccessible.", false end
    purchased = integer(purchased, 1, MAX_TABS)
    local indices = dense(ids, MAX_TABS)
    local dataIndices = dense(data, MAX_TABS)
    if not purchased or not indices or not dataIndices or #indices ~= purchased or #dataIndices ~= purchased then
        return nil, "The full purchased bank-tab list has not been reported.", true
    end
    local metadata, seen, tabs, orderedIDs = {}, {}, {}, {}
    for _, index in ipairs(dataIndices) do
        local row = data[index]
        if type(row) ~= "table" then return nil, "Bank tab metadata is incomplete.", true end
        local id = integer(row.ID, 1, 100000)
        if not id or metadata[id] or row.bankType ~= kind then return nil, "Bank tab identity or character-bank scope is inconsistent.", false end
        metadata[id] = row
    end
    for _, index in ipairs(indices) do
        local id = integer(ids[index], 1, 100000)
        if not id or seen[id] or not metadata[id] then return nil, "Bank tab identifiers are incomplete or inconsistent.", true end
        seen[id] = true
        orderedIDs[#orderedIDs+1] = id
    end
    table.sort(orderedIDs)
    local firstBank = Enum and Enum.BagIndex and U.number(Enum.BagIndex.CharacterBankTab_1)
    if not firstBank or orderedIDs[1] ~= firstBank then return nil, "The base character-bank identifier has not been reported.", true end
    local characterIDs={}
    for index=1,MAX_TABS do
        local id=U.number(Enum.BagIndex["CharacterBankTab_"..index])
        if id then characterIDs[id]=true end
    end
    for _, id in ipairs(orderedIDs) do
        if not characterIDs[id] then return nil,"The bank returned a container outside the public character-bank identifiers.",false end
        local slots, slotWhy = U.one(C_Container.GetContainerNumSlots, id)
        local free, freeWhy = U.one(C_Container.GetContainerNumFreeSlots, id)
        if slotWhy or freeWhy then return nil, "Bank capacity fields are restricted or inaccessible.", false end
        slots, free = integer(slots, 0, MAX_SLOTS), integer(free, 0, MAX_SLOTS)
        if not slots or not free or free > slots then return nil, "Bank capacity is unavailable or exceeds the scan bound.", true end
        local bag,unused = bankBag(id,firstBank)
        if slots == 0 then
            if id == firstBank then return nil, "The base bank has not loaded its capacity.", true end
            if not unused then return nil, "A zero-capacity bank container could not be confirmed as an unused bag slot.", bag==nil or bag.state~="unavailable" end
        elseif unused then
            bag.state,bag.warning="unavailable","Equipped bank-bag presence and loaded capacity disagree."
        end
        local name = metadata[id].name
        if type(name) ~= "string" or name == "" then name = "Bank container " .. id end
        tabs[#tabs+1] = {id=id,name=name,slots=slots,free=free,items={},bag=bag}
    end
    return tabs
end

local function sameLayout(a, b)
    if #a ~= #b then return false end
    for index, tab in ipairs(a) do
        local other = b[index]
        if tab.id ~= other.id or tab.name ~= other.name or tab.slots ~= other.slots or tab.free ~= other.free then return false end
        if tab.bag and other.bag and tab.bag.link and other.bag.link and tab.bag.link ~= other.bag.link then return false end
    end
    return true
end

local function sameInventory(a, b)
    if not sameLayout(a,b) then return false end
    for index, tab in ipairs(a) do
        local other = b[index]
        if #tab.items ~= #other.items then return false end
        for itemIndex, item in ipairs(tab.items) do
            local nextItem = other.items[itemIndex]
            if item.slot ~= nextItem.slot or item.id ~= nextItem.id or item.count ~= nextItem.count or item.link ~= nextItem.link then return false end
        end
    end
    return true
end

local function basicItem(bag, slot)
    local info, why = U.one(C_Container.GetContainerItemInfo, bag, slot)
    if why then return nil, "Bank slot data is restricted or inaccessible.", false end
    if info == nil then return false end
    if type(info) ~= "table" then return nil, "Bank slot data is malformed.", false end
    local id = integer(info.itemID, 1, 9007199254740991)
    local count = integer(info.stackCount, 1, 9007199254740991)
    if not id or not count then return nil, "An occupied bank slot has not reported its item identity and quantity.", true end
    if info.hyperlink ~= nil and (type(info.hyperlink) ~= "string" or #info.hyperlink > 4096) then return nil, "Bank item variant data is invalid.", false end
    return {slot=slot,id=id,count=count,link=info.hyperlink,name=type(info.itemName)=="string" and info.itemName or nil}, nil, nil, info
end

local function beginCapture(token, attempt)
    if token ~= generation or not pending then return end
    local allowed, why = accessible()
    if not allowed then fail(why); return end
    local tabs, layoutWhy, retryable = readLayout()
    local function retry(message, retry)
        if token ~= generation then return end
        if retry and attempt < MAX_ATTEMPTS then
            if after(0.5, function() beginCapture(token, attempt + 1) end) then return end
        end
        fail(message)
    end
    if not tabs then retry(layoutWhy, retryable); return end
    local budget, count = {bytes=0,keys=0}, 0
    local function scan(target, details, done)
        local tabIndex, slot = 1, 1
        local function chunk()
            if token ~= generation or not pending then return end
            local canRead, accessWhy = accessible()
            if not canRead then fail(accessWhy); return end
            local work = 0
            while tabIndex <= #target and work < CHUNK do
                local tab = target[tabIndex]
                if slot > tab.slots then
                    if #tab.items ~= tab.slots - tab.free then retry("Bank contents and free-slot counts do not yet agree.", true); return end
                    tabIndex, slot = tabIndex + 1, 1
                else
                    local entry, entryWhy, entryRetry, info = basicItem(tab.id,slot)
                    if entry == nil then retry(entryWhy,entryRetry); return end
                    if entry then
                        if details then
                            count = count + 1
                            if count > MAX_ITEMS then retry("The bank exceeds the 2000-item snapshot bound.",false); return end
                            local detail
                            if ns.Items and type(ns.Items.CollectStoredItem) == "function" then
                                local ok, value = pcall(ns.Items.CollectStoredItem, {mode="full"}, info, tab.id, slot)
                                if ok then
                                    local copy, copyWhy = U.copy(value)
                                    if not copyWhy then detail = copy end
                                end
                            end
                            if type(detail) ~= "table" or type(detail.blocks) ~= "table" then
                                detail = R.section("bank_item", "Bank item")
                                R.note(detail,"Stored item details could not be collected.","partial")
                            end
                            entry.detail = detail
                            if not charge(entry,budget,0) then retry("The bank snapshot exceeds its bounded saved-data size.",false); return end
                        end
                        tab.items[#tab.items+1] = entry
                    end
                    slot, work = slot + 1, work + 1
                end
            end
            if tabIndex <= #target then
                if not after(0.01,chunk) then retry("The client timer API is unavailable for a bounded bank scan.",false) end
            else done() end
        end
        chunk()
    end
    scan(tabs,true,function()
        if not after(0.15,function()
            if token ~= generation or not pending then return end
            local canRead, accessWhy = accessible()
            if not canRead then fail(accessWhy); return end
            local verification, verifyWhy, verifyRetry = readLayout()
            if not verification then retry(verifyWhy,verifyRetry); return end
            if not sameLayout(tabs,verification) then retry("Bank layout changed during capture.",true); return end
            scan(verification,false,function()
                if token ~= generation or not pending then return end
                local stillAllowed, accessMessage = accessible()
                if not stillAllowed then fail(accessMessage); return end
                local finalLayout, finalWhy, finalRetry = readLayout()
                if not finalLayout then retry(finalWhy,finalRetry); return end
                if not sameInventory(tabs,verification) or not sameLayout(tabs,finalLayout) then retry("Bank contents changed during capture.",true); return end
                local build = U.call(GetBuildInfo)
                local observed = integer(U.one(GetServerTime),0,9007199254740991)
                if not observed then retry("The bank observation time is unavailable.",false); return end
                local snapshot = validateSnapshot({timestamp=U.timestamp(),observed=observed,tabs=tabs,
                    client=build and (U.text(build[1]) .. " (build " .. U.text(build[2]) .. "; interface " .. U.text(build[4]) .. ")") or "Unavailable"})
                if not snapshot then retry("The captured bank snapshot failed validation.",false); return end
                db.snapshot, db.dirty, db.warning = snapshot, nil, nil
                pending = false
            end)
        end) then retry("The client timer API is unavailable for bank verification.",false) end
    end)
end

function B.RequestRefresh()
    initialize()
    local allowed, why = accessible()
    if not allowed then
        if opened then db.warning = why end
        return false
    end
    if pending then return true end
    generation = generation + 1
    local token = generation
    pending, db.dirty = true, true
    db.warning = "Bank refresh is pending; cached contents may predate recent changes."
    if not after(0.2,function() beginCapture(token,1) end) then fail("The client timer API is unavailable for a bounded bank scan.") end
    return pending
end

function B.IsPending() return pending end

function B.GetSnapshot()
    initialize()
    return db.snapshot and validateSnapshot(db.snapshot) or nil
end

local function invalidate(message)
    generation = generation + 1
    if pending then
        pending = false
        db.dirty = true
        db.warning = message .. " Cached contents may predate recent changes."
    end
end

local events = CreateFrame("Frame")
for _, event in ipairs({"ADDON_LOADED","BANKFRAME_OPENED","BANKFRAME_CLOSED","BANK_TABS_CHANGED","BANK_TAB_SETTINGS_UPDATED",
    "PLAYERBANKSLOTS_CHANGED","BAG_CONTAINER_UPDATE","BAG_UPDATE_DELAYED","PLAYER_REGEN_DISABLED","PLAYER_REGEN_ENABLED"}) do
    pcall(events.RegisterEvent,events,event)
end
events:SetScript("OnEvent",function(_,event,value)
    if event == "ADDON_LOADED" then
        if U.readable(value) and value == addonName then initialize() end
        return
    end
    initialize()
    if event == "BANKFRAME_OPENED" then
        opened = true
        B.RequestRefresh()
    elseif event == "BANKFRAME_CLOSED" then
        opened = false
        invalidate("The bank closed before its pending refresh finished.")
    elseif event == "PLAYER_REGEN_DISABLED" then
        invalidate("Combat interrupted the pending bank refresh.")
    elseif event == "PLAYER_REGEN_ENABLED" then
        if opened and db.dirty then B.RequestRefresh() end
    elseif opened then
        if event == "BANK_TABS_CHANGED" or event == "BANK_TAB_SETTINGS_UPDATED" then
            if not U.readable(value) or value ~= characterType() then return end
        end
        invalidate("Bank contents changed during capture.")
        db.dirty = true
        B.RequestRefresh()
    end
end)

ns.RegisterCollector("bank","Character bank (last observed)",function(section,ctx)
    initialize()
    if ctx then ctx.bankPending = pending end
    local snapshot = db.snapshot
    R.note(section,"Only this character's personal bank is cached. Open the bank to update it; account/warband banks, guild banks and other characters are outside this section.")
    if not snapshot then
        R.field(section,"Bank contents",nil,"no valid bank snapshot yet")
        R.note(section,"Visit a banker, open your character bank and leave it open briefly before exporting. A bank that has not been observed is not an empty bank.","partial")
        if db.warning then R.note(section,db.warning,"partial") end
        return
    end
    R.field(section,"Source", "Saved observation; not a live remote bank query")
    R.field(section,"Last observed (UTC)", snapshot.timestamp)
    local now = U.number(U.one(GetServerTime))
    if now and now >= snapshot.observed then R.field(section,"Observation age",U.duration(now-snapshot.observed)) end
    if not ctx or ctx.mode == "full" then R.field(section,"Observed client",snapshot.client) end
    if pending or db.dirty or db.warning then R.note(section,db.warning or "Bank contents changed after this snapshot. Open the bank and refresh to update it.","partial") end
    R.note(section,"Item quantities, variants, stats and tooltip text below were recorded at the observation time. They may have changed since then; do not treat these cached items as carried inventory.")
    local rows = {}
    for _, tab in ipairs(snapshot.tabs) do rows[#rows+1] = {tab.name,tab.id,tab.slots,tab.free,#tab.items} end
    R.table(section,{"Bank container","Container ID","Slots","Free at observation","Occupied"},rows)
    for _,tab in ipairs(snapshot.tabs) do
        if tab.bag then
            local bag=tab.bag
            local label="Equipped bank bag (container "..tab.id..", socket "..bag.slot..")"
            if bag.state=="empty" then R.field(section,label,"No bag equipped at observation")
            elseif bag.state=="present" then
                R.field(section,label,bag.name or bag.link)
                if ctx and ctx.mode=="full" then R.field(section,"Bank bag variant",bag.link:match("|H(item:[^|]+)|h") or bag.link) end
            else R.field(section,label,nil,bag.warning or "not reported") end
        end
    end
    for _, tab in ipairs(snapshot.tabs) do
        for _, entry in ipairs(tab.items) do
            R.heading(section,U.text(entry.name or entry.id) .. " (item " .. entry.id .. "; bank " .. tab.id .. ":" .. entry.slot .. ")")
            R.field(section,"Count at observation",entry.count)
            if ns.Items and type(ns.Items.AppendStoredItem) == "function" then ns.Items.AppendStoredItem(section,entry.detail,ctx or {})
            else R.note(section,"Stored item detail renderer is unavailable.","partial") end
        end
    end
    section.count = snapshot.count
    if snapshot.partial then R.note(section,"Bank slot identities and quantities were observed, but some item details were unavailable at capture time.","partial") end
    if snapshot.count == 0 and section.status == "complete" then section.status = "empty" end
end)
