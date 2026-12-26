-- Appended by the developer-only rehearsal build. No test input or damage
-- is present in the release. Both game instances must be local training roles.
do
local testStage,retried=0,0
local function exercise()
    if role~="host" or not playing or not marked("rehearsal") then return end
    local seconds=os.time()-playing
    local stage=seconds>=96 and 3 or seconds>=63 and 2 or seconds>=48 and 1 or seconds>=44 and 0.5 or 0
    if stage==0 then return end
    if stage<=testStage then
        if stage~=3 or seconds<100+retried*4 or retried>=2 then return end
        retried=retried+1
    end
    local world=ue.GetWorld()
    local pc=gs:GetPlayerController(world,0)
    if not valid(pc) or not valid(peer) or not valid(pc.Pawn) or not pc.Pawn:HasAuthority() then return end
    local enemy
    for _,o in ipairs(FindAllOf("DimensionCharacter") or {}) do
        if valid(o) and o:HasAuthority() and class(o)~=body and o:GetHealth()>0 and
            o:GetFullName():find(" /Game/Maps/Village/",1,true) then enemy=o break end
    end
    if not enemy then return end
    testStage=stage
    local function hit(b)
        if not b:CanRevive() or not b.bCanBeDamaged then return end
        local library=StaticFindObject("/Script/Astro2.Default__DimensionDamageLibrary")
        local actors={Instigator=enemy,DamageCauser=enemy,DamageObject=enemy}
        local data={Damage=stage==0.5 and 8 or b:GetMaxHealth()*4,DamageType=1,DamageApplyPolicy=4,CustomDamageMultiplier=1.0}
        log("fixture hit "..stage.." "..tostring(b:IsLocallyControlled()).." canRevive="..tostring(b:CanRevive()).." damageable="..tostring(b.bCanBeDamaged))
        if stage==1 or stage==2 then
            local ai=enemy:GetController()
            if valid(ai) and ai:IsA("/Script/Astro2.DimensionAIControllerBase") then
                ai:SetEnemy(b)
                log("fixture target "..tostring(same(ai:GetEnemy(),b)))
            end
        end
        library:ApplyDamage(b,actors,data,0.0,{Instigator=enemy,NetExecutionPolicy=3,InitialNetRole=3},true)
        log("fixture after "..stage.." canRevive="..tostring(b:CanRevive()).." hp="..b:GetHealth())
    end
    if stage<=1 or stage==3 then hit(peer) end
    if stage>=2 then hit(pc.Pawn) end
end
LoopInGameThreadWithDelay(150,function()
    local ok,err=pcall(exercise)
    if not ok then log("fixture failed "..tostring(err)) return true end
    return false
end)
end
-- In the local rehearsal only, face across the beach for a final walk
-- after the rescues. Both players turn to compare the starting portal.
do
local turn=0
LoopInGameThreadWithDelay(200,function()
    if turn==2 or not playing or os.time()-playing<75 or not marked("rehearsal") then return false end
    local pc=gs:GetPlayerController(ue.GetWorld(),0)
    if not valid(pc) or not valid(pc.Pawn) or not pc.Pawn:IsLocallyControlled() then return false end
    if turn==0 then
        turn=1
        pc:SetControlRotation({Roll=0,Pitch=0,Yaw=role=="guest" and 68 or -112})
        log("portal walk")
    elseif os.time()-playing>=82 then
        turn=2
        pc:SetControlRotation({Roll=0,Pitch=-1,Yaw=role=="guest" and 172 or 145})
        log("portal look")
    end
    return false
end)
end
-- Exercise installed actors inside the disposable Village only.
do
local opened,placed,drop,location,storyStarted,checked,moved,original,second,earlier
local function items()
    if not playing or not valid(peer) or not marked("rehearsal") then return end
    local t=os.time()-playing
    local pc=gs:GetPlayerController(ue.GetWorld(),0)
    if not valid(pc) or not valid(pc.Pawn) then return end
    if not storyStarted and t>=(role=="guest" and 91 or 29) then
        storyStarted=true
        local name=role=="guest" and "DA_Questline_Elias_PrayerBook" or "DA_Questline_Elias_HealersHouse"
        for _,q in ipairs(FindAllOf("BP_StoryQuestActorBase_C") or {}) do
            local data=q.QuestlineData
            if valid(data) and data:GetFName():ToString()==name then
                local story=FindFirstOf("DimensionStorySubsystem")
                story:ActivateQuestline(data,{})
                log("fixture story "..name.." "..tostring(story:IsQuestlineActive(data)))
                break
            end
        end
    end
    if role~="host" then return end
    if not opened and t>=18 then
        opened=true
        local ch=(FindAllOf("BP_AmmoChest_C") or {})[1]
        if valid(ch) then ch:InteractionSuccess_Implementation(pc,0) end
    end
    if (not placed and t>=34) or (not second and t>=77) then
        local o=(FindAllOf("AmmoDrop_C") or {})[1]
        if placed then second=true earlier=drop end
        placed=true
        if not valid(o) then return end
        local p=peer:K2_GetActorLocation()
        location={X=p.X+95,Y=p.Y,Z=p.Z-45}
        local tr={Translation=location,Scale3D={X=1,Y=1,Z=1},Rotation={X=0,Y=0,Z=0,W=1}}
        drop=gs:BeginDeferredActorSpawnFromClass(pc,o:GetClass(),tr,1,CreateInvalidObject())
        if not valid(drop) then return end
        drop:SetAddReason(o.AddReason)
        gs:FinishSpawningActor(drop,tr)
        drop:SetItems(o.ItemsToDrop)
        log("fixture drop "..drop:GetFullName().." guest="..peer:GetWeapon():GetCurrentAmmo(false))
    end
    if valid(drop) and (t<44 or second and t<79) then drop:K2_SetActorLocation(location,false,{},true) end
    if not checked and t>=46 then
        checked=true
        log("fixture original intact="..tostring(valid(drop) and not drop.bPicked and #drop.ItemsToDrop==1).." guest="..peer:GetWeapon():GetCurrentAmmo(false))
    end
    if t>=79 and not original and valid(drop) and valid(earlier) then
        original=true
        local g=pc.Pawn:GetWeapon()
        g.AbilitySystem.SpawnedAttributes:ForEach(function(_,entry)
            local a=entry:get()
            if valid(a) and a:GetClass():GetFName():ToString()=="DimensionAmmoAttribSet" and a.CurrentAmmo==g:GetCurrentAmmo(false) then
                a.CurrentAmmo=35
            end
        end)
        local before=g:GetCurrentAmmo(false)
        local ok=earlier:PickupDrop(pc.Pawn,{})
        log("fixture guest first "..tostring(ok).." before="..before.." after="..g:GetCurrentAmmo(false))
        -- Collect the next original first, then take the remaining copy
        -- through the other window's E key, after its owner has fired.
        g.AbilitySystem.SpawnedAttributes:ForEach(function(_,entry)
            local a=entry:get()
            if valid(a) and a:GetClass():GetFName():ToString()=="DimensionAmmoAttribSet" then a.CurrentAmmo=35 end
        end)
        local got=drop:PickupDrop(pc.Pawn,{})
        log("fixture host first "..tostring(got).." after="..g:GetCurrentAmmo(false).." other="..peer:GetWeapon():GetCurrentAmmo(false))
    end
    if t>=89 and not moved then
        moved=true
        for _,o in ipairs(FindAllOf("BP_StoryPickup_Base_C") or {}) do
            if valid(o) and o:GetFName():ToString()=="BP_EliasPreyerBook_Pickup_2" then
                local p=o:K2_GetActorLocation()
                log("fixture book "..p.X.." "..p.Y.." "..p.Z)
                peer:K2_SetActorLocation({X=p.X+120,Y=p.Y,Z=p.Z+85},false,{},true)
                break
            end
        end
    end
end
LoopInGameThreadWithDelay(150,function()
    local ok,err=pcall(items)
    if not ok then log("fixture failed "..tostring(err)) return true end
    return false
end)
end
do
local inspected=false
LoopInGameThreadWithDelay(500,function()
    if inspected or not playing or os.time()-playing<12 or not marked("rehearsal") then return false end
    inspected=true
    local ok,err=pcall(function()
        local pc=gs:GetPlayerController(ue.GetWorld(),0)
        local m=FindFirstOf("DimensionBoosterManager")
        log("fixture picker "..m:GetClass():GetFName():ToString().." local="..tostring(same(pc,m.PlayerController) and same(pc.Pawn,m.CachedPlayer)).." canOpen="..tostring(m:CanRequestBoosterPickerSet()).." categories="..tostring(m:CanGenerateRandomCategoriesForSelection(false)))
    end)
    if not ok then log("fixture failed "..tostring(err)) end
    return false
end)
end
