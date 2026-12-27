-- One shared world in a persistent party. Only the launcher may select a local endpoint.
local role=os.getenv("WITCHFIRE_NATIVE")
if role~="host" and role~="guest" and role~="base" then return end
local token=os.getenv("WITCHFIRE_PARTY")
local root=os.getenv("LOCALAPPDATA")
if not token or #token~=32 or not token:match("^%x+$") or not root or
    root:lower():sub(-#role-33)~=token.."\\"..role then return end
local dir=root.."\\Witchfire\\Saved\\"
local function log(line)
    local f=io.open(dir.."Party.log","a")
    if f then f:write(os.date("%H:%M:%S ")..line.."\n") f:close() end
end
local function marked(name)
    local f=io.open(dir..name..".local","rb")
    if not f then return false end
    local v=f:read(33)
    f:close()
    return v==token
end
local function valid(o) return o and o:IsValid() end
local function same(x,y) return valid(x) and valid(y) and x:GetAddress()==y:GetAddress() end
local function class(o) return valid(o) and o:GetClass():GetFName():ToString() or "none" end
local base="/Game/Maps/Base/Persistent_Base"
local body="BPDimensionPlayerCharacter_C"
local routes=require("NativeRoutes")
local levelName=routes.level or "Village"
local field=routes[levelName]
local hub=levelName=="Base"
local label=hub and "HERMITORIUM" or levelName=="Prologue" and "OUTSKIRTS" or levelName=="Tower" and "ISLAND OF THE DAMNED" or "VILLAGE"
local ue=require("UEHelpers")
local gs=ue.GetGameplayStatics()
local function resume()
    local panel
    for _,p in ipairs(FindAllOf("WBP_OVM_MenuPanel_MainMenu_C") or {}) do
        if valid(p) and p:GetFullName():match(" /Engine/Transient%..+%.WidgetTree%.MainMenuPanel$")
            and p:IsVisible() and valid(p.ContinueButton) and p.ContinueButton:IsVisible()
            and p.ContinueButton:GetIsEnabled() then
            if panel then return end
            panel=p
        end
    end
    if panel then
        log("continue local character")
        panel:BndEvt__WBP_OVM_MenuPanel_MainMenu_PlayButton_K2Node_ComponentBoundEvent_0_ButtonClicked__DelegateSignature()
        return true
    end
end
if role=="base" then
    require("NativeBase").start(ue,gs,resume,dir,token,log)
    return
end
local port=tonumber(os.getenv("WITCHFIRE_RELAY"))
assert(port and port>=1024 and port<=65535 and port%1==0)
local continued,joined,departed=false,false,false
local acquire,loadGear=require("NativeInventory").new(log)
local keepHost=require("NativeInventory").keepHost(log)
local remember,restore=require("NativeWeapons").new(log)
local movement=require("NativePlayers").new(log)
local ranks=require("NativeRanks").new(dir,token,log,marked)
local skills=require("NativeSkills").new(role,log)
local Controls=require("NativeControls")
local controls=Controls.new(role,ue,log)
local arrival=role=="guest" and hub and Controls.arrival(gs,log)
local fieldSeed
local start,advance=require("NativeTravel").new(log)
local refresh=require("NativeSpawns").recovery(log)
if not hub then require("NativeSpawns").observe(role,function() return joined end,ue,log) end

-- A network controller may receive a pawn before it receives local storage.
-- Learn only the class and outer relationship from the disposable Base.
local model=false
local function storage(pc)
    if class(pc)~="DimensionPlayerController_C" then return end
    if not joined then
        model=class(pc.ItemStorage)=="DimensionItemStorage" and same(pc.ItemStorage:GetOuter(),pc)
        return
    end
    if valid(pc.ItemStorage) or not model then return end
    local t=StaticFindObject("/Script/Astro2.DimensionItemStorage")
    if not valid(t) then return end
    local store=acquire(pc,t)
    if class(store)=="DimensionItemStorage" and same(store:GetOuter(),pc) then
        pc.ItemStorage=store
        assert(same(pc.ItemStorage,store),"controller storage")
    end
end
if role=="guest" then
    local function prepare(ctx)
        local ok,msg=pcall(function() storage(ctx:get()) end)
        if not ok then log("native error "..tostring(msg)) end
    end
    for _,name in ipairs({"PlayerController:ClientRestart","Controller:OnRep_Pawn","Controller:OnRep_PlayerState"}) do
        RegisterHook("/Script/Engine."..name,prepare,prepare)
    end
end
local playing,worldId,priorHP
-- Bind effects to the two reciprocal pawns after the launcher verifies PLAY.
local align=require("NativePartner").new(log)
local feedback=require("NativeFeedback").new(role,gs,log)
local outgoing,poll,send=require("NativeCues").new(dir,token,log)
local rescue,leave=require("NativeRevive").new(role,gs,log)
local portal=require("NativePortal").new(role,log)
local radar=require("NativeRadar").new(log)
local ambient=role=="guest" and require("NativeAudio").actors(log)
local audio=require("NativeAudio").new(role,gs,log)
local impact=require("NativeImpact").new(role,gs,log)
local story=require("NativeStory").new(role,log)
local ammo=require("NativeAmmo").new(role,gs,ue,log)
local paired,peer,peerWorld,checkedMenu
local weaponStatus=require("NativeEquipment").status(role,marked,log,gs)
local departure
local ballot,essence
local function effects(w,pc)
    if not playing or not valid(peer) or peerWorld~=w:GetAddress() or same(peer,pc.Pawn)
        or peer:IsLocallyControlled() or class(peer)~=body then return end
    local now=gs:GetRealTimeSeconds(w)
    if paired==nil then paired=marked("cues") end
    if audio then
        local ok,err=pcall(audio,pc,now)
        if not ok then audio=nil log("audio unavailable "..tostring(err)) end
    end
    if impact then
        local ok,err=pcall(impact,pc,now)
        if not ok then impact=nil log("impact unavailable "..tostring(err)) end
    end
    if radar then
        local ok,err=pcall(radar,pc,peer,now)
        if not ok then radar=nil log("radar unavailable "..tostring(err)) end
    end
    local packet=paired and poll(now)
    if packet then
        local aim=pc:GetControlRotation()
        outgoing.yaw,outgoing.pitch=aim.Yaw,(aim.Pitch+180)%360-180
    end
    local state=role=="host" and outgoing or packet
    weaponStatus(pc,peer,outgoing,packet,now)
    local gun
    if align then
        local ok,value=pcall(align,peer,packet,state,now)
        if ok then gun=value else align=nil log("partner model unavailable "..tostring(value)) end
    end
    if feedback then
        local ok,err=pcall(feedback,pc,peer,gun,outgoing,packet,now)
        if not ok then feedback=nil log("feedback unavailable "..tostring(err)) end
    end
    if paired then
        if portal and not hub then
            local ok,err=pcall(portal,now,outgoing,packet)
            if not ok then portal=nil log("entry portal unavailable "..tostring(err)) end
        end
        if not hub then rescue(pc,peer,outgoing,packet,now) end
        if role=="host" and not checkedMenu and packet then
            checkedMenu=true
            local ok,err=pcall(require("NativeInventory").bindChoices,pc,peer,log)
            if not ok then log("ability menu unavailable "..tostring(err)) end
        end
        if story and not hub then
            local ok,err=pcall(story,pc,peer,outgoing,packet,now)
            if not ok then story=nil log("story unavailable "..tostring(err)) end
        end
        if ammo and not hub then
            local ok,err=pcall(ammo,pc,peer,outgoing,packet,now)
            if not ok then ammo=nil outgoing.collect=0 log("ammo unavailable "..tostring(err)) end
        end
        if ballot==nil then
            ballot=marked("extraction") and require("NativeExit").new(role,dir,token,gs,log,hub) or false
        end
        if ballot then
            local ok,result=pcall(ballot,pc,peer,packet and state,now,outgoing,packet)
            if not ok then ballot=false log("exit unavailable "..tostring(result))
            elseif result then
                if essence then essence() essence=nil end
                departure=result
                effects=nil
                pcall(leave)
                return
            end
        end
        if essence then essence(pc,peer) end
        send(now)
    end
end
local measure=require("NativeWeapons").measure(log)
local focus=require("WindowPause").new(dir,gs,log)
LoopInGameThreadWithDelay(35,function()
    if continued then
        local w=ue.GetWorld()
        local pc=valid(w) and gs:GetPlayerController(w,0)
        if valid(pc) and class(pc.Pawn)==body and pc.Pawn:IsLocallyControlled() then
            focus:tick(pc,pc.Pawn)
            if playing and effects and marked("closing") then
                -- Both controllers can still be valid when the launcher
                -- requests exit. Retire the pair before the first disappears.
                effects=nil
                pcall(leave)
                if role=="host" and require("NativeEquipment").selection(marked,"secondary") then
                    -- This visit is being discarded (Q or a team wipe).
                    -- Never request a save or confirm an extraction here.
                    local ok,err=pcall(function()
                        require("NativeEquipment").release(gs:GetGameInstance(pc).ProgressManagerInstance,log)
                        local file=assert(io.open(dir.."gear.closed","wb"))
                        file:write(token)
                        file:close()
                    end)
                    if not ok then log("equipment discard "..tostring(err)) end
                end
                log("visit closing")
            end
            if playing and effects then
                local ok,err=pcall(effects,w,pc)
                if not ok then
                    effects=nil
                    pcall(leave)
                    log("partner display unavailable "..tostring(err))
                    if paired then log("visit ended") end
                end
            end
            if playing and measure then
                local ok=pcall(measure,pc,gs:GetTimeSeconds(w))
                if not ok then measure=nil end
            end
        end
    end
    return false
end)

local function visit()
    local loops=FindAllOf("DimensionGameLoopSubsystem") or {}
    local game=loops[1]
    if #loops~=1 or not valid(game) or game:IsLevelTagUpdatePending() then return end
    local output={}
    game:GetSeedForLevelAsInt({TagName=FName("Level."..(hub and "Village" or levelName))},output)
    local tag,seed=game.CurrentLevelTag.TagName:ToString(),tonumber(output.OutInitialSeed)
    return tag,seed,game
end
local function observe(pc,states,enemies,mode,scene,tick)
    local self,other,foreign,network=nil,nil,0,0
    local poses={}
    for _,s in ipairs(states) do
        local b=valid(s) and s.PawnPrivate
        if class(b)==body then
            if same(b,pc.Pawn) and b:IsLocallyControlled() then self=s.PlayerId
            elseif not b:IsLocallyControlled() then other=s.PlayerId end
            local p=b:K2_GetActorLocation()
            local gun=b:GetWeapon()
            poses[#poses+1]=string.format("%d/%.0f/%.0f/%.0f/%d/%d",s.PlayerId,p.X,p.Y,p.Z,
                valid(gun) and gun:GetCurrentAmmoInClip() or -1,valid(gun) and gun:GetCurrentAmmo(false) or -1)
        end
    end
    if tick%4==0 then
        for _,o in ipairs(enemies) do
            if valid(o) and class(o)~=body and o:GetFullName():find(" /Game/Maps/"..levelName.."/",1,true) and o:GetHealth()>0 then
                if o.bReplicates and o:HasAuthority()==(mode=="host") then network=network+1
                else foreign=foreign+1 end
            end
        end
        local a=pc:GetControlRotation()
        log(string.format("view %s %s actors=%d other=%d aim=%.1f/%.1f players=%s",
            mode,scene==field and levelName or "Base",network,foreign,a.Yaw,a.Pitch,table.concat(poses,",")))
    end
    return self,other
end
local marker=require("Marker").new(log,role)
local Prompt=require("Prompt")
local hud=Prompt.new(log,true)
local function display(w,pc,states)
    if worldId~=w:GetAddress() then
        marker:clear(true)
        hud:reset(true)
        worldId=w:GetAddress()
    end
    if not playing and marked("play") then playing=os.time() end
    if not playing then hud:update(label.."    /    WAIT FOR BOTH PLAYERS") return end
    local me=pc.Pawn:K2_GetActorLocation()
    for _,s in ipairs(states) do
        local b=s.PawnPrivate
        if class(b)==body and not same(b,pc.Pawn) then
            local p=b:K2_GetActorLocation()
            peer,peerWorld=b,w:GetAddress()
            marker:show(gs,w,me,p,false,nil)
            if not hub and os.time()-playing<6 then
                hud:update("PLAY    /    "..label)
            else
                hud:update(nil)
            end
        end
    end
end
local ticks,stable,prior,live,missed=0,0,nil,false,0
local function tick()
    local w=ue.GetWorld()
    if not valid(w) then return end
    local scene=w:GetFullName():match("^World (/Game/[%w_/]+)%.[%w_]+$")
    local pc=gs:GetPlayerController(w,0)
    if not scene or not valid(pc) then return end
    if departure then
        return require("NativeExit").travel(departure,w,pc,gs,scene,base,field,dir,token,log)
    end
    ticks=ticks+1
    if not continued then
        if ticks>=20 and scene==base then continued=resume() end
        return
    end
    local sys=ue.GetKismetSystemLibrary()
    local mode=sys:IsStandalone(w) and "solo" or (sys:IsServer(w) and "host" or "guest")
    local states=ue.GetAllPlayerStates()
    if arrival and joined and mode=="guest" and scene==base and #states==2 and
        arrival(w,pc,not playing or os.time()-playing<12) then
        stable=0
        if ticks%12==0 then log("waiting guest title screen") end
        return
    end
    if role=="host" then
        movement(w,mode,pc,states)
        keepHost(w,mode,pc,states)
        advance(w,pc,gs,scene==base and mode=="host" and #states==1)
    elseif joined then
        loadGear(pc,mode,states)
        restore(pc,mode,states)
        if skills and mode==role and scene==field and #states==2 then
            local ok,err=pcall(skills,pc)
            if not ok then skills=nil log("actions unavailable "..tostring(err)) end
        end
    end
    controls(w,mode,pc,states)
    local enemies=scene==field and (FindAllOf("DimensionCharacter") or {}) or {}
    if role=="guest" and not hub then refresh(w,mode,enemies) end
    if ambient and playing and scene==field and mode==role and #states==2 then
        local ok,err=pcall(ambient,enemies)
        if not ok then ambient=nil log("audio actors unavailable "..tostring(err)) end
    end
    if #states>2 then error("unexpected player count") end
    local self,other=observe(pc,states,enemies,mode,scene,ticks)
    if scene==field and mode==role and self then display(w,pc,states) end
    if live then
        if self and class(pc.Pawn)==body then
            local hp=pc.Pawn:GetHealth()
            if priorHP and hp<priorHP then log("local player took damage") end
            priorHP=hp
        end
        if scene~=field or mode~=role or #states~=2 or not self or not other then
            missed=missed+1
            if missed>=16 then effects=nil pcall(leave) log("visit ended") return true end
        else missed=0 end
        return
    end
    local gi=gs:GetGameInstance(w)
    local b=pc.Pawn
    local gun=class(b)==body and b:GetWeapon()
    local ready=self and valid(gi) and gi:IsGameplayEnabled() and gi:IsGlobalInputEnabled()
        and not gi.LoadingScreenShown and not gs:IsGamePaused(w) and not pc.bShowMouseCursor
        and not pc:IsMoveInputIgnored() and not pc:IsLookInputIgnored() and valid(pc.PlayerInput)
        and same(b:GetController(),pc) and b:GetHealth()>0 and b.CharacterMovement:GetMaxSpeed()>0
        and class(gun)=="BP_HandCannon_Medium_C" and gun:IsEquipped() and same(gun:GetOwner(),b)
        and gun:GetCurrentAmmoInClip()>0 and gun:GetMaxRange()>0 and gun:GetActualTimeBetweenShots()>0 and gun:IsIdle()
    local key=scene.." "..mode.." "..#states
    if prior~=key then prior=key stable=0 log("loading "..key) end
    if not ready then
        stable=0
        if ticks%12==0 and gs:IsGamePaused(w) and valid(gi) and not gi:IsLoadingScreenShown()
            and Controls.panel(pc,"GamePaused","ResumeButton") then log("menu paused") end
        if ticks%16==0 then
            log("waiting "..mode.." pawn="..class(b).." weapon="..class(gun)..
                " loading="..tostring(valid(gi) and gi:IsLoadingScreenShown()).." cursor="..tostring(pc.bShowMouseCursor)..
                " gameplay="..tostring(valid(gi) and gi:IsGameplayEnabled()).." input="..tostring(valid(gi) and gi:IsGlobalInputEnabled())..
                " ack="..tostring(same(b,pc.AcknowledgedPawn)).." clip="..tostring(valid(gun) and gun:GetCurrentAmmoInClip()))
        end
        return
    end
    stable=stable+1
    if stable<12 then return end
    local tag,seed,game=visit()
    if not seed then return end
    if scene==base and tag=="Level.Base" and #states==1 and not joined and not departed and
        mode==(role=="host" and "host" or "solo") then
        if stable==12 then log("destination "..levelName) end
        if stable==12 or ticks%8==0 then log("ready Base "..seed) end
        if not marked("depart") then return end
        if role=="host" then
            if hub then
                departed=true
                log("home listener ready")
            else departed=start(levelName,field,w,pc,gs) end
        else
            storage(pc)
            assert(model,"missing local inventory")
            remember(pc)
            joined=true
            log("joining local relay")
            gs:OpenLevel(w,FName("127.0.0.1:"..port),true,"")
        end
    elseif scene==field and tag=="Level."..levelName and mode==role then
        if levelName=="Prologue" then
            fieldSeed=require("NativeTravel").outskirts(game,seed,role,dir,token,fieldSeed)
            seed=fieldSeed
        end
        if not hub and #states==1 and role=="host" and (stable==12 or ticks%8==0) then log("ready "..levelName.." "..seed) end
        if #states==2 and other and self~=other and (role=="host" or same(b,pc.AcknowledgedPawn)) then
            if not ranks(pc,states,role,game,seed) then return end
            local m=b.CharacterMovement
            log("local movement "..role.." speed="..m:GetMaxSpeed().." acceleration="..m:GetMaxAcceleration())
            if marked("essence") then essence=require("NativeEssence").new(role,log) end
            live=true
            log(string.format("ready Play %d %d %d",seed,self,other))
        end
    end
end
log("native started "..role)
local stopped
LoopInGameThreadWithDelay(250,function()
    if stopped then return true end
    local ok,done=pcall(tick)
    stopped=not ok or done==true
    if not ok then log("native error "..tostring(done)) return true end
    return done==true
end)
