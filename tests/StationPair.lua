-- Compiled into the private two-window exercise only. Reuse the game's
-- own interaction, binding and selector checks from the station exercise.
do
    if hub then
        local observed,active,ticks=false,nil,0
        local function examine()
            for _,c in ipairs(FindAllOf("DimensionInteractionComponent") or {}) do
                local a=valid(c) and c:GetOwner()
                if valid(a) and (class(a)=="BP_BaseClassSelection_C" or class(a)=="BP_LevelSelectStation_C" or
                    class(a)=="BP_LevelChangeInteraction_C" or class(a)=="BP_StatsStation_C") then
                    log("station "..class(a).." visible="..tostring(c.bInteractionVisible).." enabled="..tostring(c.bInteractionEnabled))
                end
            end
            if marked("guestnote") then active={note=true}
            elseif marked("guestchart") then active={chart=role=="guest",guestChart=true}
            elseif role=="host" then active={chart=marked("chart")} end
        end
        local function survey()
            if playing and os.getenv("WITCHFIRE_TRIAL_LEVEL")=="paired" and os.time()-playing<8 then return end
            if not playing or observed and not active then return end
            ticks=ticks+1
            if not observed then
                if ticks>160 then return true end
                if not marked("station") and not marked("journey") and not marked("chart") and not marked("guestchart") and not marked("guestnote") then return end
            end
            local w=ue.GetWorld()
            local pc=valid(w) and gs:GetPlayerController(w,0)
            if not valid(pc) or not valid(pc.Pawn) or not pc.Pawn:IsLocallyControlled() or
                not marked("play") or marked("closing") then return true end
            if not observed then
                observed=true
                examine()
                if not active then return true end
            end
            if active.note then
                station.placeGuest(active,pc,peer,role=="host",log)
                return
            end
            if active.guestChart then
                if role=="host" and outgoing.story%4~=1 then
                    station.placeGuest(active,pc,peer,true,log)
                    return
                elseif role=="guest" then
                    if not active.chart then return true end
                    if not active.binding and not station.placeGuest(active,pc,peer,false,log) then return end
                    if not active.binding then
                        local packet=poll(gs:GetRealTimeSeconds(w))
                        if packet and packet.story%4==2 then
                            active.binding=active.tick or 0
                            log("chart binding E")
                        else return end
                    end
                end
            end
            if active.chart and active.binding then
                local key=pc:IsInputKeyDown({KeyName=FName("E")}) or pc:IsInputKeyDown({KeyName=FName("F")})
                if key~=active.pressed then
                    active.pressed=key
                    log("chart input "..tostring(key).." cursor="..tostring(pc.bShowMouseCursor)..
                        " enabled="..tostring(gs:GetGameInstance(w):IsGlobalInputEnabled()))
                end
                -- Leave the interaction alone after placement. Polling the
                -- activation check again here can interrupt a held key.
                if os.time()-playing<34 then return end
            end
            station.observe(active,pc,pc.Pawn,log,bindings)
            if active.closed and active.tick%16==0 then
                local gun=pc.Pawn:GetWeapon()
                local gi=gs:GetGameInstance(w)
                local state="station closed input="..tostring(gi:IsGlobalInputEnabled()).." cursor="..tostring(pc.bShowMouseCursor)..
                    " move="..tostring(not pc:IsMoveInputIgnored()).." look="..tostring(not pc:IsLookInputIgnored())..
                    " idle="..tostring(valid(gun) and gun:IsIdle()).." equipped="..tostring(valid(gun) and gun:IsEquipped())
                if state~=active.held then active.held=state log(state) end
            end
            return active.tick>480
        end
        LoopInGameThreadWithDelay(60,function()
            local ok,finished=pcall(survey)
            if not ok then log("station failed "..tostring(finished)) return true end
            return finished==true
        end)
    end
end
-- Developer-only two-game rehearsal on fresh characters. The regular
-- station and portal flow still runs. Use the game's own eligibility,
-- project and claim functions. Never inject items or modify a save here.
do
if os.getenv("WITCHFIRE_TRIAL_RESEARCH")=="1" then
    local checked,last
    local function trial()
        if checked or not playing or not marked("play") or marked("closing") then return end
        local t=os.time()-playing
        if t<2 or t==last then return end
        last=t
        local pc=gs:GetPlayerController(ue.GetWorld(),0)
        local r=FindFirstOf("DimensionResearchSubsystem")
        if not valid(r) or not valid(pc) or not same(r.CachedPlayerController,pc)
            or not valid(pc.Pawn) or not pc.Pawn:IsLocallyControlled() then
            if t>=5 then error("missing local researcher") end
            return
        end
        local table=r.ResearchProjectsDataTable
        local kind=role=="host" and "Shotgun.Medium" or "AutoRifle.Heavy"
        local other=role=="guest" and "Shotgun.Medium" or "AutoRifle.Heavy"
        local p={DataTable=table,RowName=FName("Research.Weapon."..kind)}
        local q={DataTable=table,RowName=FName("Research.Weapon."..other)}
        assert(not r:IsResearchInProgress(q) and not r:IsResearchClaimed(q) and not r:IsResearchCompleted(q),"foreign project")
        local replay=os.getenv("WITCHFIRE_TRIAL_CLAIMS")=="1"
        if hub and marked("journey") and not replay then
            assert(#r.CurrentProjects==0 and not r:IsResearchHidden(p) and r:CanStartResearch(p,{}),"cannot start")
            r:StartResearch(p)
            assert(r:IsResearchInProgress(p) and #r.CurrentProjects==1 and not r:CanStartResearch(p,{}),"repeatable start")
            log("study started "..kind.." required="..r:GetProjectRequiredTimeUnits(p))
            checked=true
        elseif replay and levelName=="Prologue" then
            assert(r:IsResearchClaimed(p) and not r:CanClaimResearch(p,{}) and #r.CurrentProjects==0,"claim lost on second departure")
            log("study retained "..kind.." claimed=true")
            checked=true
        elseif levelName=="Prologue" then
            assert(#r.CurrentProjects==1,"missing expedition project")
            local n=r:GetProjectCurrentTimeUnits(p)
            if t<=4 or t==8 then
                log("study field "..kind.." units="..n.." remaining="..r:GetProjectRemainingTimeUnits(p).." canProgress="..tostring(r:CanProgressResearch()))
            end
            if t>=8 then
                checked=true
                -- This test deliberately advances research time in the field.
                -- A full natural time cycle still requires a separate check.
                local remaining=r:GetProjectRemainingTimeUnits(p)
                if remaining>0 and remaining<=20 and r:CanProgressResearch() then
                    r:ProgressResearch(remaining,"Local study trial")
                end
                log("study progressed "..kind.." from="..n.." to="..r:GetProjectCurrentTimeUnits(p).." complete="..tostring(r:IsResearchCompleted(p)))
            end
        elseif hub and t>=7 then
            checked=true
            log("study regroup "..kind.." units="..r:GetProjectCurrentTimeUnits(p).." count="..#r.CurrentProjects.." complete="..tostring(r:IsResearchCompleted(p)))
            if r:CanClaimResearch(p,{}) then
                r:ClaimResearch(p)
                local bag=pc.ItemStorage
                local item=StaticFindObject("/Game/Gameplay/Inventory/Data/Weapons/"..(role=="host" and "ShotgunsItemData.ShotgunsItemData" or "AutoRiflesItemData.AutoRiflesItemData"))
                local acquired=bag:HasItem({DataTable=item,RowName=FName(kind..".Common")},{},0)
                log("study claim "..kind.." recorded="..tostring(r:IsResearchClaimed(p)).." duplicate="..tostring(r:CanClaimResearch(p,{})).." item="..tostring(acquired))
                if replay then
                    local info=table:FindRow("Research.Weapon."..kind)
                    if info then
                        local rewards=info.Rewards
                        log("study definition "..kind.." items="..#rewards.RewardsItems.." keys="..#rewards.ProgressManagerRequests.." batch="..rewards.RewardItemBatchHandle.RowName:ToString())
                    end
                    -- Try the same widget action a player makes after a claim.
                    -- Do not add an item, alter a price or change any unlock.
                    local controllers=FindAllOf("DimensionInventoryWidgetController2") or {}
                    local control
                    for _,o in ipairs(controllers) do
                        if valid(o) and same(o:GetOuter(),pc) then assert(not control) control=o end
                    end
                    local h={DataTable=item,RowName=FName(kind..".Common")}
                    local inv=pc.Pawn:GetInventoryComponent()
                    local tag={TagName=FName("Type.Item.Weapon")}
                    if control and same(bag:GetOuter(),pc) and same(inv:GetItemStorage(),bag)
                        and r:IsResearchClaimed(p) and not r:CanClaimResearch(p,{})
                        and not valid(inv:GetSecondaryWeapon()) and bag:GetEquippedItemSlotID(tag,1)==-1
                        and bag:IsItemHandleAllowedAtSlot(h,1) then
                        control:EquipItemHandle(h,1)
                        log("study equip "..kind.." stored="..tostring(bag:HasItem(h,{},0)).." slot="..bag:GetEquippedItemSlotID(tag,1).." live="..class(inv:GetSecondaryWeapon()))
                    else log("study equip unavailable "..kind) end
                end
            end
        end
    end
    LoopInGameThreadWithDelay(200,function()
        if checked then return true end
        local ok,msg=pcall(trial)
        if not ok then log("study error "..tostring(msg)) checked=true end
        return checked==true
    end)
end
end
