-- Native two-player Hermitorium only. The local player chooses a character.
-- Only the host starts a map. No peer can supply a level name or save path.
local Home={}
local function valid(v) return v and v:IsValid() end
local function same(a,b) return valid(a) and valid(b) and a:GetAddress()==b:GetAddress() end
function Home.loadout(pc)
    local b=pc.Pawn
    local bag,inv=pc.ItemStorage,b:GetInventoryComponent()
    if not valid(bag) or not same(bag:GetOuter(),pc) or not valid(inv) or not same(bag,inv:GetItemStorage()) then return end
    local tag={TagName=FName("Type.Item.Weapon")}
    local first=bag:GetEquippedItemSlotID(tag,0)
    local nextSlot=bag:GetEquippedItemSlotID(tag,1)
    if first<0 or nextSlot==first or bag:GetEquippedItemSlotID(tag,2)~=-1 then return end
    local primary=bag:GetItemInstance(first)
    if not valid(primary) or primary:GetClass():GetFName():ToString()~="BP_HandCannon_Medium_C" then return end
    local second,id=nil,0
    if nextSlot~=-1 then
        second=bag:GetItemInstance(nextSlot)
        if not valid(second) or not same(inv:GetSecondaryWeapon(),second) then return end
        id=require("NativeEquipment").secondary[second:GetClass():GetFName():ToString()]
        if not id then return end
    end
    local gun=b:GetWeapon()
    if not same(gun,primary) and not same(gun,second) then return end
    if not gun:IsIdle() or not gun:IsEquipped() or not same(gun:GetOwner(),b) then return end
    return id
end
local function ready(pc,other,gs,host,allowCursor,travelling)
    local b=pc.Pawn
    if not valid(b) or not valid(other) or not b:IsLocallyControlled() or other:IsLocallyControlled()
        or not same(b:GetController(),pc) or b:HasAuthority()~=host or b:GetHealth()<=0 or other:GetHealth()<=0
        or gs:IsGamePaused(b) then return false end
    if not travelling and ((pc.bShowMouseCursor and not allowCursor) or pc:IsLookInputIgnored() or pc:IsMoveInputIgnored()) then return false end
    local gi=gs:GetGameInstance(b)
    if not valid(gi) or not travelling and (not gi:IsGlobalInputEnabled() or gi:IsLoadingScreenShown()) then return false end
    if Home.loadout(pc)~=nil then return true end
    local gun=b:GetWeapon()
    return false,valid(gun) and gun:IsIdle() and gun:IsEquipped()
end
local names={[1]="ISLAND OF THE DAMNED",[2]="SCARLET COAST",[4]="OUTSKIRTS"}
-- Resolve only the active, permitted page from the host's own station.
-- Menu indices stay local. Send only the same small identifiers that the
-- paired launchers can resolve to known maps.
local pages={[6]=4,[4]=1,[2]=2}
function Home.page()
    local panel
    for _,p in ipairs(FindAllOf("WBP_LevelSelect_C") or {}) do
        if valid(p) and p:IsVisible() and p:GetIsEnabled() and p:GetFullName():find(" /Engine/Transient",1,true) then
            if panel then return 0 end
            panel=p
        end
    end
    if not panel then return nil end
    local value={}
    panel:GetCurrentLevel(value)
    local id=value.Output
    local order=panel.CachedLevelsOrder
    if not pages[id] or not order or #order<1 or #order>16 then return 0 end
    local found=0
    order:ForEach(function(_,entry)
        if entry:get()==id then found=found+1 end
    end)
    if found~=1 then return 0 end
    local permission={}
    panel:CanTravelToLevel(id,permission)
    return permission.CanTravelTo==true and pages[id] or 0
end
function Home.cards(dir,token)
    local f=assert(io.open(dir.."home.cards","rb"))
    local text=f:read(96)
    f:close()
    return Home.parseCards(text,token)
end
function Home.parseCards(text,token)
    assert(text and text:sub(1,33)==token.." ","wrong character session")
    local current,a,b,c,gear=text:sub(34):match("^([123]),(%-?%d+),(%-?%d+),(%-?%d+) ([0-4][0-4][0-4])!$")
    local cards={tonumber(a),tonumber(b),tonumber(c)}
    current=tonumber(current)
    assert(current and #cards==3 and cards[current]>0,"missing active character")
    cards.gear={}
    for i,n in ipairs(cards) do
        assert(n>=-1 and n<=601,"invalid character level")
        cards.gear[i]=tonumber(gear:sub(i,i))
        assert(n>0 or cards.gear[i]==0,"gear on missing character")
    end
    return current,cards
end
-- The base uses the story field only during this visit. A native pickup
-- must appear in an authoritative, controller-owned bag before it can
-- unlock a chart for the other character. Earlier visits are not replayed.
local function chartBag(pc,pawn)
    if not valid(pc) or not valid(pawn) or not same(pc.Pawn,pawn) or not same(pawn:GetController(),pc) then return end
    local bag,inv=pc.ItemStorage,pawn:GetInventoryComponent()
    if valid(bag) and valid(inv) and same(bag,inv:GetItemStorage()) and same(bag:GetOuter(),pc) then return bag end
end
local function countChart(bag,h)
    local n={}
    bag:HasItem(h,n,0)
    local count=n.OutItemCount or n[1]
    if count==0 or count==1 then return count end
end
local function shareChart(bag,h,before)
    if before==0 then
        bag:AddItemToStorage({ItemDataHandle=h,ItemCount=1,bScaledByRandomComponent=true,bShowNotification=true},3,{},0)
    end
    return countChart(bag,h)==1
end
-- Some home pickups report guest overlap only on the listen server.
-- Verify the exact chart, controller, permission and range on that server.
local function chartActor()
    local point
    for _,actor in ipairs(FindAllOf("BP_NavigationChart_Tower_C") or {}) do
        if valid(actor) and actor:GetFullName():match("^BP_NavigationChart_Tower_C /Game/Maps/Base/") then
            if point then return end
            point=actor
        end
    end
    return point
end
local function nearChart(pawn)
    local point=chartActor()
    if not point or not point:HasAuthority() or point.bHidden or point.ItemWasPicked then return false end
    local c=point.InteractionComponent
    if not valid(c) or not same(c:GetOwner(),point) or not c.bInteractionVisible or not c.bInteractionEnabled
        or not c.bInteractionInputEnabled or c:IsAnyInteractionInProgress() then return false end
    local pc=pawn:GetController()
    if not same(c.CollidingController,pc) then return false end
    local p,q=point:K2_GetActorLocation(),pawn:K2_GetActorLocation()
    if (p.X-q.X)^2+(p.Y-q.Y)^2+(p.Z-q.Z)^2>250^2 then return false end
    local key=c:GetCurrentActiveInput()
    return type(key)=="number" and key>=0 and key<=2 and c:CanStartAnyInteractionForController(pc,key)
end
local function chartInput(pc,gs)
    if not gs then return false end
    local b=pc.Pawn
    local gi=gs:GetGameInstance(b)
    return valid(gi) and gi:IsGlobalInputEnabled() and gi:IsGameplayEnabled() and not gi:IsLoadingScreenShown()
        and not gs:IsGamePaused(b) and not pc.bShowMouseCursor and not pc:IsMoveInputIgnored() and not pc:IsLookInputIgnored()
end
function Home.chart(host,log,gs)
    local first,second,owner,partner,nextCheck,attempted,confirmed,requested
    local last,offered
    local collect={KeyName=FName("E")}
    return function(pc,other,outgoing,packet,now)
        if confirmed then return true end
        if not packet or nextCheck and now<nextCheck or not valid(other) or not valid(pc.Pawn) then return false end
        nextCheck=now+(not host and packet.story%4==2 and 0.07 or 0.25)
        local b=pc.Pawn
        if b:HasAuthority()~=host or not b:IsLocallyControlled() or other:IsLocallyControlled() then return false end
        local bag=chartBag(pc,b)
        local remote=host and other:HasAuthority() and chartBag(other:GetController(),other)
        if not bag or host and not remote then return false end
        local t=StaticFindObject("/Game/Gameplay/Inventory/Data/AdventureItemsData.AdventureItemsData")
        if not valid(t) then return false end
        local h={DataTable=t,RowName=FName("NavigationChart.Tower")}
        local mine=countChart(bag,h)
        local theirs=host and countChart(remote,h) or nil
        if mine==nil or host and theirs==nil then return false end
        if first==nil then
            owner,partner=bag:GetAddress(),host and remote:GetAddress()
            first,second=mine,theirs
            log("chart opening own="..mine.." other="..tostring(theirs))
        end
        if owner~=bag:GetAddress() or host and partner~=remote:GetAddress() then return false end
        if host then
            if not (first==0 and mine==1 or second==0 and theirs==1) then
                local canTake=second==0 and theirs==0 and nearChart(other)
                outgoing.story=canTake and 2 or 0
                if not canTake then offered=nil return false end
                if not offered then
                    if packet.collect==0 then offered=now log("chart guest in range") end
                    return false
                end
                if packet.collect~=1 or now<=offered then return false end
                log("chart verified guest location")
            end
        elseif packet.story%4~=1 then
            local active=packet.story%4==2 and chartInput(pc,gs)
            local down=active and pc:IsInputKeyDown(collect)
            if active and last==false and down and not requested then
                requested=now
                log("chart guest requested")
            end
            last=down
            if not active then last=nil end
            if packet.story%4~=2 or requested and now-requested>=2 then requested=nil end
            outgoing.collect=requested and 1 or 0
            return false
        else
            outgoing.collect=0
        end
        if not attempted then
            attempted=true
            log("chart observed own="..mine.." other="..tostring(theirs))
            if not shareChart(bag,h,mine) or host and not shareChart(remote,h,theirs) then
                log("chart pending verification")
                return false
            end
        elseif mine~=1 or host and theirs~=1 then return false end
        outgoing.story=1
        confirmed=not host or packet.story%4==1
        if confirmed then
            log("chart confirmed Tower")
            if offered or requested then
                local actor=chartActor()
                if valid(actor) and not actor.ItemWasPicked and valid(actor.InteractionComponent)
                    and same(actor.InteractionComponent:GetOwner(),actor) and not actor.InteractionComponent:IsAnyInteractionInProgress() then
                    actor.InteractionComponent.bInteractionEnabled=false
                    actor:SetActorHiddenInGame(true)
                end
            end
        end
        return confirmed
    end
end

-- The low two story bits belong to the chart. Higher bits identify
-- local discovery notices and short-lived, host-issued interaction offers.
-- Only the host can offer a permitted note at the replicated guest's location.
local items={
    ["Hermitory.ShootingRangeNote"]=1,["Hermitory.SanctuaryWorkshopNote"]=2,["Hermitory.SanctuaryDoorNote"]=3,
    ["StoryQuest.MeselNote3"]=4,["StoryQuest.MeselNote2"]=5,["StoryQuest.MeselNote1"]=6,
    ["StoryQuest.MeselsBowl"]=7,["StoryQuest.GardenKey"]=8,["StoryQuest.CollectorWoodenCup"]=9,
    ["Hermitory.GiftNote_1"]=10,["Relic.EARTH_02.Rare"]=11,["StakeGun.Medium.Common"]=12,
    ["Shotgun.Heavy.Common"]=13
}
local labels={"SHOOTING RANGE NOTE","WORKSHOP NOTE","SANCTUARY NOTE","MESEL NOTE 3","MESEL NOTE 2","MESEL NOTE 1",
    "MESEL'S BOWL","GARDEN KEY","WOODEN CUP","GIFT NOTE","SEVERED EAR","STAKE GUN","SHOTGUN"}
local function countIn(bag,h)
    local out={}
    bag:HasItem(h,out,0)
    local count=out.OutItemCount or out[1]
    if type(count)=="number" and count>=0 then return count end
end
local function nearby(actor,pawn)
    local p,q=actor:K2_GetActorLocation(),pawn:K2_GetActorLocation()
    return (p.X-q.X)^2+(p.Y-q.Y)^2+(p.Z-q.Z)^2<=250^2
end
local function findable(actor)
    if not valid(actor) or not actor:GetFullName():match(" /Game/Maps/Base/") then return end
    local h=actor.PickupItemHandle
    if not h or not valid(h.DataTable) then return end
    local row=h.RowName:ToString()
    local id=items[row]
    if not id then return end
    -- Never pass a borrowed UE property as a nested grant parameter.
    -- Rebuild a plain handle, just like the chart and currency grants.
    return id,{DataTable=h.DataTable,RowName=FName(row)},row
end
local noteTable="/Game/Gameplay/Inventory/Data/NotesItemsData.NotesItemsData"
local function note(actor,id,h)
    return id<=3 and actor:GetFullName():match("^BP_Note_Child_Page_New_C ")
        and h.DataTable:GetFullName()=="DataTable "..noteTable and not actor.IsCursedTreasure and not actor.IsProphecy
end
local function retireNote(actor)
    local c=actor.InteractionComponent
    if valid(c) and same(c:GetOwner(),actor) and not c:IsAnyInteractionInProgress() then
        c.bInteractionEnabled=false
        actor:SetActorHiddenInGame(true)
    end
end
function Home.pickups(host,gs,log)
    local scan,records,serial=0,{},0
    local message,untilTime,event,received,eventUntil
    local offer,reply,press,pending,owner,partner
    local key={KeyName=FName("E")}
    local function tag(id)
        serial=serial%15+1
        return serial*32+id
    end
    local function notice(id,own,now)
        message=(own and "PICKED UP    /    " or "TEAMMATE FOUND    /    ")..labels[id]
        untilTime=now+5
    end
    local function confirm(id,now)
        message="NOTE SHARED    /    "..labels[id]
        untilTime=now+7
        log("home note confirmed "..labels[id])
    end
    return function(pc,other,outgoing,packet,now)
        local b=pc.Pawn
        local bag=chartBag(pc,b)
        if not bag or not b:IsLocallyControlled() or b:HasAuthority()~=host or not valid(other) or other:IsLocallyControlled() then return end
        local remote=host and other:HasAuthority() and chartBag(other:GetController(),other)
        if host and not remote then return end
        if not owner then owner,partner=bag:GetAddress(),host and remote:GetAddress() end
        if owner~=bag:GetAddress() or host and partner~=remote:GetAddress() then return end
        local incoming=packet and math.floor(packet.story/4) or 0
        if received~=incoming and labels[incoming%32] then notice(incoming%32,false,now) end
        received=incoming
        local hint
        if not host then
            local id=incoming%32-16
            if packet and packet.story%4~=2 and id>=1 and id<=3 and chartInput(pc,gs) then
                local down=pc:IsInputKeyDown(key)
                if press==incoming and down and not reply then reply=incoming end
                if not down then press=incoming end
                if reply~=incoming then hint="E    /    TAKE "..labels[id] end
            elseif not reply or incoming~=reply-3 then press,reply=nil,nil end
            if outgoing.collect~=1 then outgoing.collect=reply and reply==incoming and incoming*4 or 0 end
        end
        if now>=scan then
            scan=now+0.22
            local target,code,input,component,ambiguous
            for _,actor in ipairs(FindAllOf("BP_ItemPickup_C") or {}) do
                local id,h,rowName=findable(actor)
                if id then
                    local c=actor.InteractionComponent
                    if not actor.bHidden and not actor.ItemWasPicked and nearby(actor,b) then
                        if not records[id] then
                            local n=countIn(bag,h)
                            if n then records[id]={count=n,table=h.DataTable:GetFullName():match("^DataTable (/.+)$"),row=rowName} end
                        end
                        if records[id] then records[id].near=now end
                    end
                    if note(actor,id,h) and not actor.bHidden and not actor.ItemWasPicked and valid(c) and same(c:GetOwner(),actor) then
                        if host and not pending and actor:HasAuthority() and c.bInteractionVisible and c.bInteractionEnabled
                            and c.bInteractionInputEnabled and nearby(actor,other) and other:GetHealth()>0
                            and same(c.CollidingController,other:GetController()) and not c:IsAnyInteractionInProgress() then
                            local k=c:GetCurrentActiveInput()
                            if type(k)=="number" and k>=0 and k<=2 and c:CanStartAnyInteractionForController(other:GetController(),k) then
                                if target then ambiguous=true end
                                target,code,input,component=actor,id,k,c
                            end
                        elseif not host and reply and incoming==reply-3 and incoming%32==id+13 and records[id]
                            and now-records[id].near<3 and shareChart(bag,h,countChart(bag,h)) then
                            records[id].done=true
                            retireNote(actor)
                            event,eventUntil=incoming,now+5
                            reply,press=nil,nil
                            confirm(id,now)
                        end
                    end
                end
            end
            for id,row in pairs(records) do
                if not row.near or now-row.near>2 then records[id]=nil
                elseif row.table and not row.done then
                    local dt=StaticFindObject(row.table)
                    local n=valid(dt) and countIn(bag,{DataTable=dt,RowName=FName(row.row)})
                    if n and n>row.count then
                        row.done=true
                        if not event or event%32<14 then event,eventUntil=tag(id),now+2 end
                        notice(id,true,now)
                    end
                end
            end
            if pending then
                if incoming==pending.token then
                    confirm(pending.id,now)
                    pending=nil
                elseif now-pending.at>6 then
                    log("home note missing guest receipt")
                    message,untilTime="NOTE NOT CONFIRMED    /    CHECK BOTH INVENTORIES",now+6
                    pending=nil
                end
            elseif not target or ambiguous or not packet or outgoing.story%4==2 or gs:IsGamePaused(b) then offer=nil
            elseif not offer or offer.actor~=target:GetAddress() or offer.c~=component:GetAddress() or offer.key~=input
                or offer.player~=other:GetAddress() then
                offer=nil
                if packet.collect==0 then
                    offer={actor=target:GetAddress(),c=component:GetAddress(),key=input,player=other:GetAddress(),token=tag(code+16)}
                end
            elseif not offer.used and packet.collect==offer.token*4 then
                offer.used=true
                local matched,h=findable(target)
                if matched~=code or not note(target,matched,h) then return end
                local mine,theirs=countChart(bag,h),countChart(remote,h)
                if mine and theirs and shareChart(remote,h,theirs) and shareChart(bag,h,mine) then
                    if records[code] then records[code].done=true end
                    pending={token=offer.token-3,id=code,at=now}
                    retireNote(target)
                    log("home note interaction "..labels[code])
                end
            end
        end
        if eventUntil and now>=eventUntil then event=nil end
        outgoing.story=outgoing.story%4+4*(pending and pending.token or offer and not offer.used and offer.token or event or 0)
        return hint or pending and "CHECKING NOTE" or untilTime and now<untilTime and message or nil,pending~=nil
    end
end

local destinations={[4]="Level.Prologue",[1]="Level.Tower",[2]="Level.Village"}
local function session()
    local all=FindAllOf("DimensionGameLoopSubsystem") or {}
    if #all==1 and valid(all[1]) then return all[1] end
end
local function registered(game,pc)
    local found=false
    game.ObjectsNotReadyForLevelChange:ForEach(function(_,item)
        if same(item:get(),pc) then found=true end
    end)
    return found
end
local function requested(game,id)
    return valid(game) and destinations[id] and game:IsLevelTagUpdatePending()
        and game.CurrentLevelTag.TagName:ToString()=="Level.Base"
        and game.PendingLevelTag.TagName:ToString()==destinations[id]
end
local function held(game,pc,pass,id)
    return pass and pass.site==id and requested(game,id) and pass.game==game:GetAddress()
        and pass.pc==pc:GetAddress() and valid(pc.Pawn) and pass.body==pc.Pawn:GetAddress()
        and same(pc.Pawn:GetController(),pc) and pc.Pawn:IsLocallyControlled() and pc.Pawn:HasAuthority()
        and registered(game,pc)
end

function Home.new(host,log,current,cards,shortcuts)
    local selected=current
    local cycle={KeyName=FName("F4")}
    local previous
    local function preview()
        local label=cards[selected]==0 and "NEW FORSAKEN" or "FORSAKEN  LV "..cards[selected]
        local secondary=cards.gear and cards.gear[selected]
        if secondary==1 then label=label.."    + LIGHT" end
        if secondary==2 then label=label.."    + HEAVY" end
        if secondary==3 then label=label.."    + MEDIUM SHOTGUN" end
        if secondary==4 then label=label.."    + HEAVY AUTO RIFLE" end
        return "F4    /    CHARACTER "..selected.."    "..label
    end
    local destination=shortcuts and 1 or 0
    local pending,lastPage,checking
    local restoring,controller,body,reported
    local pass
    local function pin(game,pc,now)
        if not pass and lastPage and now>=lastPage and now-lastPage<2 and destinations[pending] and
            controller==pc:GetAddress() and valid(pc.Pawn) and body==pc.Pawn:GetAddress() then
            if requested(game,pending) and #game.ObjectsNotReadyForLevelChange>0 and not registered(game,pc)
                and pc.Pawn:HasAuthority() and pc.Pawn:IsLocallyControlled() and same(pc.Pawn:GetController(),pc) then
                -- Join the same native wait list as NativeTravel. The launcher
                -- closes this world after both saves instead of opening a solo map.
                game:NotifyWaitWithLevelTransition(pc)
                if registered(game,pc) then
                    pass={at=now,site=pending,pc=controller,body=body,game=game:GetAddress()}
                    log("home travel held "..destinations[pending])
                    log("home selection "..pending)
                end
            end
        end
    end
    if host and not shortcuts and RegisterHook then
        -- The native menu has its own final confirmation. Catch that call
        -- before a fast load can retire the listen server between samples.
        local function capture(ctx)
            local w=require("UEHelpers").GetWorld()
            local gs=require("UEHelpers").GetGameplayStatics()
            local pc=valid(w) and gs:GetPlayerController(w,0)
            local game=ctx:get()
            if valid(pc) and same(game,session()) then pin(game,pc,gs:GetRealTimeSeconds(w)) end
        end
        RegisterHook("/Script/Astro2.DimensionGameLoopSubsystem:GoToLevel",function() end,function(ctx)
            local ok,err=pcall(capture,ctx)
            if not ok then log("home capture unavailable "..tostring(err)) end
        end)
    end
    local function portal(pc,other,gs,status,locked,now,canAct)
        if not pass and lastPage and now-lastPage<2 then pin(session(),pc,now) end
        if pass then
            if now-pass.at>75 or not held(session(),pc,pass,pass.site) then
                log("visit ended")
                error("native departure expired")
            end
            return pass.site
        end
        if locked then return 0 end
        if not canAct then
            if checking and now<checking then return end
            checking=now+0.18
            -- Browsing is local. Only the matching native request can start travel.
            local ok,page=pcall(Home.page)
            if not ok then page=0 end
            if page==nil and lastPage and now>=lastPage and now-lastPage<8 then
                -- On a listen server closing the station can restore input
                -- but leave the cursor up. Require the same controller and
                -- pawn, a closed selector and consecutive normal play checks.
                local owner=controller==pc:GetAddress() and valid(pc.Pawn) and body==pc.Pawn:GetAddress()
                local resumed=owner and ready(pc,other,gs,host,true)
                if not reported then
                    reported=true
                    log("home selector closed owner="..tostring(owner).." input="..tostring(resumed).." cursor="..tostring(pc.bShowMouseCursor))
                end
                if resumed and pc.bShowMouseCursor and gs:GetGameInstance(pc.Pawn):IsGameplayEnabled() then
                    restoring=restoring or now
                    if now-restoring>=0.5 then
                        pc:SetInputModeGameOnly(false)
                        pc.bShowMouseCursor=false
                        controller=nil
                        log("home selector controls restored")
                    end
                else restoring=nil end
                return
            end
            restoring,reported=nil,nil
            if ok and page~=nil and valid(pc.Pawn) and not lastPage then
                -- A gamepad or the station itself may hide the cursor while
                -- open. Remember the owner of the actual menu on first view.
                controller,body=pc:GetAddress(),pc.Pawn:GetAddress()
            elseif page==nil then controller,body=nil,nil end
            if page~=pending then log("home selector "..tostring(page)) end
            pending=page
            lastPage=page and now or nil
            return 0
        end
        checking=nil
        if lastPage and now-lastPage>=8 then pending,lastPage,controller,body=nil,nil,nil,nil end
        return 0
    end
    local change={KeyName=FName("F5")}
    local prior,previewUntil,showPreview,invalidSince,showGear
    local function site(pc,other,gs,state,status,locked,now)
        local down=pc:IsInputKeyDown(change)
        local pressed=down and prior==false
        prior=down
        local cycling=pc:IsInputKeyDown(cycle)
        local nextSlot=cycling and previous==false
        previous=cycling
        showPreview=false
        local canAct,invalid=ready(pc,other,gs,host)
        if invalid and not locked and not pass and not shortcuts then
            invalidSince=invalidSince or now
        else invalidSince=nil end
        showGear=invalidSince and now-invalidSince>=2
        if host and not shortcuts then
            destination=portal(pc,other,gs,status,locked,now,canAct) or 0
            if state then state.portal=destination end
            if pass then canAct=destination>0 and ready(pc,other,gs,host,false,true) end
        end
        if not state or not canAct then return 0 end
        if nextSlot and not locked and not pass and (status=="Idle" or shortcuts and not host and status=="Offer") then
            repeat selected=selected%3+1 until cards[selected]>=0
            log("home character "..selected)
            if not shortcuts then previewUntil=now+6 end
        end
        if not shortcuts and status=="Idle" and not locked and not pass then
            previewUntil=previewUntil or now+10
            showPreview=now<previewUntil
        end
        if host then
            if shortcuts and pressed and not locked and status=="Idle" then
                destination=3-destination
                log("home destination "..destination)
            end
            state.portal=destination
        else
            if not names[state.portal] then return 0 end
            destination=state.portal
        end
        return destination
    end
    local function message(status,id,locked)
        if locked then return "PREPARING EXPEDITION" end
        if id==0 then
            if showGear then
                return "CHECK WEAPONS    /    1 STARTER    2 SUPPORTED GUN OR EMPTY    3 EMPTY"
            end
            if showPreview then
                return preview().."\n"..(host and "USE THE EXPEDITION PORTAL" or "HOST CHOOSES THE EXPEDITION")
            end
            return
        end
        if not shortcuts then return names[id].."    /    PREPARING BOTH CHARACTERS" end
        local name=preview().."\n"..names[id]
        if status=="Offer" then
            return name..(host and "    /    WAITING FOR FRIEND    /    F8 CANCEL" or "    /    F7 JOIN    /    F8 DECLINE")
        end
        if status=="Yes" or status=="Checking" or status=="Confirm" then
            return name.."    /    LEAVING TOGETHER    /    F8 CANCEL"
        end
        return name..(host and "    /    F5 CHANGE    /    F7 INVITE" or "    /    WAITING FOR HOST")
    end
    return site,message,function() return selected end,function() return pass end
end

-- No successful extraction is recorded at home. Only the closed local
-- character and matching balances can advance its existing revision.
function Home.save(d,w,pc,gs,scene,base,dir,token,log)
    local game=session()
    local gi=gs:GetGameInstance(w)
    local pinned=held(game,pc,d.pass,d.site)
    if scene~=base or not valid(game) or not valid(gi) or not valid(pc.Pawn)
        or d.pass and not pinned
        or not pinned and (game:IsLevelTagUpdatePending() or not game:IsCurrentlyInBase() or gi:IsLoadingScreenShown())
        or not pc.Pawn:IsLocallyControlled() or not same(pc.Pawn:GetController(),pc) then error("left home before saving") end
    local file=gi:GetSaveLoadSystem()
    if not valid(file) or not file:IsFileSaveTaskIdle() then d.stable=0 return end
    local money=require("NativeExit")
    if money.gold(pc)~=d.amount or money.fire(pc)~=d.stacks then error("home balance changed") end
    local receipt=require("NativeRanks").purchase(pc,d.ranks,d.openingFire-d.stacks)
    if not d.requested then
        d.receipt=receipt
        file:ForceResaveBeforeLevelTransition()
        d.requested=true
        return
    end
    if receipt~=d.receipt then error("purchases changed during save") end
    d.stable=(d.stable or 0)+1
    if d.stable<8 then return end
    local f=assert(io.open(dir.."exit.result","wb"))
    assert(f:write(token," home,",d.site,",",d.opening,",",d.openingFire,",",d.amount,",",d.stacks,",",d.character,d.chart and "T" or "",receipt,"!"))
    assert(f:close())
    log("home prepared destination="..d.site)
    return true
end
return Home
