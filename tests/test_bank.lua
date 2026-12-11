-- Exercise the real bank module and item collectors against an explicitly
-- accessible bank. The fixture rejects every container read outside a visit.
local ns = ...
local W, U = TestWoW, ns.Util
local assertions = 0
local function check(value,message) assertions=assertions+1; assert(value,message) end
local function contains(text,needle) return text:find(needle,1,true) ~= nil end
local loadBank = assert(loadfile("ForeverRiposte/Bank.lua"))

local function fixture(saved)
    W.timers, W.combat = {}, false
    ForeverRiposteBankDB = saved
    local F = {open=false, access=true, now=1796493600, reads=0, itemReads=0, metadataReads=0,
        ids={7,6}, purchased=2, tabs={{ID=7,bankType=0,name="Bank bag"},{ID=6,bankType=0,name="Main bank"}},
        containers={[6]={slots=3,items={}},[7]={slots=2,items={}}}, links={}, socketChecks={}, bagPresent={}}
    local sandbox = {Util=ns.Util,Report=ns.Report,Items=ns.Items,collectors={}}
    function sandbox.RegisterCollector(id,title,collect)
        sandbox.collectors[#sandbox.collectors+1]={id=id,title=title,collect=collect}
    end
    loadBank("ForeverRiposte",sandbox)
    F.ns, F.bank, F.frame = sandbox, sandbox.Bank, W.frames[#W.frames]
    function F:event(name,value) self.frame.scripts.OnEvent(self.frame,name,value) end
    function F:start() self.open=true; self:event("BANKFRAME_OPENED") end
    function F:close() self.open=false; self:event("BANKFRAME_CLOSED") end
    function F:drain() return W.runTimers() end
    function F:refresh() self.bank.RequestRefresh(); return self:drain() end
    function F:report(mode)
        local ctx={mode=mode or "compact"}
        local section=W.section(self.ns,"bank",ctx)
        return W.markdown(self.ns,section),section,ctx
    end
    local function permitted()
        F.reads=F.reads+1
        assert(F.open and F.access==true and not W.combat,"A bank or item API was read outside permitted access")
    end
    function F:item(id,name,variant,count)
        local link="|cff1eff00|Hitem:"..id..":"..variant.."|h["..name.."]|h|r"
        local item={itemID=id,itemName=name,hyperlink=link,stackCount=count,isBound=false,isLocked=false}
        self.links[link]=item
        return item
    end
    Enum={BankType={Character=0,Account=2},BagIndex={Characterbanktab=-2,CharacterBankTab_1=6,
        CharacterBankTab_2=7,CharacterBankTab_3=8,CharacterBankTab_9=14,AccountBankTab_1=15}}
    C_Bank={
        CanViewBank=function(kind)
            check(kind==0,"Only personal-bank visibility is queried")
            return F.access
        end,
        FetchPurchasedBankTabIDs=function(kind) permitted(); F.metadataReads=F.metadataReads+1; return F.ids end,
        FetchNumPurchasedBankTabs=function(kind) permitted(); return F.purchased end,
        FetchPurchasedBankTabData=function(kind) permitted(); return F.tabs end,
        ShouldUsePlayerBagsInBank=function() permitted(); return F.bagBased~=false end,
    }
    C_Container={
        GetContainerNumSlots=function(bag)
            permitted()
            check(bag>=6 and bag<=14,"Container capacity uses returned character-bank IDs, never legacy or account IDs")
            return F.containers[bag] and F.containers[bag].slots
        end,
        GetContainerNumFreeSlots=function(bag)
            permitted()
            local container=assert(F.containers[bag])
            if container.free~=nil then return container.free end
            local occupied=0
            for slot in pairs(container.items) do if slot<=container.slots then occupied=occupied+1 end end
            return container.slots-occupied
        end,
        GetContainerItemInfo=function(bag,slot)
            permitted(); F.itemReads=F.itemReads+1
            if F.onSlot then F.onSlot(bag,slot) end
            return F.containers[bag].items[slot]
        end,
        GetContainerItemDurability=function() permitted(); return nil end,
    }
    ITEM_MOD_INTELLECT_SHORT="Intellect"
    C_Item={
        GetItemInfo=function(link)
            permitted()
            if F.missingDetails then return nil end
            local item=assert(F.links[link],"Properties must use the observed exact item variant")
            return item.itemName,link,2,30,20,"Armor","Cloth",20,"INVTYPE_HEAD",1,123,4,1,0,0,nil,false,""
        end,
        GetDetailedItemLevelInfo=function(link) permitted(); assert(F.links[link]); return 30 end,
        GetItemStats=function(link) permitted(); assert(F.links[link]); return {ITEM_MOD_INTELLECT_SHORT=9} end,
        GetItemSpell=function() permitted(); return nil end,
        DoesItemExist=function(location)
            permitted()
            F.socketChecks[#F.socketChecks+1]={bag=location.bagID,slot=location.slotIndex}
            if F.bagPresent[location.slotIndex]~=nil then return F.bagPresent[location.slotIndex] end
            local container=F.containers[location.slotIndex+5]
            return container and container.slots>0 or false
        end,
        GetItemLink=function(location)
            permitted()
            if F.bagLinkUnavailable then return nil end
            return "|cffffffff|Hitem:800"..location.slotIndex..":0:0:0|h[Observed Bank Bag]|h|r"
        end,
        RequestLoadItemDataByID=function() error("Bank snapshots must not load items after failed access") end,
    }
    ItemLocation={CreateFromBagAndSlot=function(_,bag,slot) return {bagID=bag,slotIndex=slot} end}
    C_TooltipInfo={GetBagItem=function(bag,slot)
        permitted()
        local item=F.containers[bag].items[slot]
        return {lines={{type=22,leftText=item.itemName},{type=44,leftText="Use: Grants 9 Intellect only while resting."}}}
    end}
    GetServerTime=function() return F.now end
    return F
end

local F=fixture()
local text,section=F:report()
check(section.status=="partial" and section.count==nil and contains(text,"no valid bank snapshot"),"Never-visited bank is unavailable, not empty")
check(F.reads==0 and not F.bank.RequestRefresh(),"Even CanViewBank=true cannot authorize reading without a bank-open event")
F.containers[6].items[1]=F:item(100,"Bank Helm","17:0:0:77",2)
F.containers[7].items[2]=F:item(100,"Bank Helm","18:0:0:88",5)
F:start()
local _,pendingSection,pendingContext=F:report()
check(F.bank.IsPending() and pendingContext.bankPending and pendingSection.count==nil,"Export sees pending capture and does not invent an initial cache")
F:drain()
local snapshot=F.bank.GetSnapshot()
check(snapshot and snapshot.count==2 and snapshot.slots==5 and not snapshot.partial,"Complete real-helper capture commits all personal-bank containers")
check(snapshot.tabs[1].id==6 and snapshot.tabs[2].id==7,"Purchased tab ordering does not change sorted container identity")
check(snapshot.tabs[1].items[1].count==2 and snapshot.tabs[2].items[1].count==5,"Each stack keeps its exact quantity")
check(snapshot.tabs[1].items[1].link~=snapshot.tabs[2].items[1].link,"Same item IDs retain distinct exact variants and slots")
check(ForeverRiposteBankDB.schema==1 and not ForeverRiposteBankDB.dirty and not ForeverRiposteBankDB.warning,"Only a complete verified capture clears persisted dirty state")
snapshot.tabs[1].items[1].count=999
check(F.bank.GetSnapshot().tabs[1].items[1].count==2,"The inspection accessor returns detached data")
F:close()
F.access=false
local before=F.reads
local compact,compactSection=F:report("compact")
local full,fullSection=F:report("full")
check(F.reads==before and not F.bank.RequestRefresh(),"Away exports and refresh attempts never read bank, item, tooltip, or access data")
check(compactSection.status=="complete" and fullSection.count==2,"A valid cache remains available away from the bank")
check(contains(full,"Saved observation; not a live remote bank query") and contains(full,"Last observed (UTC)"),"Cached output states source and observation time")
check(contains(full,"item:100:17:0:0:77") and contains(full,"item:100:18:0:0:88"),"Full output retains every observed variant")
check(contains(full,"Observed Bank Bag") and contains(full,"item:8002:0:0:0"),"Optional equipped bank-bag identity is separate from contained items")
check(not contains(compact,"item:100:17:0:0:77") and contains(compact,"| Intellect | 9 |"),"Compact cached output uses the same item projection without live lookups")
check(contains(compact,"only while resting") and contains(compact,"Count at observation: 5"),"Cached effects and stack quantities survive compact output")
check(F:report("full")==full,"Compact output does not mutate frozen full details")

-- A reload preserves per-character observations and warnings, with no bank reads.
local saved=U.copy(ForeverRiposteBankDB)
F=fixture(saved)
text,section=F:report("full")
check(section.count==2 and contains(text,"item:100:18:0:0:88") and F.reads==0,"Valid SavedVariables rehydrate after a fresh module load without bank access")
saved.snapshot.tabs[1].items[1].count=888
check(F.bank.GetSnapshot().tabs[1].items[1].count==2,"Reload detaches persisted tables before later rendering")

-- If a bank closes mid-refresh, pending work is cancelled and dirtiness survives.
F.containers[6].items[1]=F:item(200,"New Token","0:0:0",7)
F:start(); check(W.runOne(),"Initial capture debounce executes")
F:close(); F.access=false
before=F.reads
F:drain()
check(F.reads==before and not F.bank.IsPending(),"No delayed bank reads occur after closing")
check(F.bank.GetSnapshot().tabs[1].items[1].id==100 and ForeverRiposteBankDB.dirty,"Interrupted capture preserves the previous atomic inventory and marks it stale")
local dirtySaved=U.copy(ForeverRiposteBankDB)
F=fixture(dirtySaved)
text,section=F:report()
check(section.status=="partial" and contains(text,"bank closed before") and section.count==2,"Stale warning survives reload alongside last complete inventory")

-- Early or inconsistent metadata is never interpreted as an empty bank.
local old=U.copy(ForeverRiposteBankDB)
local function keepsOld(configure,expected)
    local candidate=fixture(U.copy(old))
    configure(candidate)
    candidate:start()
    local timers=candidate:drain()
    local current=candidate.bank.GetSnapshot()
    local output,status=candidate:report()
    check(current and current.count==2 and current.tabs[1].items[1].id==100,"Invalid/incomplete capture retains last inventory: "..expected)
    check(ForeverRiposteBankDB.dirty and status.status=="partial" and not candidate.bank.IsPending(),"Failure is persisted and bounded: "..expected)
    check(timers<30,"Incomplete capture retry count remains bounded: "..expected)
    return candidate,output
end
F=keepsOld(function(f) f.ids=nil end,"missing purchased IDs")
check(F.itemReads==0,"Missing tab metadata prevents every slot read")
keepsOld(function(f) f.ids={}; f.purchased=0; f.tabs={} end,"empty purchased IDs")
keepsOld(function(f) f.purchased=3 end,"purchased count mismatch")
F=keepsOld(function(f) f.ids={6,15}; f.tabs[1].ID=15 end,"account ID mislabeled as character tab")
check(F.itemReads==0,"Character scope is checked against public enums before inventory slot reads")
keepsOld(function(f) f.containers[6].slots=0 end,"zero base-bank capacity")
keepsOld(function(f) f.containers[6].free=2 end,"missing occupied slot despite nonempty free count")
keepsOld(function(f) f.containers[6].items[1]={itemID=100,stackCount=nil} end,"missing occupied quantity")
keepsOld(function(f) f.containers[6].items[1]={itemID=100,stackCount=0} end,"invalid zero stack")
keepsOld(function(f) f.containers[6].items[1]={itemID=100,stackCount=1,hyperlink={__secret=true}} end,"restricted variant")
F=keepsOld(function(f) f.ids={__secret=true} end,"restricted metadata")
check(F.metadataReads==1 and F.itemReads==0,"Restricted metadata is not retried or probed through slot data")

-- Stable validated emptiness is different from missing inventory data.
F=fixture(U.copy(old)); F:start(); F:drain()
text,section=F:report()
check(F.bank.GetSnapshot().count==0 and section.status=="empty" and section.count==0,"A genuinely empty observed bank can replace an old nonempty cache")
check(not ForeverRiposteBankDB.dirty,"Verified empty inventory clears obsolete stale state")

-- First-open loading is retried, but a capacity change needs a complete snapshot.
F=fixture(); F.containers[6].slots=0; F:start(); W.runOne()
check(F.bank.IsPending() and F.bank.GetSnapshot()==nil,"Unloaded first-open capacity remains pending")
F.containers[6].slots=3; F:drain()
check(F.bank.GetSnapshot() and F.bank.GetSnapshot().count==0,"A later complete response can finish the same bounded bank visit")

-- An unused purchased bank-bag slot is accepted only after its socket is checked.
F=fixture(); F.ids={8,6}; F.tabs[1].ID=8; F.containers[7]=nil; F.containers[8]={slots=0,items={}}
F:start(); F:drain()
check(F.bank.GetSnapshot() and F.bank.GetSnapshot().tabs[2].id==8,"Confirmed unused purchased bag slots do not block a complete bank")
check(#F.socketChecks>0 and F.socketChecks[1].bag==-2 and F.socketChecks[1].slot==3,"Bank-bag socket comes from public base-enum mapping, not purchased-list order")
keepsOld(function(f) f.containers[7].slots=0; f.bagPresent[2]=true end,"equipped bag with unloaded capacity")
keepsOld(function(f) f.containers[7].slots=0; f.bagBased=false end,"unconfirmed zero-capacity container")

-- Identity and quantity are verified again before publishing a snapshot.
F=fixture(U.copy(old))
local changing=F:item(300,"Changing Item","1:2:3",4)
F.containers[6].items[1]=changing
F:start(); W.runOne()
changing.stackCount=9; changing.hyperlink=F:item(300,"Changing Item","9:8:7",9).hyperlink
F:drain()
snapshot=F.bank.GetSnapshot()
check(snapshot.tabs[1].items[1].count==9 and contains(snapshot.tabs[1].items[1].link,"9:8:7"),"Mutation between capture and verification retries to a coherent quantity and variant")
check(not ForeverRiposteBankDB.dirty,"Only the stable retry becomes the new observation")

-- Change events invalidate in-flight scans, coalesce repeated work, and refresh.
F=fixture(U.copy(old)); F:start(); W.runOne()
F.containers[7].items[1]=F:item(400,"Latest Item","0:4:0",3)
for _=1,6 do F:event("PLAYERBANKSLOTS_CHANGED",1) end
F:drain()
check(F.bank.GetSnapshot().count==1 and F.bank.GetSnapshot().tabs[2].items[1].id==400,"An old capture cannot commit over a newer container-change generation")
before=F.reads
F:event("BANK_TABS_CHANGED",Enum.BankType.Account); F:drain()
check(F.reads==before,"Account-bank events do not refresh the personal cache")
F.tabs[1].name="Renamed personal tab"
F:event("BANK_TAB_SETTINGS_UPDATED",Enum.BankType.Character); F:drain()
check(F.bank.GetSnapshot().tabs[2].name=="Renamed personal tab","Bank-tab rename events update cached names")

-- Combat and loss of permission cancel all remaining live reads.
F=fixture(U.copy(old)); F:start(); W.runOne(); W.combat=true
F:event("PLAYER_REGEN_DISABLED"); before=F.reads; F:drain()
check(F.reads==before and F.bank.GetSnapshot().count==2 and ForeverRiposteBankDB.dirty,"Combat interruption keeps the old cache without further slot reads")
W.combat=false; F:event("PLAYER_REGEN_ENABLED"); F:drain()
check(F.bank.GetSnapshot().count==0,"A still-open permitted bank can refresh after combat ends")
F=fixture(U.copy(old)); F:start(); W.runOne(); F.access=false; before=F.reads; F:drain()
check(F.reads==before and F.bank.GetSnapshot().count==2 and ForeverRiposteBankDB.dirty,"Access loss stops pending bank and item reads without replacing the cache")
F=fixture(U.copy(old)); F.access={__secret=true}; F:start(); F:drain()
check(F.reads==0 and F.bank.GetSnapshot().count==2,"Restricted access state cannot authorize any bank query")

-- Inventory can be complete while optional item details have a truthful gap.
F=fixture(); F.missingDetails=true; F.containers[6].items[1]=F:item(500,"Uncached Item","0:0:0",6)
F:start(); F:drain()
text,section=F:report()
check(F.bank.GetSnapshot().count==1 and F.bank.GetSnapshot().partial,"Optional item-cache misses preserve known bank item IDs and quantities")
check(section.status=="partial" and contains(text,"some item details were unavailable") and contains(text,"Count at observation: 6"),"Partial detail status remains explicit in away-ready output")
F=fixture(); F.bagLinkUnavailable=true; F.containers[6].items[1]=F:item(501,"Known Contents","1:0:0",4)
F:start(); F:drain()
text,section=F:report()
check(F.bank.GetSnapshot().count==1 and section.status=="partial" and contains(text,"Equipped bank-bag item link"),"Optional bank-bag metadata failures do not discard fully observed contents")

-- Malformed saved values must fail at validation, before compact rendering.
local valid=U.copy(old)
local corruptions={
    function(value) value.schema=999 end,
    function(value) value.snapshot.tabs[1].items[1].detail.itemMeta=123 end,
    function(value) value.snapshot.tabs[1].items[1].detail.blocks[1]={kind="text",text="x",tooltipMeta=123,itemTooltip=true} end,
    function(value) value.snapshot.tabs[1].items[1].detail.blocks[1]={kind="text",text="x",tooltipMeta={entries={123}},itemTooltip=true} end,
    function(value) value.snapshot.tabs[1].items[1].detail.blocks[1]={kind="table",headers={"Stat"},rows={123}} end,
    function(value) value.snapshot.tabs[1].items[1].detail.blocks[1]={kind="table",headers={"Stat"},rows={{name="bad row"}}} end,
    function(value) value.snapshot.tabs[1].slots=201 end,
    function(value) value.snapshot.tabs[1].items[1].count={__secret=true} end,
    function(value) value.snapshot.tabs[2].bag.link=nil end,
    function(value) value.snapshot.tabs[2].bag={__secret=true} end,
}
for index,corrupt in ipairs(corruptions) do
    local invalid=U.copy(valid); corrupt(invalid); F=fixture(invalid)
    local ok,output,status=pcall(function() return F:report("compact") end)
    check(ok and status.count==nil and status.status=="partial" and F.bank.GetSnapshot()==nil,"Malformed saved data is rejected without render failure, case "..index)
    check(F.reads==0,"Invalid saved data never triggers an unauthorized replacement read")
end
check(W.mutations==0,"All cache flows avoid gameplay mutation")
print("bank cache: "..assertions.." assertions passed")
