-- Run with Lua 5.4 from the repository root. No engine or player files.
package.loaded.NativeEquipment=dofile("src/NativeEquipment.lua")
local Home=dofile("src/NativeHome.lua")
function FName(s) return s end
do
    local token=string.rep("b",32)
    local cur,cards=Home.parseCards(token.." 1,3,8,0 210!",token)
    assert(cur==1 and cards[2]==8 and cards.gear[1]==2 and cards.gear[2]==1)
    assert(not pcall(Home.parseCards,token.." 1,3,8,0 210!",string.rep("a",32)))
    local _,pair=Home.parseCards(token.." 1,3,8,0 340!",token)
    assert(pair.gear[1]==3 and pair.gear[2]==4)
    for _,line in ipairs({"1,1,1,0 012!","1,1,1,0 510!","2,1,0,1 000!","1,1,2,3 00!","1,1,-1,2 011!"}) do
        assert(not pcall(Home.parseCards,token.." "..line,token))
    end
end
local function obj()
    local o={}
    function o:IsValid() return true end
    function o:GetAddress() return self end
    return o
end
local controller,me,peer,gun,bag,inventory,gi=obj(),obj(),obj(),obj(),obj(),obj(),obj()
local keys,authority,blocked,secondary={},true,false,false
controller.Pawn=me
controller.ItemStorage=bag
function controller:IsInputKeyDown(key) return keys[key.KeyName]==true end
function controller:IsMoveInputIgnored() return false end
function controller:IsLookInputIgnored() return false end
function me:GetController() return controller end
function me:IsLocallyControlled() return true end
function peer:IsLocallyControlled() return false end
function me:HasAuthority() return authority end
function me:GetHealth() return 85 end
function peer:GetHealth() return 87 end
function me:GetWeapon() return gun end
function me:GetInventoryComponent() return inventory end
function gun:IsIdle() return true end
function gun:IsEquipped() return true end
function gun:GetOwner() return me end
function gun:GetClass() return self end
function gun:GetFName() return self end
function gun:ToString() return "BP_HandCannon_Medium_C" end
function inventory:GetItemStorage() return bag end
function bag:GetOuter() return controller end
function bag:GetEquippedItemSlotID(_,slot) return slot==0 and 2 or (secondary and 5 or -1) end
function bag:GetItemInstance(id) if id==2 then return gun end end
local gs=obj()
function gs:IsGamePaused() return blocked end
function gs:GetGameInstance() return gi end
function gi:IsGlobalInputEnabled() return true end
function gi:IsLoadingScreenShown() return false end
local state={portal=0}
local host,text,own=Home.new(true,function() end,1,{1,0,0},true)
local guest,invite,partner=Home.new(false,function() end,1,{1,-1,3},true)
local function tick(h,status)
    authority=h
    return (h and host or guest)(controller,peer,gs,state,status or "Idle",false)
end
assert(tick(true)==1 and tick(false)==1)
assert(text("Idle",1):find("F5") and invite("Offer",1):find("F7 JOIN"))
keys.F4=true
tick(false,"Offer")
tick(false,"Offer")
assert(own()==1 and partner()==3 and invite("Offer",1):find("LV 3"))
tick(true)
assert(own()==2 and text("Idle",1):find("NEW FORSAKEN"))
keys.F4=false
tick(true)
keys.F4=true
tick(true,"Offer")
assert(own()==2)
keys.F5=true
assert(tick(false)==1 and tick(true)==2 and tick(true)==2 and tick(false)==2)
keys.F5=false
tick(true)
keys.F5=true
assert(tick(true,"Offer")==2 and tick(true)==2)
keys.F5=false
tick(true)
blocked=true
keys.F5=true
assert(tick(true)==0)
blocked=false
assert(tick(true)==2)
secondary=true
assert(tick(true)==0 and tick(false)==0)
secondary=false
state.portal=8
assert(tick(false)==0 and not invite("Offer",0))
print("PASS shared map, host-only switch, locked choices, menu input and unsupported weapon")

local visible,enabled,allowed=true,true,true
local widget=obj()
local choice=6
local entries={2,4,6}
function entries:ForEach(fn)
    for i,id in ipairs(self) do fn(i,{get=function() return id end}) end
end
widget.CachedLevelsOrder=entries
function widget:GetFullName() return "WBP_LevelSelect_C /Engine/Transient.test" end
function widget:IsVisible() return visible end
function widget:GetIsEnabled() return enabled end
function widget:GetCurrentLevel(out) out.Output=choice end
function widget:CanTravelToLevel(id,out) assert(id==choice) out.CanTravelTo=allowed end
local menus={widget}
function FindAllOf(name) assert(name=="WBP_LevelSelect_C") return menus end
assert(Home.page()==4)
choice=4 assert(Home.page()==1)
choice=2 assert(Home.page()==2)
choice=5 assert(Home.page()==0)
choice=6
allowed=false assert(Home.page()==0)
allowed="yes" assert(Home.page()==0)
allowed=true
entries[3]=4 assert(Home.page()==0)
entries[3]=6 entries[4]=6 assert(Home.page()==0)
entries[4]=nil
menus[2]=widget assert(Home.page()==0)
menus[2]=nil
visible=false assert(Home.page()==nil)
visible=true
enabled=false assert(Home.page()==nil)
enabled=true
print("PASS known and locked pages, duplicates, missing maps, ambiguous and closed selectors")
-- A native travel request has to agree with the local permitted page.
-- A different player, a closed selector or a lost hold cannot authorize a save.
local game=obj()
local waits={}
function waits:ForEach(fn)
    for i,obj in ipairs(self) do fn(i,{get=function() return obj end}) end
end
game.CurrentLevelTag={TagName={ToString=function() return "Level.Base" end}}
local requested="None"
game.PendingLevelTag={TagName={ToString=function() return requested end}}
game.ObjectsNotReadyForLevelChange=waits
function game:IsLevelTagUpdatePending() return requested~="None" end
function game:NotifyWaitWithLevelTransition(pc)
    assert(pc==controller and #waits==1)
    waits[2]=pc
end
function FindAllOf(name)
    if name=="DimensionGameLoopSubsystem" then return {game} end
    assert(name=="WBP_LevelSelect_C")
    return menus
end
local selectMap,show,slot,pass=Home.new(true,function() end,1,{1,0,0},false)
local function sample(t,active)
    authority=true
    controller.bShowMouseCursor=active
    return selectMap(controller,peer,gs,state,"Idle",false,t)
end
keys.F5=false
assert(sample(1,false)==0)
keys.F5=true
assert(sample(2,false)==0 and state.portal==0)
assert(sample(3,true)==0 and state.portal==0)
visible=false
assert(sample(4,false)==0 and state.portal==0)
waits[1]=obj()
requested="Level.Prologue"
assert(sample(13,false)==0 and not pass()) -- stale
requested="None"
visible=true
allowed=false
assert(sample(14,true)==0)
requested="Level.Prologue"
assert(sample(15,false)==0 and not pass())
allowed=true
requested="None"
assert(sample(16,true)==0)
requested="Level.Tower"
assert(sample(16.2,false)==0 and not pass())
requested="Level.Prologue"
waits[1]=nil
assert(sample(16.4,false)==0 and not pass())
waits[1]=obj()
assert(sample(16.6,false)==4 and state.portal==4 and pass().site==4)
keys.F4=true
assert(sample(16.8,true)==4 and slot()==1 and not show("Offer",4):find("F7"))
waits[2]=nil
assert(not pcall(sample,17,false))
requested="None"
keys.F4=false
selectMap,show=Home.new(true,function() end,1,{1,0,0},false)
print("PASS no travel on browsing, Back, stale, locked or different map, verified native request and lost hold")

local global,restored=false,0
function gi:IsGameplayEnabled() return true end
function gi:IsGlobalInputEnabled() return global end
function controller:SetInputModeGameOnly() restored=restored+1 end
controller.bShowMouseCursor=false
visible=true
assert(sample(46,false)==0)
visible=false
controller.bShowMouseCursor=true
global=true
assert(sample(46.4,true)==0 and controller.bShowMouseCursor)
blocked=true
assert(sample(47,true)==0 and restored==0) -- real pause
blocked=false
assert(sample(47.5,true)==0 and restored==0)
assert(sample(48.1,true)==0 and restored==1 and not controller.bShowMouseCursor)
assert(sample(48.5,false)==0)
controller.bShowMouseCursor=true
assert(sample(49,true)==0 and sample(51,true)==0 and restored==1)
print("PASS selector cursor release waits for play and never takes control from a pause or unrelated menu")

-- A player can see the preview before the portal opens. Let it go
-- away during play, then show the changed slot on a fresh press.
global=true
controller.bShowMouseCursor=false
keys.F4=false
state.portal=0
for _,isHost in ipairs({true,false}) do
    local choose,hint,selected=Home.new(isHost,function() end,1,{1,0,3,gear={2,0,1}},false)
    authority=isHost
    local function step(now) return choose(controller,peer,gs,state,"Idle",false,now) end
    assert(step(1)==0 and hint("Idle",0):find("CHARACTER 1") and hint("Idle",0):find("HEAVY"))
    assert(step(12)==0 and not hint("Idle",0))
    keys.F4=true
    assert(step(13)==0 and selected()==2 and hint("Idle",0):find("NEW FORSAKEN"))
    assert(step(14)==0 and selected()==2)
    keys.F4=false
    assert(step(20)==0 and not hint("Idle",0))
    secondary=true
    assert(step(21)==0 and not hint("Idle",0))
    assert(step(24)==0 and hint("Idle",0):find("CHECK WEAPONS"))
    blocked=true
    assert(step(25)==0 and not hint("Idle",0))
    blocked,secondary=false,false
    assert(step(26)==0 and not hint("Idle",0))
end
print("PASS timed character hints on both screens without a persistent banner")

function FindAllOf(name) assert(name=="BP_NavigationChart_Tower_C") return {} end
-- The server has an independent inventory for the remote controller.
local chartData=obj()
function StaticFindObject(name)
    assert(name=="/Game/Gameplay/Inventory/Data/AdventureItemsData.AdventureItemsData")
    return chartData
end
local function character(server,localPlayer,count)
    local pc,body,storage,inv=obj(),obj(),obj(),obj()
    pc.Pawn=body
    pc.ItemStorage=storage
    storage.count=count
    storage.grants=0
    function body:GetInventoryComponent() return inv end
    function body:GetController() return pc end
    function body:IsLocallyControlled() return localPlayer end
    function body:HasAuthority() return server end
    function storage:GetOuter() return pc end
    function inv:GetItemStorage() return storage end
    function storage:HasItem(h,n)
        assert(h.DataTable==chartData and h.RowName=="NavigationChart.Tower")
        n.OutItemCount=self.count
    end
    function storage:AddItemToStorage(item)
        assert(item.ItemCount==1 and item.ItemDataHandle.RowName=="NavigationChart.Tower" and self.count==0)
        self.grants=self.grants+1
        if not self.refuse then self.count=1 end
    end
    return pc,storage
end
for _,who in ipairs({"host","guest","both","already","stale","failed"}) do
    local a,x=character(true,true,who=="already" and 1 or 0)
    local b,y=character(true,false,0)
    local c,z=character(false,true,0)
    local d=character(false,false,0)
    local check=Home.chart(true,function() end)
    local receive=Home.chart(false,function() end)
    local offer,reply={story=0},{story=0}
    local function tick(t)
        check(a,b.Pawn,offer,reply,t)
        receive(c,d.Pawn,reply,offer,t)
    end
    tick(1)
    if who=="host" or who=="both" or who=="failed" then x.count=1 end
    if who=="guest" or who=="both" then y.count=1 z.count=1 end
    if who=="stale" then reply.story=1 end
    if who=="failed" then y.refuse=true end
    for i=2,9 do tick(i) end
    if who=="already" or who=="stale" or who=="failed" then
        assert(offer.story==0 and z.count==0)
        assert(y.grants==(who=="failed" and 1 or 0))
    else
        assert(x.count==1 and y.count==1 and z.count==1)
        assert(offer.story==1 and reply.story==1)
        assert(x.grants+y.grants==(who=="both" and 0 or 1))
        assert(z.grants==(who=="host" and 1 or 0))
    end
end
print("PASS verified chart pickup in either bag, simultaneous pickup, old inventory, false acknowledgement and failed grant")

-- A guest request must coincide with a unique valid chart and the
-- authoritative partner's position. Do not grant on a stale packet.
for _,test in ipairs({"local","distant","disabled","duplicate","wrong","denied","held","stale","unowned"}) do
    local a,x=character(true,true,0)
    local b,y=character(true,false,0)
    local c,z=character(false,true,0)
    local d=character(false,false,0)
    local actor,part=obj(),obj()
    local press=test=="held"
    function c:IsInputKeyDown() return press end
    function c:IsLookInputIgnored() return false end
    function c:IsMoveInputIgnored() return false end
    actor.InteractionComponent=part
    part.bInteractionInputEnabled=true
    part.CollidingController=test=="wrong" and a or b
    function part:IsAnyInteractionInProgress() return false end
    function part:GetCurrentActiveInput() return 0 end
    function part:CanStartAnyInteractionForController(who,id) return who==b and id==0 and test~="denied" end
    function actor:SetActorHiddenInGame(v) self.bHidden=v end
    part.bInteractionVisible,part.bInteractionEnabled=true,test~="disabled"
    function part:GetOwner() return actor end
    function actor:HasAuthority() return test~="unowned" end
    function actor:GetFullName() return "BP_NavigationChart_Tower_C /Game/Maps/Base/Test" end
    function actor:K2_GetActorLocation() return {X=10,Y=0,Z=0} end
    function b.Pawn:K2_GetActorLocation() return {X=test=="distant" and 350 or 135,Y=0,Z=100} end
    function FindAllOf(name)
        assert(name=="BP_NavigationChart_Tower_C")
        return test=="duplicate" and {actor,actor} or {actor}
    end
    local server=Home.chart(true,function() end)
    local guest=Home.chart(false,function() end,gs)
    local offer,reply={story=0},{story=0,collect=test=="stale" and 1 or 0}
    blocked=false
    global=true
    server(a,b.Pawn,offer,reply,1)
    guest(c,d.Pawn,reply,offer,1)
    press=true
    for t=2,7 do
        guest(c,d.Pawn,reply,offer,t)
        server(a,b.Pawn,offer,reply,t)
    end
    local expect=test=="local" and 1 or 0
    assert((offer.story==1)==(expect==1) and reply.story==expect and x.grants==expect and y.grants==expect and z.grants==expect,test)
end
print("PASS guest interaction, proximity, duplicate, disabled, stale, wrong player, held input and permission rejection")

-- A guest requests only a specific, permitted note. Both bags and
-- the guest's own copy must verify before the host shows success.
do
    local a,x=character(true,true,0)
    local b,y=character(true,false,0)
    local c,z=character(false,true,0)
    local d=character(false,false,0)
    local actor,part,tableRef=obj(),obj(),obj()
    local can,press=false,false
    function tableRef:GetFullName() return "DataTable /Game/Gameplay/Inventory/Data/NotesItemsData.NotesItemsData" end
    function StaticFindObject(path) assert(path=="/Game/Gameplay/Inventory/Data/NotesItemsData.NotesItemsData") return tableRef end
    function FindAllOf(name) assert(name=="BP_ItemPickup_C") return {actor} end
    actor.PickupItemHandle={DataTable=tableRef,RowName={ToString=function() return "Hermitory.ShootingRangeNote" end}}
    actor.InteractionComponent=part
    part.CollidingController=b
    part.bInteractionVisible,part.bInteractionEnabled,part.bInteractionInputEnabled=true,true,true
    function actor:GetFullName() return "BP_Note_Child_Page_New_C /Game/Maps/Base/T" end
    function actor:HasAuthority() return true end
    function part:GetOwner() return actor end
    function part:IsAnyInteractionInProgress() return false end
    function part:GetCurrentActiveInput() return 0 end
    function part:CanStartAnyInteractionForController(who,k) return who==b and can and k==0 end
    function actor:SetActorHiddenInGame(v) assert(v) end
    for _,v in ipairs({actor,a.Pawn,b.Pawn,c.Pawn,d.Pawn}) do
        function v:K2_GetActorLocation() return {X=10,Y=0,Z=30} end
        function v:GetHealth() return 85 end
    end
    function c:IsInputKeyDown() return press end
    function c:IsMoveInputIgnored() return false end
    function c:IsLookInputIgnored() return false end
    for _,v in ipairs({x,y,z}) do
        function v:AddItemToStorage(item)
            assert(item.ItemDataHandle~=actor.PickupItemHandle and item.ItemDataHandle.RowName=="Hermitory.ShootingRangeNote" and item.ItemCount==1 and self.count==0)
            self.count=1
            self.grants=self.grants+1
        end
        function v:HasItem(h,out) assert(h.DataTable==tableRef) out.OutItemCount=self.count end
    end
    local server,guest=Home.pickups(true,gs,function() end),Home.pickups(false,gs,function() end)
    local send,reply={story=1,collect=0},{story=1,collect=0}
    local function step(t)
        local mine=server(a,b.Pawn,send,reply,t)
        local theirs=guest(c,d.Pawn,reply,send,t)
        assert(send.story%4==1 and reply.story%4==1 and send.story<=2047)
        return mine,theirs
    end
    assert(not step(1))
    can=true
    local _,prompt=step(2)
    assert(prompt:find("TAKE SHOOTING RANGE NOTE"))
    press=true
    step(3)
    local stale=reply.collect
    assert(stale>1)
    can=false
    step(4)
    assert(x.count==0 and y.count==0 and z.count==0)
    press,can=false,true
    step(5)
    reply.collect=stale
    step(6)
    assert(x.count==0 and y.count==0 and z.count==0)
    press=true
    step(7)
    step(8)
    step(9)
    assert(x.grants==1 and y.grants==1 and z.grants==1)
    local one,two=step(10)
    assert(one:find("NOTE SHARED") and two:find("NOTE SHARED"))
    assert(not step(19))
    assert(x.grants==1 and y.grants==1 and z.grants==1)
end
print("PASS note permissions, replay, separate verified copies and guest confirmation")
