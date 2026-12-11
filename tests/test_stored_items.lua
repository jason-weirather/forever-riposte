-- Bank details are recorded at the visit and rendered without fresh item APIs.
local ns = ...
local W, R = TestWoW, ns.Report
local assertions = 0
local function check(value, message) assertions=assertions+1; assert(value,message) end
local function contains(value, needle) return value:find(needle,1,true) ~= nil end
local link = "|cff1eff00|Hitem:901:17:0:0:0:77:0:0:0:0:0:2:123:456|h[Stored Fixture]|h|r"
local info = {itemID=901,itemName="Stored Fixture",hyperlink=link,stackCount=7,isBound=true,isLocked=false}
local reads, requests = 0, 0
ITEM_MOD_INTELLECT_SHORT = "Intellect"
C_Item = {
    GetItemInfo=function(query)
        reads=reads+1
        check(query==link,"Stored properties use the full observed variant")
        return "Stored Fixture",link,2,30,20,"Armor","Cloth",20,"INVTYPE_HEAD",1,123,4,1,1,0,9,false,""
    end,
    GetDetailedItemLevelInfo=function(query) check(query==link,"Effective level uses the observed variant"); return 30 end,
    GetItemStats=function(query) check(query==link,"Stored stats use the observed variant"); return {ITEM_MOD_INTELLECT_SHORT=9} end,
    GetItemSpell=function(query) check(query==link,"Stored spell uses the observed variant"); return "Stored Use",902 end,
}
ItemLocation = {CreateFromBagAndSlot=function(_,bag,slot) return {bagID=bag,slotIndex=slot} end}
C_Spell = {GetSpellDescriptionForItemLocation=function(id,location)
    check(id==902 and location.bagID==6 and location.slotIndex==2,"Item-specific description uses the observed bank slot")
    return "Grants 9 Intellect for 12 seconds."
end}
C_Container = {GetContainerItemDurability=function(bag,slot)
    check(bag==6 and slot==2,"Stored durability uses the observed bank slot")
    return 12,20
end}
C_TooltipInfo = {GetBagItem=function(bag,slot)
    check(bag==6 and slot==2,"Stored tooltip uses the observed bank slot")
    return {lines={
        {type=22,leftText="Stored Fixture"},
        {type=44,leftText="Use: Temporarily grants:\n+9 Intellect\nfor 12 seconds."},
        {leftText="Only while resting."},
    }}
end}
local detail = ns.Items.CollectStoredItem({mode="full",requestItem=function() requests=requests+1 end},info,6,2)
check(reads==1 and requests==0,"Capture collects known data without unnecessary loading")
check(detail.itemMeta.variant=="item:901:17:0:0:0:77:0:0:0:0:0:2:123:456","Captured variant is preserved exactly")
check(detail.itemMeta.stats==nil and detail.itemMeta.statIdentity==nil,"Persistent records omit duplicate internal grouping data")
local tooltipBlock
for _,block in ipairs(detail.blocks) do if block.itemTooltip then tooltipBlock=block end end
check(tooltipBlock and tooltipBlock.tooltipMeta and #tooltipBlock.tooltipMeta.entries==1,"Stored tooltip keeps only the leading entry needed for compact title cleanup")
check(tooltipBlock.tooltipMeta.entries[1].type==22,"The leading authoritative name classification survives capture")
info.itemName,info.hyperlink="Changed after capture","item:999"
check(detail.itemMeta.name=="Stored Fixture" and detail.itemMeta.variant:find("item:901:",1,true)==1,"Stored record is detached from mutable container results")

local function blocked() error("A cached detail renderer attempted a live item or bank query") end
for _,object in ipairs({C_Item,C_Spell,C_Container,C_TooltipInfo,ItemLocation}) do
    for key in pairs(object) do object[key]=blocked end
end
C_Bank={CanViewBank=blocked,FetchPurchasedBankTabIDs=blocked}
GetItemInfo,GetItemStats,GetItemSpell=blocked,blocked,blocked
local function render(mode,value)
    local section=R.section("bank_fixture","Stored bank fixture")
    R.heading(section,"Stored Fixture (item 901; bank 6:2)")
    ns.Items.AppendStoredItem(section,value or detail,{mode=mode})
    return W.markdown(ns,section),section
end
local full=render("full")
local compact=render("compact")
check(contains(full,"item:901:17:0:0:0:77:0:0:0:0:0:2:123:456"),"Full cached output retains the complete variant")
check(not contains(compact,"item:901:17:0:0:0:77:0:0:0:0:0:2:123:456"),"Compact cached output hides raw variant metadata")
check(contains(full,"| Intellect | 9 |") and contains(compact,"| Intellect | 9 |"),"Both modes retain the stored stat table without recalculating it")
check(contains(compact,"Temporarily grants:\n\\+9 Intellect\nfor 12 seconds."),"Compact rendering preserves conditional effect magnitudes even when they match a stored stat")
check(contains(full,"Stored Fixture\nUse:") and not contains(compact,"Stored Fixture\nUse:"),"Only the authoritative leading tooltip title is removed in compact mode")
check(contains(compact,"Only while resting.") and contains(compact,"Grants 9 Intellect for 12 seconds."),"Tooltip conditions and associated spell description survive cached rendering")
check(contains(compact,"Durability: 12 / 20"),"Cached durability retains its observed value")
check(render("full")==full,"Compact rendering never mutates the saved full record")

-- Incomplete optional details do not pretend to be complete inventory details.
C_Item={GetItemInfo=function() return nil end,GetItemStats=function() return {} end}
C_Container={GetContainerItemDurability=function() return nil end}
C_TooltipInfo={GetBagItem=function() return {__secret=true} end}
ItemLocation=nil
local partial=ns.Items.CollectStoredItem({mode="full"},
    {itemID=903,itemName="Uncached Fixture",hyperlink="item:903",stackCount=1,isBound=false,isLocked=false},6,3)
check(partial.status=="partial","Missing item properties or denied tooltip leave stored details partial")
local partialText,partialSection=render("compact",partial)
check(partialSection.status=="partial" and contains(partialText,"pending, restricted, or unavailable"),"Offline rendering propagates the saved detail gap")
check(not contains(partialText,"__secret"),"Restricted implementation values are never serialized")
check(W.mutations==0,"Stored capture and rendering perform no gameplay mutation")
print("stored item details: "..assertions.." assertions")
