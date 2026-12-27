-- Appended by the developer-only rehearsal build. No test input or damage
-- is present in the release. Both game instances must be local training roles.
do
local testStage,retried=0,0
local function exercise()
    if role~="host" or not playing then return end
    local gear=marked("gear") and marked("fireguest")
    if not gear and not marked("rehearsal") then return end
    local seconds=os.time()-playing
    local wipe=marked("choices") and 156 or 96
    local stage=seconds>=wipe and 3 or seconds>=63 and 2 or seconds>=48 and 1 or seconds>=44 and 0.5 or 0
    if gear then
        stage=marked("firehost") and 2 or 1
        if stage<=testStage then return end
    end
    if stage==0 then return end
    if stage<=testStage then
        if stage~=3 or seconds<wipe+4+retried*4 or retried>=2 then return end
        retried=retried+1
    end
    local world=ue.GetWorld()
    local pc=gs:GetPlayerController(world,0)
    if not valid(pc) or not valid(peer) or not valid(pc.Pawn) or not pc.Pawn:HasAuthority() then return end
    if gear then
        local b=stage==1 and peer or pc.Pawn
        local gun=b:GetWeapon()
        if not valid(gun) or not same(gun,b:GetInventoryComponent():GetSecondaryWeapon()) or
            not gun:HasAuthority() or not gun:IsEquipped() or gun:GetCurrentAmmoInClip()>=gun:GetClipSize() then return end
        log("fixture held shot "..stage.." "..class(gun).." ammo="..gun:GetCurrentAmmo(false).." firing="..tostring(gun:IsFiring()))
    end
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
        for i,c in ipairs(FindAllOf("BP_AmmoChest_C") or {}) do
            if i==2 then c:SetToArcanaToken() c:InteractionSuccess_Implementation(pc,0) end
            if i==3 then c:SetToRareTreasure() c:InteractionSuccess_Implementation(pc,0) end
        end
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

-- Observe a normal middle-mouse input and the animation it actually
-- starts. Passing requires the same weapon and ammo after re-equipping.
do
local began,record,done
LoopInGameThreadWithDelay(60,function()
    if done then return true end
    if role~="guest" then return true end
    if not playing or not marked("rehearsal") then return false end
    local t=os.time()-playing
    if t<14 then return false end
    if t>25 then return true end
    local pc=gs:GetPlayerController(ue.GetWorld(),0)
    local b=valid(pc) and pc.Pawn
    local g=valid(b) and b:GetWeapon()
    if not valid(g) or not valid(b.Mesh1P) or not valid(g.Mesh1P) then return false end
    local state=table.concat({g:GetAddress(),g:GetCurrentAmmoInClip(),g:GetCurrentAmmo(false)},"/")
    if not record and g:IsIdle() and g:IsEquipped() and g.Mesh1P:IsVisible() then record=state end
    local anim=b.Mesh1P:GetAnimInstance()
    local montage=valid(anim) and anim:GetCurrentActiveMontage()
    if not began and g:IsInAbilityState() and valid(montage) and montage:GetFName():ToString():find("Punch") then
        began=t
        log("fixture punch "..montage:GetFName():ToString())
    elseif began and g:IsIdle() and g:IsEquipped() and g.Mesh1P:IsVisible() and not g.Mesh1P.bHiddenInGame
        and not g.bHidden and state==record and t-began<4 then
        done=true
        log("fixture melee returned weapon intact")
        return true
    end
    return false
end)
end

-- Use installed chest rolls from the disposable session. The ordinary
-- pickup stays in the world until both inventories have been inspected.
do
local chest,spawned,rolled={},{},false
local function trial()
    if not playing or not valid(peer) or not (marked("rehearsal") or marked("loot")) then return end
    local dt=os.time()-playing
    local pc=gs:GetPlayerController(ue.GetWorld(),0)
    if not valid(pc) or not valid(pc.Pawn) then return end
    if marked("loot") and role=="host" and not rolled and dt>=16 then
        rolled=true
        for i,c in ipairs(FindAllOf("BP_AmmoChest_C") or {}) do
            if i==2 then c:SetToArcanaToken() c:InteractionSuccess_Implementation(pc,0) end
            if i==3 then c:SetToRareTreasure() c:InteractionSuccess_Implementation(pc,0) end
        end
    end
    local currency=StaticFindObject("/Game/Gameplay/Inventory/Data/CurrencyItemsData.CurrencyItemsData")
    if not valid(currency) then return end
    for _,entry in ipairs({{"GoldLootDrop_C","Currency.Gold",19,30},{"BoosterToken_LootDrop_C","Currency.BoosterToken",54,62}}) do
        local key=entry[2]
        local h={DataTable=currency,RowName=FName(key)}
        local function total(c)
            local v={}
            c.ItemStorage:HasItem(h,v,0)
            return tostring(v.OutItemCount or v[1])
        end
        if dt>=entry[4] and not chest[key] then
            chest[key]=true
            if role=="host" then
                local x=spawned[key]
                log("fixture personal "..key.." host="..total(pc).." remote="..total(peer:GetController())..
                    " original="..tostring(x and valid(x.actor) and not x.actor.bPicked))
                if marked("loot") and x and valid(x.actor) and not x.actor.bPicked then
                    local picked=x.actor:PickupDrop(pc.Pawn,{})
                    log("home original "..key.." picked="..tostring(picked).." balance="..total(pc))
                end
            else log("fixture personal "..key.." guest="..total(pc)) end
        elseif role=="host" and dt>=entry[3] and dt<entry[4] then
            if not spawned[key] then
                for _,o in ipairs(FindAllOf(entry[1]) or {}) do
                    if valid(o) and not o.IsCursed and not o.bLocked and not o.bPicked and #o.ItemsToDrop==1 then
                        local p=peer:K2_GetActorLocation()
                        local q={X=p.X+170,Y=p.Y,Z=p.Z-30}
                        local tr={Translation=q,Scale3D={X=1,Y=1,Z=1},Rotation={X=0,Y=0,Z=0,W=1}}
                        local x=gs:BeginDeferredActorSpawnFromClass(pc,o:GetClass(),tr,1,CreateInvalidObject())
                        if valid(x) then
                            x:SetAddReason(o.AddReason)
                            gs:FinishSpawningActor(x,tr)
                            x:SetItems(o.ItemsToDrop)
                            spawned[key]={actor=x,p=q}
                            log("fixture personal ready "..key.." "..o:GetClass():GetFullName())
                        end
                        break
                    end
                end
            end
            local x=spawned[key]
            if x and valid(x.actor) then x.actor:K2_SetActorLocation(x.p,false,{},true) end
        end
    end
end
LoopInGameThreadWithDelay(150,function()
    local ok,err=pcall(trial)
    if not ok then log("fixture failed "..tostring(err)) end
    return false
end)
end

-- Only compiled into the disposable local choice trial.
do
local function n(o) return valid(o) and o:GetFName():ToString() or "-" end
local function wave(pc,b,approach)
    local p=b:K2_GetActorLocation()
    local list={}
    for _,o in ipairs(FindAllOf("DimensionCharacter") or {}) do
        if valid(o) and o:HasAuthority() and o.bReplicates and class(o)~=body and o:GetHealth()>0 and
            o:GetFullName():find(" /Game/Maps/Village/",1,true) and class(o:GetController())=="DimensionAIController_C" then
            local q=o:K2_GetActorLocation()
            local d=math.sqrt((p.X-q.X)^2+(p.Y-q.Y)^2+(p.Z-q.Z)^2)
            if d<18000 then list[#list+1]={d=d,o=o} end
        end
    end
    table.sort(list,function(a,b) return a.d<b.d end)
    if #list>0 and approach then
        local q=list[1].o:K2_GetActorLocation()
        b:K2_SetActorLocation({X=q.X-90,Y=q.Y+335,Z=q.Z+95},false,{},true)
        log("fixture approach "..n(list[1].o))
        return
    end
    local lib=StaticFindObject("/Script/Astro2.Default__DimensionDamageLibrary")
    local count=0
    for i=1,math.min(#list,16) do
        local e=list[i].o
        if valid(e) and e:GetHealth()>0 and e:CanTakeDamage() and list[i].d<7600 then
            local data={Damage=e:GetMaxHealth()*4,DamageType=1,DamageApplyPolicy=4,CustomDamageMultiplier=1.0}
            lib:ApplyDamage(e,{Instigator=b,DamageCauser=b,DamageObject=b},data,0.0,{Instigator=b,NetExecutionPolicy=3,InitialNetRole=3},true)
            if not valid(e) or e:GetHealth()<=0 then count=count+1 end
        end
    end
    log("fixture cleanup enemies "..count.."/"..#list)
end

local function actors()
    local result={}
    for _,o in ipairs(FindAllOf("SkullDrop_C") or {}) do
        if valid(o) and o:GetFullName():find(" /Game/Maps/Village/",1,true)
            and not o.bPicked and not o.bLocked and not o.IsCursed and not o.bHidden then result[#result+1]=o end
    end
    return result
end
-- Compare the effect on the actual server pawn with the owner before
-- selection and after each activation. Keep this read-only and local.
local function passiveStats(b,side,dt)
    if not valid(b) then return end
    local values={"health="..b:GetMaxHealth()}
    local ability=b:GetDimensionAbilitySystemComponent()
    if not valid(ability) then return end
    ability.SpawnedAttributes:ForEach(function(_,entry)
        local a=entry:get()
        if not valid(a) then return end
        a:GetClass():ForEachProperty(function(p)
            local name=p:GetFName():ToString()
            if name:lower():find("stamina",1,true) or name=="MovementSpeed" or name=="MaxHealth" then
                local value=a[name]
                if type(value)=="number" then values[#values+1]=name.."="..value end
            end
        end)
    end)
    local w=b:GetWeapon()
    if valid(w) then values[#values+1]="ammo="..w:GetMaxAmmo() end
    table.sort(values)
    log("arcana stats "..side.." "..dt.." "..table.concat(values," "))
end
local protected={}
-- Prefer a measurable benefit if the native roll offers one. Do not
-- reveal extra options, refresh the roll or change the available rows.
local function priority(widget)
    local name=widget.BoosterNameText:GetText():ToString()
    if name=="Health Boost" then return role=="guest" and 3 or 2 end
    if name=="More Stamina" then return role=="guest" and 2 or 3 end
    return 1
end
-- Record the active index after both actions settle. Button text alone
-- can describe a hovered option. Activation and enablement are separate.
local function chosenRows(m,pc)
    for row=1,2 do
        local set=m:GetBoosterSetIDByBoosterPickerSetIndex(row-1)
        for _,widget in ipairs(FindAllOf("WBP_BE_Booster_C") or {}) do
            if valid(widget) and widget:IsVisible() and widget.BoosterSetID==set
                and same(widget:GetOwningPlayer(),pc) then
                local i=widget.BoosterIndex
                if m:IsBoosterActivated(set,i) then
                    log("fixture confirmed row="..row.." index="..i.." enabled="..tostring(m:IsBoosterEnabled(set,i))..
                        " revealed="..tostring(m:IsBoosterRevealed(set,i)).." name="..widget.BoosterNameText:GetText():ToString())
                end
            end
        end
    end
end
-- Optional disposable picker drill. Weight two already available
-- passives across the guest's local pool, including other categories.
-- Leave enough variety for both native sets. Never create a credit,
-- reveal an option or change the sets after the game rolls them.
local focused
local function focusPool(m,pc)
    if focused or role~="guest" or os.getenv("WITCHFIRE_TRIAL_POOL")~="1" then return end
    if not valid(m) or not same(m.PlayerController,pc) or not same(m.CachedPlayer,pc.Pawn)
        or not pc.Pawn:IsLocallyControlled() or pc.Pawn:HasAuthority() then return end
    focused=true
    assert(m:GetBoosterPickerSetsCount()==0 and m:GetAddRowItemCount()==0,"expected fresh picker")
    local t=StaticFindObject("/Game/Gameplay/Inventory/Data/VariaBoosterItemsData.VariaBoosterItemsData")
    local a,b="Booster.Varia.HEALTH_01","Booster.Varia.STAMINA_02"
    local function weight(pool,label)
        local seen={}
        local n,changed=0,0
        pool:ForEach(function(_,ref)
            local h=ref:get()
            if same(t,h.DataTable) then
                seen[h.RowName:ToString()]=true
                n=n+1
            end
        end)
        if n>=10 and seen[a] and seen[b] then
            local k=0
            pool:ForEach(function(_,ref)
                local h=ref:get()
                if not valid(h.DataTable) then return end
                local name=h.RowName:ToString()
                if same(t,h.DataTable) and (name==a or name==b) then return end
                k=k+1
                if k%3~=0 then
                    h.DataTable=t
                    h.RowName=FName(k%3==1 and a or b)
                    changed=changed+1
                end
            end)
        end
        local hits=0
        pool:ForEach(function(_,ref)
            local h=ref:get()
            if same(t,h.DataTable) and (h.RowName:ToString()==a or h.RowName:ToString()==b) then hits=hits+1 end
        end)
        log("fixture passive pool "..label.." eligible="..n.." weighted="..changed.." observed="..hits)
    end
    weight(m.PersistentBoosters,"persistent")
    weight(m.TransientBoosters,"transient")
end
local tick,home,first,second,previous,pressed,preference
local function trial()
    if not playing or not marked("rehearsal") then return end
    local dt=os.time()-playing
    if dt<94 or dt==tick or not marked("choices") then return end
    tick=dt
    local pc=gs:GetPlayerController(ue.GetWorld(),0)
    if not valid(pc) or not valid(pc.Pawn) then return end
    local b=pc.Pawn
    -- Only the scripted choices drill enters this branch. Both rescues
    -- precede this window. Restore damage before the scheduled team wipe.
    if role=="host" then
        for _,p in ipairs({b,peer}) do
            if valid(p) and p:HasAuthority() and p:GetHealth()>0 then
                local key=p:GetAddress()
                if dt<153 and p.bCanBeDamaged then
                    p.bCanBeDamaged=false
                    protected[key]=true
                    log("fixture choice pause incoming damage")
                elseif dt>=153 and protected[key] then
                    p.bCanBeDamaged=true
                    protected[key]=nil
                    log("fixture choice restore incoming damage")
                end
            end
        end
    end
    local m=FindFirstOf("DimensionBoosterManager")
    if dt<100 then focusPool(m,pc) end
    local w=pc:GetHUD().MenuMasterWidget.BoosterPickerScreenWidget
    local list=actors()
    local p=b:K2_GetActorLocation()
    local near=100000
    for _,o in ipairs(list) do
        local q=o:K2_GetActorLocation()
        near=math.min(near,math.floor(math.sqrt((q.X-p.X)^2+(q.Y-p.Y)^2+(q.Z-p.Z)^2)))
    end
    local status="count="..#list.." near="..math.floor(near/25).." stock="..m:GetAddRowItemCount().." rows="..m:GetBoosterPickerSetsCount()..
        " index="..m:GetNextAvailableBoosterPickerIndex().." local="..tostring(same(m.CachedPlayer,b) and same(m.PlayerController,pc))..
        " visible="..tostring(w.ScreenVisibile).." editable="..tostring(w.OpenedAsEditable).." popup="..n(w.Popup).." active="..m:GetBoosterPickerRowCountWithActiveBoosters()
    if status~=previous then log("fixture choice "..status) previous=status end
    if role=="host" then
        if not home then
            home={X=p.X,Y=p.Y,Z=p.Z}
            peer:K2_SetActorLocation({X=p.X+165,Y=p.Y,Z=p.Z},false,{},true)
        end
        if dt<114 and #list<2 then wave(pc,b,(dt-94)%5==0) end
        if dt>=114 and not first then
            b:K2_SetActorLocation(home,false,{},true)
            if #list==0 then return end
            first=list[1]
            second=list[2]
            local q=peer:K2_GetActorLocation()
            first:K2_SetActorLocation({X=q.X+90,Y=q.Y,Z=q.Z-20},false,{},true)
            first:ForceNetUpdate()
            log("fixture crystal "..n(first).." second="..n(second))
        end
        if dt==118 and valid(first) then log("fixture arcana absorb") end
        if dt==124 and valid(second) then
            second:K2_SetActorLocation({X=home.X-95,Y=home.Y,Z=home.Z-20},false,{},true)
            second:ForceNetUpdate()
        end
        if dt==126 and valid(second) then log("fixture arcana host "..tostring(second:PickupDrop(b,{}))) end
        if dt==130 then log("fixture arcana choose") end
    end

    if dt==135 or dt==141 or dt==145 or dt==151 or dt==154 then
        passiveStats(b,"owner",dt)
        if role=="host" then passiveStats(peer,"server",dt) end
    end
    if dt==136 or dt==140 or dt==144 then
        local ready=m:GetBoosterPickerSetsCount()
        log("fixture arcana loaded "..tostring(not w.BoosterSetLoadingInProgress).." rows="..ready)
        for i=0,ready-1 do
            local set=m:GetBoosterSetIDByBoosterPickerSetIndex(i)
            local count=0
            for j=0,2 do
                if m:IsBoosterRevealed(set,j) then count=count+1 end
            end
            log("fixture arcana set "..set.." revealed="..count.." limit="..m.RevealCountPerBoosterPickerSet)
        end
    end
    if dt==136 or dt==139 or dt==142 or dt==145 then
        if m:GetBoosterPickerSetsCount()==0 then return end
        local set=m:GetBoosterSetIDByBoosterPickerSetIndex(0)
        for _,widget in ipairs(FindAllOf("WBP_BE_Booster_C") or {}) do
            if valid(widget) and widget:IsVisible() and widget.BoosterSetID==set then
                local i=widget.BoosterIndex
                local can=m:CanActivateBooster(set,i,true)
                if dt==136 and can then
                    local score=priority(widget)
                    if not pressed or score>preference or score==preference and
                        (role=="host" and i<pressed or role=="guest" and i>pressed) then
                        pressed,preference=i,score
                    end
                end
                log("fixture option "..dt.." "..tostring(i).." revealed="..tostring(widget.Revealed).." can="..tostring(can)..
                    " selected="..tostring(widget.Activated).." active="..tostring(m:IsBoosterActivated(set,i)).." name="..widget.BoosterNameText:GetText():ToString())
                if dt==139 and i==pressed and can then
                    w:OnBoosterHovered(widget)
                    log("fixture arcana hover "..i)
                end
                if dt==142 and i==pressed and can then
                    m:ActivateBooster(set,i,true)
                    log("fixture arcana select "..i)
                end
            end
        end
    end
    if dt==146 and m:GetBoosterPickerSetsCount()==2 then
        local set=m:GetBoosterSetIDByBoosterPickerSetIndex(1)
        local a=w.ActionsWidget
        local chosen
        for _,widget in ipairs(FindAllOf("WBP_BE_Booster_C") or {}) do
            if valid(widget) and widget:IsVisible() and widget.BoosterSetID==set and m:CanActivateBooster(set,widget.BoosterIndex,true) then
                if not chosen or priority(widget)>priority(chosen) then chosen=widget end
            end
        end
        if chosen then
            a:EnableActionsForBooster(chosen)
            log("fixture arcana button "..a.Action1Text:GetText():ToString().." choice="..chosen.BoosterIndex.." "..chosen.BoosterNameText:GetText():ToString())
            a:OnAction1Triggered()
        end
    end
    if dt==148 then
        log("fixture arcana end active="..m:GetBoosterPickerRowCountWithActiveBoosters())
        if m:GetBoosterPickerSetsCount()==2 then chosenRows(m,pc) end
    end
    if dt==149 and w.ScreenVisibile then pc:CloseMenuWindow() end
end
LoopInGameThreadWithDelay(200,function()
    local ok,err=pcall(trial)
    if not ok then log("fixture choice error "..tostring(err)) end
    return false
end)
end
-- Rehearsal only. Script two already-paid decisions, with two other
-- visible but unchosen options. Use the real link, native data tables,
-- actors and server ability system. No crystal or menu coverage here.
do
if os.getenv("WITCHFIRE_TRIAL_PASSIVES")=="1" then
    local sync=require("NativeArcana").new(role,log)
    local function ref(value) return {get=function() return value end} end
    local function active(_,row,index) return row==20+index end
    local function yes() return true end
    local function no() return false end
    local picker={
        IsValid=yes,IsValidBoosterSetID=yes,IsBoosterSetPendingLoad=no,IsBoosterSetCorrupted=no,
        IsBoosterEnabled=yes,IsBoosterRevealed=yes,IsBoosterActivated=active,
        GetBoosterSetIDByBoosterPickerSetIndex=function(_,i) return 20+i end,
        GetBoosterPickerSetsCount=function() return 2 end,
        GetBoosterPickerRowCountWithActiveBoosters=function() return 2 end,
    }
    local function visit(_,cb)
        local data=StaticFindObject("/Game/Gameplay/Inventory/Data/VariaBoosterItemsData.VariaBoosterItemsData")
        assert(valid(data),"missing Arcana item table")
        for i,name in ipairs({"HEALTH_01","STAMINA_02"}) do
            cb(i,ref({DataTable=data,RowName=FName("Booster.Varia."..name)}))
        end
    end
    picker.BoosterSetsMap={ForEach=function(_,cb)
        for id=20,21 do cb(ref(id),ref({bBoosterPickerSet=true,Boosters={ForEach=visit}})) end
    end}
    local function sample(body,side,phase)
        local base
        body:GetDimensionAbilitySystemComponent().SpawnedAttributes:ForEach(function(_,entry)
            local obj=entry:get()
            if valid(obj) then
                obj:GetClass():ForEachProperty(function(p)
                    if p:GetFName():ToString()=="MaxBaseStamina" then base=obj.MaxBaseStamina end
                end)
            end
        end)
        log("passive test "..side.." "..phase.." health="..body:GetMaxHealth().." stamina="..base)
    end
    local before
    local function drill()
        if not playing or not marked("gear") or not valid(peer) then return end
        local world=ue.GetWorld()
        local pc=gs:GetPlayerController(world,0)
        local dt=os.time()-playing
        if dt<3 then return end
        if not before then
            before=true
            sample(pc.Pawn,"own","before")
            if role=="host" then sample(peer,"remote","before") end
        end
        if dt<7 then return end
        local now=gs:GetRealTimeSeconds(world)
        local packet=poll(now)
        if packet then
            picker.CachedPlayer,picker.PlayerController=pc.Pawn,pc
            -- The server must hold back the second effect until credit 2.
            sync(pc,peer,outgoing,packet,dt<13 and role=="host" and 1 or 2,now,picker)
        end
        if dt>=25 then
            sample(pc.Pawn,"own","after")
            if role=="host" then sample(peer,"remote","after") end
            return true
        end
    end
    local finished=false
    LoopInGameThreadWithDelay(175,function()
        if finished then return true end
        local ok,done=pcall(drill)
        if not ok then log("passive test error "..tostring(done)) end
        finished=not ok or done==true
        return finished
    end)
end
end
