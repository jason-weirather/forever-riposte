-- Compact presentation must not weaken full item identity or hide unique effects.
local ns = ...
local W = TestWoW
local assertions = 0
local function check(value, message) assertions=assertions+1; assert(value, message) end
local function contains(text, needle) return text:find(needle, 1, true) ~= nil end
local function occurrences(text, needle)
    local count, pos = 0, 1
    while true do
        local first, last = text:find(needle, pos, true)
        if not first then return count end
        count, pos = count + 1, last + 1
    end
end
local inventory, bags, byLink = {}, {}, {}
local function fixture(id, name, options)
    options = options or {}
    local row = {
        id=id, name=name, link="|cffffffff|Hitem:"..id..":"..(options.variant or "0:0:0").."|h["..name.."]|h|r",
        count=options.count or 1, bound=options.bound == true, locked=false,
        quality=options.quality or 1, setID=options.setID,
        stats=options.stats or {}, tooltip=options.tooltip or {name}, spell=options.spell,
    }
    byLink[row.link] = row
    return row
end
local function report(id, mode, requestSpell, requestItem)
    local section = W.section(ns, id, {mode=mode,requestSpell=requestSpell,requestItem=requestItem})
    return W.markdown(ns, section), section
end
ITEM_MOD_INTELLECT_SHORT, RESISTANCE0_NAME, ITEM_MOD_DAMAGE_PER_SECOND_SHORT = "Intellect", "Armor", "Damage per second"
C_Item = {
    GetItemInfo = function(link)
        local item = assert(byLink[link], "Fixture item must be queried by its exact link")
        return item.name, item.link, item.quality, 20, 15, "Armor", "Cloth", 20,
            "INVTYPE_HEAD", 1, 123, 4, 1, 0, 0, item.setID, false, ""
    end,
    GetDetailedItemLevelInfo = function() return 20 end,
    GetItemStats = function(link) return byLink[link].stats end,
    GetItemSpell = function(link)
        local item = byLink[link]
        if item.spell then return "Fixture use", item.spell end
    end,
}
C_Spell = {GetSpellDescription=function() return nil end}
ItemLocation = nil
GetInventorySlotInfo = function() return nil end
GetInventoryItemID = function(_,slot) return inventory[slot] and inventory[slot].id end
GetInventoryItemLink = function(_,slot) return inventory[slot] and inventory[slot].link end
GetInventoryItemCount = function() return 1 end
GetInventoryItemDurability = function() return nil end
C_Container = {
    GetContainerNumSlots = function(bag) return bag==0 and #bags or 0 end,
    GetBagName = function(bag) return bag==0 and "Backpack" or "Bag" end,
    GetContainerNumFreeSlots = function() return 0 end,
    GetContainerItemInfo = function(bag,slot)
        local item = bag==0 and bags[slot]
        if item then return {itemID=item.id,itemName=item.name,hyperlink=item.link,
            stackCount=item.count,isBound=item.bound,isLocked=item.locked} end
    end,
    GetContainerItemDurability = function() return nil end,
}
local function tooltip(item)
    local lines = {}
    for _, text in ipairs(item.tooltip) do lines[#lines+1] = type(text)=="table" and text or {leftText=text} end
    return {lines=lines}
end
C_TooltipInfo = {
    GetBagItem = function(_,slot) return tooltip(bags[slot]) end,
    GetInventoryItem = function(_,slot) return tooltip(inventory[slot]) end,
}

local hat = fixture(100,"Fixture Hat",{stats={ITEM_MOD_INTELLECT_SHORT=7,RESISTANCE0_NAME=25,ITEM_MOD_DAMAGE_PER_SECOND_SHORT=17.500000953674},
    tooltip={"Fixture Hat","25 Armor","+7 Intellect","+7 Intellect while it rains","Equip: Preserves a conditional effect."}})
bags = {hat}
local full = report("bags","full")
local short = report("bags","compact")
check(contains(full,"item:100:0:0:0"),"Full view retains raw variant")
check(not contains(short,"item:100:0:0:0"),"Compact view removes raw variant metadata")
check(contains(short,"| Intellect | 7 |") and contains(short,"| Armor | 25 |"),"Compact retains structured stats")
check(contains(short,"\n25 Armor\n"),"Untyped armor line remains because text equality cannot establish its role")
check(contains(short,"\n\\+7 Intellect\n"),"Untyped stat line remains because an adjacent line may condition it")
check(contains(short,"+7 Intellect while it rains") and contains(short,"Preserves a conditional effect"),"Conditional or additional text is never deleted")
check(contains(full,"| Damage per second | 17.5 |") and not contains(full,"17.500000953674"),"Displayed DPS has useful decimal precision")
check(#short < #full,"Compact item fixture is smaller than full view")

local conditional=fixture(110,"Conditional Hat",{stats={ITEM_MOD_INTELLECT_SHORT=7},tooltip={
    {type=22,leftText="Conditional Hat"},
    {type=44,leftText="Use: Temporarily grants:\n+7 Intellect\nfor 20 seconds."},
    {type=19,leftText="Nested condition:\n+7 Intellect\nwhile resting."},
    {leftText="While near an ally:"}, {leftText="+7 Intellect"}, {leftText="for 10 seconds."},
    {type=44,leftText="Use: Creates:\nConditional Hat\nfor 1 minute."},
}})
bags={conditional}
short=report("bags","compact")
check(contains(short,"Temporarily grants:\n\\+7 Intellect\nfor 20 seconds."),"Multiline Use effect preserves a magnitude that equals an item stat")
check(contains(short,"Nested condition:\n\\+7 Intellect\nwhile resting."),"Nested effect retains matching stat text")
check(contains(short,"While near an ally:\n\\+7 Intellect\nfor 10 seconds."),"Separate untyped entries retain their conditional context and magnitude")
check(contains(short,"Creates:\nConditional Hat\nfor 1 minute."),"A matching item name inside an effect is not stripped")
check(occurrences(short,"\nConditional Hat\n")==1,"Only the authoritative leading ItemName entry is omitted")
conditional.tooltip[1]={type=44,leftText="Conditional Hat"}
short=report("bags","compact")
check(occurrences(short,"\nConditional Hat\n")==2,"A leading name-like effect is retained unless its type is ItemName")

bags={hat}
local infoFn=C_Item.GetItemInfo
local itemLoads={}
C_Item.GetItemInfo=function() return nil end
short=report("bags","compact",nil,function(id) itemLoads[#itemLoads+1]=id end)
check(#itemLoads==1 and itemLoads[1]==100,"Successful unrestricted item cache miss requests its observed item ID")
C_Item.GetItemInfo=function() return {__secret=true} end
itemLoads={}
short=report("bags","compact",nil,function(id) itemLoads[#itemLoads+1]=id end)
check(#itemLoads==0 and contains(short,"Some item properties are unavailable"),"Denied item names never trigger a cache-loading retry")
C_Item.GetItemInfo=function() error("fixture denied or failed item lookup") end
itemLoads={}
short=report("bags","compact",nil,function(id) itemLoads[#itemLoads+1]=id end)
check(#itemLoads==0 and contains(short,"API call failed"),"Failed item lookup never triggers a cache-loading retry")
C_Item.GetItemInfo=nil
itemLoads={}
short=report("bags","compact",nil,function(id) itemLoads[#itemLoads+1]=id end)
check(#itemLoads==0,"An unsupported item API never triggers a cache-loading retry")
C_Item.GetItemInfo=infoFn

local potionA=fixture(200,"Fixture Potion",{count=20})
local potionB=fixture(200,"Fixture Potion",{count=19})
bags={potionA,potionB}
short=report("bags","compact")
check(contains(short,"Item groups: 1") and contains(short,"Count: 39"),"Complete equivalent stacks still merge")
check(contains(short,"0:1 x20, 0:2 x19"),"Grouping preserves every original slot and quantity")
potionB.bound=true
short=report("bags","compact")
check(contains(short,"Item groups: 2") and contains(short,"| Fixture Potion | 200 | 39 | 0 | 2 |"),"Separate binding groups have an independent quantity total")
check(contains(short,"group 1 of 2") and contains(short,"group 2 of 2"),"Compact identity keeps distinct groups visible")
potionB.bound=false
potionB.locked=nil
short=report("bags","compact")
check(contains(short,"Item groups: 2") and contains(short,"Container locked (client flag): Unavailable"),"Incomplete records never merge or hide their gap")
potionB.locked=false
potionB.count=nil
short=report("bags","compact")
check(contains(short,"| Fixture Potion | 200 | 20 | 1 | 2 |"),"Unknown counts stay separate from the known quantity subtotal")
potionB.count=-1
short=report("bags","compact")
check(contains(short,"positive whole number") and contains(short,"| Fixture Potion | 200 | 20 | 1 | 2 |"),"Invalid counts are not added or merged")
potionB.count=19

local statsFn=C_Item.GetItemStats
local statCall=0
C_Item.GetItemStats=function() statCall=statCall+1; return {ITEM_MOD_DAMAGE_PER_SECOND_SHORT=statCall==1 and 17.50011 or 17.50012} end
short=report("bags","compact")
check(contains(short,"Item groups: 2"),"Different exact stats remain separate even when display rounds identically")
statCall=0
C_Item.GetItemStats=function() statCall=statCall+1; return {ITEM_MOD_DAMAGE_PER_SECOND_SHORT=statCall==1 and 17.50000000000001 or 17.50000000000002} end
short=report("bags","compact")
check(contains(short,"Item groups: 2"),"Numeric signature retains precision beyond Lua tostring's default digits")
C_Item.GetItemStats=statsFn
local other=fixture(200,"Fixture Potion",{count=19,variant="0:0:Player-fixture-another"})
bags={potionA,other}
short=report("bags","compact")
check(contains(short,"Item groups: 2") and not contains(short,"Player-fixture-another"),"Hidden variant differences still prevent merging")
local originalInfo=C_Container.GetContainerItemInfo
C_Container.GetContainerItemInfo=function(bag,slot)
    local info=originalInfo(bag,slot)
    if info then info.hyperlink={__secret=true} end
    return info
end
short=report("bags","compact")
check(contains(short,"Item string / variant: Unavailable") and contains(short,"Item groups: 2"),"Denied variants remain explicit in compact and cannot merge")
C_Container.GetContainerItemInfo=originalInfo

local dynamiteA=fixture(300,"Fixture Dynamite",{count=20,spell=400})
local dynamiteB=fixture(300,"Fixture Dynamite",{count=19,spell=400})
bags={dynamiteA,dynamiteB}
local loads={}
short=report("bags","compact",function(id) loads[#loads+1]=id end)
check(contains(short,"Item groups: 2") and contains(short,"| Fixture Dynamite | 300 | 39 | 0 | 2 |"),"Incomplete effect records keep details separate while reporting total")
check(#loads==2 and loads[1]==400 and loads[2]==400,"Missing descriptions request only the observed public spell ID (Core deduplicates requests)")
C_Spell.GetSpellDescription=function() return {__secret=true} end
loads={}
short=report("bags","compact",function(id) loads[#loads+1]=id end)
check(#loads==0 and contains(short,"Unavailable (restricted by client)"),"Denied descriptions are not retried through another route")
C_Spell.GetSpellDescription=function() error("fixture failure") end
loads={}
short=report("bags","compact",function(id) loads[#loads+1]=id end)
check(#loads==0 and contains(short,"API call failed"),"Failed description queries do not request a fallback")
C_Spell.GetSpellDescription=function() return nil end

local shared="Fixture Regalia (2/3)\n  Fixture Robe\n  Fixture Belt\n  Fixture Gloves\n  The client supplies this exact inventory list."
local bonus="Set: A fixture bonus with a conditional duration and an explicitly preserved amount of 27.\n(3) Set: A second inactive-looking bonus; activation is not guessed."
local robe=fixture(501,"Fixture Robe",{setID=12,tooltip={"Fixture Robe","Unique robe effect."," ",shared," ",bonus," ","Durability 12 / 20"}})
local belt=fixture(502,"Fixture Belt",{setID=12,tooltip={"Fixture Belt","Unique belt effect."," ",shared," ",bonus," ","Durability 5 / 10"}})
inventory={[5]=robe,[6]=belt}
full=report("equipment","full")
short=report("equipment","compact")
check(occurrences(full,"Fixture Regalia (2/3)")==2,"Full view retains both literal set descriptions")
check(occurrences(short,"Fixture Regalia (2/3)")==1,"Exact repeated set paragraph shown once in compact")
check(occurrences(short,"Set: A fixture bonus")==1,"Exact repeated bonus paragraph shown once")
check(occurrences(short,"See Item set 12, shared text 1 below.")==2,"Each equipment record references its shared text")
check(contains(short,"Unique robe effect") and contains(short,"Unique belt effect") and contains(short,"Durability 5 / 10"),"Unique item and condition text stays attached to its item")
check(contains(short,"| Neck | Empty slot |"),"Compact equipment overview keeps empty slots explicit")
belt.tooltip[6]=bonus.." Changed for this item."
short=report("equipment","compact")
check(occurrences(short,"Set: A fixture bonus")==2 and contains(short,"Changed for this item"),"Nearly identical bonus blocks are not collapsed")
belt.tooltip[6]=bonus
belt.setID=13
short=report("equipment","compact")
check(occurrences(short,"Fixture Regalia (2/3)")==2,"Identical words with different API set IDs are not linked")
robe.setID,belt.setID=nil,nil
short=report("equipment","compact")
check(occurrences(short,"Fixture Regalia (2/3)")==2,"Unknown set identity is never guessed from a name")

local poor=fixture(700,"Poor Special Token",{quality=0,tooltip={"Poor Special Token","Use: A unique effect must survive even on poor-quality items."}})
bags={poor}
short=report("bags","compact")
check(contains(short,"unique effect must survive"),"Poor quality does not authorize discarding effect text")
check(W.mutations==0,"Item presentation never invokes gameplay mutation APIs")
print("items: "..assertions.." assertions passed")
