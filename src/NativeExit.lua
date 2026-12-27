-- Only the server can declare a safe site. A guest's local portal can
-- still be closed even when the replicated effects match the open arch.
local Exit={}
local function valid(o) return o and o:IsValid() end
local function same(a,b) return valid(a) and valid(b) and a:GetAddress()==b:GetAddress() end
local function balance(pc,row)
    if not valid(pc) or not valid(pc.Pawn) or not same(pc.Pawn:GetController(),pc) then return end
    local bag=pc.ItemStorage
    local inv=pc.Pawn:GetInventoryComponent()
    if not valid(inv) or not same(bag,inv:GetItemStorage()) or not same(bag:GetOuter(),pc) then return end
    local t=StaticFindObject("/Game/Gameplay/Inventory/Data/CurrencyItemsData.CurrencyItemsData")
    if not valid(t) then return end
    local out={}
    bag:HasItem({DataTable=t,RowName=FName(row)},out,0)
    local n=out.OutItemCount or out[1]
    if n and n>=0 and n%1==0 and n<=99999999 then return n end
end
local function gold(pc) return balance(pc,"Currency.Gold") end
local function fire(pc)
    local n=balance(pc,"Currency.Witchfire.Volatile")
    if n and pc.Pawn:GetWitchfireStacks()==n then return n end
end
Exit.gold,Exit.fire=gold,fire
-- Outskirts ends at a level interaction instead of an ExtractionSite_C.
-- Require the native passage to be available to the host at that moment,
-- and verify both live players are physically at the same passage.
function Exit.passage()
    local entry
    for _,c in ipairs(FindAllOf("DimensionInteractionComponent") or {}) do
        local door=valid(c) and c:GetOwner()
        if valid(door) and door:GetFullName():match("^BP_LevelChangeInteraction_C /Game/Maps/Prologue/") then
            if entry then return end
            entry=c
        end
    end
    return entry
end
local function near(point,pawn)
    local p=pawn:K2_GetActorLocation()
    local x,y,z=point.X-p.X,point.Y-p.Y,point.Z-p.Z
    return x*x+y*y+z*z<=400*400
end
function Exit.passageReady(c,host,pc,other,state)
    if not valid(c) or not c.bInteractionVisible or not c.bInteractionEnabled or c:IsAnyInteractionInProgress() then return 0 end
    local door=c:GetOwner()
    if not valid(door) or not door:GetFullName():match("^BP_LevelChangeInteraction_C /Game/Maps/Prologue/") then return 0 end
    local p=door:K2_GetActorLocation()
    if not near(p,pc.Pawn) or not near(p,other) then return 0 end
    if not host then return state.portal==1 and 1 or 0 end
    local input=c:GetCurrentActiveInput()
    if not c.bInteractionInputEnabled or not same(c.CollidingController,pc) or
        type(input)~="number" or input<0 or input>2 or not c:CanStartAnyInteractionForController(pc,input) then return 0 end
    state.portal=1
    return 1
end
local function eligible(sites,host,pc,other,state,gs,passage)
    if passage and host and state then state.portal=0 end
    local b=pc.Pawn
    if not state or state.patient~=0 or state.progress~=0 or not valid(other) or not valid(b)
        or other:GetHealth()<=0 or b:GetHealth()<=0 or not same(b:GetController(),pc)
        or not b:IsLocallyControlled() or other:IsLocallyControlled() or b:HasAuthority()~=host
        or gs:IsGamePaused(b) or pc.bShowMouseCursor or pc:IsLookInputIgnored() or pc:IsMoveInputIgnored() then return 0 end
    if passage then return Exit.passageReady(sites,host,pc,other,state) end
    for id,s in pairs(sites or {}) do
        local a=valid(s) and s.ExtractionPortal
        if valid(a) and valid(s.ExtractionVolume) and s.IsActive and a.IsActive and not a.bHidden
            and s.ExtractionVolume:IsOverlappingActor(b) then
            if not host then
                if state.portal & id ~=0 then return id end
            elseif s.ExtractionVolume:IsOverlappingActor(other) and a.IsOpen and s.PortalOpen
                and not a.IsCollapsing and not s.HasEnemiesIn and (not s.CanClose or s.TimeToClose>1) then
                return id
            end
        end
    end
    return 0
end
function Exit.new(role,dir,token,gs,log,hub)
    local host=role=="host"
    local choose,prompt,selection,chart,shared,pass,pickups
    local automatic=hub and require("NativeRoutes").shortcuts~=true
    if hub then
        local home=require("NativeHome")
        chart=home.chart(host,log,gs)
        if automatic then pickups=home.pickups(host,gs,log) end
        local current,cards=home.cards(dir,token)
        choose,prompt,selection,pass=home.new(host,log,current,cards,require("NativeRoutes").shortcuts==true)
    end
    local hint=require("Prompt").new(log,true)
    local passage=require("NativeRoutes").level=="Prologue"
    local sites,scan,sample=nil,0,0
    local serial,accepted,cancelled,yes,no=0,0,0,false,false
    local accept,decline={KeyName=FName("F7")},{KeyName=FName("F8")}
    local active,previous,untilTime,opening,remoteOpening
    local openingFire,remoteFire,openingRanks
    local locked,checked,lastState,chartNotice
    local function write(name,value)
        local file=io.open(dir..name,"wb")
        if not file then return end
        file:write(token," ",value,"!")
        return file:close()
    end
    local function read()
        local f=io.open(dir.."exit.status","rb")
        if not f then return end
        local s=f:read(96)
        f:close()
        if s and s:sub(1,33)==token.." " then return s:sub(34):match("^(%a+),(%d+)!$") end
    end
    local function update(pc,other,state,now,outgoing,packet)
        if opening==nil then
            local own,stacks=gold(pc),fire(pc)
            local partner,remote=0,0
            if host and not hub then partner,remote=gold(other:GetController()),fire(other:GetController()) end
            if not own or not partner or not stacks or not remote then return end
            opening,remoteOpening=own,partner
            openingFire,remoteFire=stacks,remote
            if hub then openingRanks=require("NativeRanks").atHome(pc) end
            log("exit starting Witchfire="..stacks.." remote="..remote)
            log("exit start gold="..own.." remote="..partner)
        end
        local y,n=pc:IsInputKeyDown(accept),pc:IsInputKeyDown(decline)
        local push,back=y and not yes,n and not no
        yes,no=y,n
        if automatic then push,back=false,false end
        if not push and not back and now<sample then return end
        sample=now+0.09
        if not hub and now>=scan then
            scan=now+1
            if passage then sites=Exit.passage()
            else sites=require("NativePortal").discover() end
        end
        local status,site=read()
        site=tonumber(site)
        if state then lastState,checked=state,now end
        -- After the vote, both launchers wait for both native site checks.
        -- The relay then retires the game sockets. Use the checked portal
        -- mask briefly for that final handoff only, never for a new vote.
        if status=="Travelling" and locked==site and checked and now>=checked and now-checked<0.65 then
            state=state or lastState
        end
        if chart and not shared and not locked then
            local ok,done=pcall(chart,pc,other,outgoing,packet,now)
            if ok then
                shared=done
                if done then chartNotice=now+7 end
            else chart=nil log("chart unavailable "..tostring(done)) end
        end
        local pickup,pendingNote
        if pickups and not locked then
            local ok,msg,pending=pcall(pickups,pc,other,outgoing,packet,now)
            if ok then pickup,pendingNote=msg,pending else pickups=nil log("pickup feedback unavailable "..tostring(msg)) end
        end
        local id=hub and choose(pc,other,gs,state,status,locked,now) or eligible(sites,host,pc,other,state,gs,passage)
        local waiting=hub and not shared and (host and outgoing.story%4==1 or not host and packet and packet.story%4==1)
        if waiting or pendingNote then id=0 end
        -- A real station request is the only production departure input.
        -- Keep sampling the same verified trip until both launchers lock.
        -- Repeated samples allow a busy guest or a brief packet gap to clear.
        if automatic then
            push=id>0 and (host and status=="Idle" or not host and status=="Offer" and site==id)
        end
        if push and id>0 then accepted=accepted+1 log("exit accept "..id) end
        if back then cancelled=cancelled+1 log("exit cancel") end
        serial=serial+1
        write("exit.sample",table.concat({serial,id,accepted,cancelled},","))
        if status=="Depart" and site and site==id and site>0 and not back and not locked then
            local loadout=require("NativeHome").loadout(pc)
            if loadout==nil or not write("gear.result",loadout) then return end
            if hub and host and loadout>0 then
                local ok,slot=pcall(require("NativeEquipment").homeSlot,pc,loadout)
                if ok and slot then
                    if not write("home-weapon.result",loadout..","..slot) then return end
                    log("home weapon confirmed "..loadout.." slot="..slot)
                end
            end
            if write("exit.lock",site) then
                locked=site
                log("exit locked "..id)
            end
        end
        if status=="Travelling" and locked and site==locked and id==site and not back then
            if host then require("NativeEquipment").release(gs:GetGameInstance(pc).ProgressManagerInstance,log) end
            local amount,stacks=gold(pc),fire(pc)
            if hub then
                if not amount or not stacks or amount>opening or stacks>openingFire then error("unverified home balance") end
                hint:update(nil)
                log("home consent "..site)
                return {hub=true,pass=pass(),chart=shared,ranks=openingRanks,character=selection(),site=site,amount=amount,opening=opening,stacks=stacks,openingFire=openingFire}
            end
            local remote,otherFire=0,0
            if host then remote,otherFire=gold(other:GetController()),fire(other:GetController()) end
            if not amount or not remote or amount<opening or remote<remoteOpening or
                not stacks or not otherFire or stacks<openingFire or otherFire<remoteFire then
                error("unconfirmed owner inventory")
            end
            hint:update(nil)
            log("exit consent "..site.." gold="..amount.." guest="..remote)
            -- The remote server bag can start with the host's balance.
            -- Only compare what each copy saw earned during this visit.
            return {passage=passage,amount=amount,opening=opening,peer=remote-remoteOpening,site=id,
                stacks=stacks,openingFire=openingFire,peerFire=otherFire-remoteFire}
        end
        if hub then
            if id~=previous then previous=id log("home destination ready "..id) end
            local notice=chartNotice and now<chartNotice and id==0 and "ISLAND CHART SHARED    /    BOTH CHARACTERS"
            if not shared and not host and packet and packet.story%4==2 and not locked then
                notice="E    /    TAKE ISLAND CHART"
            end
            hint:update(waiting and "CHECKING ISLAND CHART" or notice or id==0 and pickup or prompt(status,id,locked))
            return
        end
        if id~=previous then
            previous=id
            if id>0 then log("exit eligible "..id) untilTime=now+8 end
        end
        if status~=active then
            active=status
            if status and status~="Idle" then log("exit status "..status) end
        end
        local msg
        if id~=0 then
            if status=="Offer" then
                msg=host and "WAITING FOR TEAMMATE    /    F8 CANCEL" or (passage and "RETURN HOME?    F7 YES    /    F8 NO" or "EXTRACT TOGETHER?    F7 YES    /    F8 NO")
            elseif status=="Yes" or status=="Checking" or status=="Confirm" then
                msg=passage and "GOING HOME    /    STAY HERE    /    F8 CANCEL" or "EXTRACTING    /    STAY HERE    /    F8 CANCEL"
            elseif locked then msg="RETURNING    /    STAY HERE"
            elseif host and now<untilTime then msg=passage and "F7    /    RETURN HOME TOGETHER" or "F7    /    OFFER TO EXTRACT" end
        end
        if hint:update(msg) and msg and valid(hint.text) then
            hint.text.Slot:SetAnchors({Minimum={X=0.5,Y=0.28},Maximum={X=0.5,Y=0.28}})
        end
    end
    return update
end
-- Base can serialize the departure snapshot after a successful return.
-- Record only local native time. The launcher checks the same character
-- and project in both saves. Never accept research data from the peer.
local function study(gi,pc,log)
    local list=FindAllOf("DimensionResearchSubsystem") or {}
    local r=list[1]
    if #list~=1 or not valid(r) or not same(r:GetOuter(),gi) or #r.CurrentProjects==0 then return end
    if not valid(pc.Pawn) or not pc.Pawn:IsLocallyControlled() or not same(pc.Pawn:GetController(),pc)
        or not same(r.CachedPlayerController,pc) or not valid(r.ResearchProjectsDataTable)
        or r.ResearchProjectsDataTable:GetFullName()~="DataTable /Game/Gameplay/Research/ResearchProjectsData.ResearchProjectsData" then
        error("research controller unavailable")
    end
    local seen,rows={},{}
    r.CurrentProjects:ForEach(function(_,ref)
        local v=ref:get()
        local h=v.ProjectHandle
        if not same(h.DataTable,r.ResearchProjectsDataTable) then error("unexpected research table") end
        local name=h.RowName:ToString()
        if seen[name] or not name:match("^Research%.[%w_.]+$") or #name>90 then error("ambiguous research") end
        local units=r:GetProjectCurrentTimeUnits(h)
        local limit=r:GetProjectRequiredTimeUnits(h)
        log("research field "..name.." earned="..units.." required="..limit.." quest="..tostring(v.QuestID))
        seen[name]=true
        if v.QuestID~=-1 or limit<=0 then return end
        if not (units>=0 and units<math.huge and limit<=100000 and units==v.TimeUnits) then error("invalid research time") end
        rows[#rows+1]=string.format("%s,%.9g,%.9g",name,math.min(limit,units),limit)
    end)
    if #rows>0 then return table.concat(rows,"|") end
end

-- Travel runs on the existing 250 ms game-thread loop. Retire all
-- Village references before invoking the local game's map change.
function Exit.travel(d,w,pc,gs,scene,base,field,dir,token,log)
    if d.hub then return require("NativeHome").save(d,w,pc,gs,scene,base,dir,token,log) end
    local m=(FindAllOf("DimensionGameLoopSubsystem") or {})[1]
    local gi=gs:GetGameInstance(w)
    if not valid(m) or not valid(gi) then return end
    local level={TagName=FName("Level."..(require("NativeRoutes").level or "Village"))}
    local sys=gi:GetSaveLoadSystem()
    if not valid(sys) then return end
    if not d.before then
        if scene~=field or not m:IsCurrentlyInRun() or m:IsLevelTagUpdatePending()
            or m.CurrentLevelTag.TagName:ToString()~="Level."..(require("NativeRoutes").level or "Village") or not valid(pc.Pawn)
            or pc.Pawn:GetHealth()<=0 or gold(pc)~=d.amount or fire(pc)~=d.stacks then error("exit invalidated") end
        d.study=study(gi,pc,log)
        d.before=m:GetLevelExtractionsCount(level)
        if d.passage then
            -- The tutorial uses a passage. Never award an expedition win
            -- or issue a normal arch extraction for walking through it.
            if d.site~=1 or level.TagName:ToString()~="Level.Prologue" then error("wrong passage") end
            d.expected=d.before
        else
            m:RegisterSuccessfulExtraction()
            d.expected=d.before+1
            if m:GetLevelExtractionsCount(level)~=d.expected then error("extraction unconfirmed") end
        end
        if not m:IsLevelTagUpdatePending() then m:GoToLevel({TagName=FName("Level.Base")}) end
        log("exit returning wins="..d.expected)
        return
    end
    if scene~=base or m:IsLevelTagUpdatePending() or not m:IsCurrentlyInBase()
        or gi:IsLoadingScreenShown() or not gi:IsGameplayEnabled() or not valid(pc.Pawn)
        or not pc.Pawn:HasAuthority() or not pc.Pawn:IsLocallyControlled() or not sys:IsFileSaveTaskIdle() then
        d.stable=0
        return
    end
    local actual,stacks=gold(pc),fire(pc)
    if not actual or not stacks then d.stable=0 return end
    d.stable=(d.stable or 0)+1
    if d.stable<12 then return end
    if m:GetLevelExtractionsCount(level)~=d.expected then error("base lost extraction") end
    -- The Base load can drop the in-run balance. Reconcile only a
    -- shortfall after a confirmed return, at most once, using the
    -- character's own native storage. Never overwrite a higher total.
    if not d.settled then
        d.settled=true
        if actual>d.amount or stacks>d.stacks then error("unexpected base balance") end
        if actual<d.amount or stacks<d.stacks then
            local t=StaticFindObject("/Game/Gameplay/Inventory/Data/CurrencyItemsData.CurrencyItemsData")
            local function restore(row,missing)
                if missing<=0 then return end
                local h={DataTable=t,RowName=FName(row)}
                pc.ItemStorage:AddItemToStorage({ItemDataHandle=h,ItemCount=missing,
                    bScaledByRandomComponent=true,bShowNotification=true},3,{},0)
            end
            restore("Currency.Gold",d.amount-actual)
            restore("Currency.Witchfire.Volatile",d.stacks-stacks)
            if gold(pc)~=d.amount or fire(pc)~=d.stacks then error("base balance unconfirmed") end
            sys:ForceResaveBeforeLevelTransition()
        end
        d.stable=0
        return
    end
    if actual~=d.amount or stacks~=d.stacks then error("balance changed after return") end
    if not d.closed then
        if d.study then
            local file=assert(io.open(dir.."research.result","wb"))
            assert(file:write(token," ",d.study,"!"))
            assert(file:close())
        end
        local f=io.open(dir.."exit.result","wb")
        if not f then return end
        f:write(token,d.passage and " passage," or " ",d.site,",",d.amount,",",d.peer,",",d.expected,",",actual,",",d.opening,
            ",",stacks,",",d.openingFire,",",d.peerFire,"!")
        if not f:close() then return end
        log("exit saved Witchfire="..stacks.." earned="..(stacks-d.openingFire).." guest="..d.peerFire)
        log("exit home wins="..d.expected.." gold="..actual)
        d.closed=true
    end
    return true
end
return Exit
