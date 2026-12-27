-- Disposable return exercise. Give each local bag a distinct marker and
-- compare in-game inventory, return state and the final slot after exit.
do
local given
local function credit(pc,amount,row)
    local bag=pc.ItemStorage
    if not valid(bag) or not same(bag:GetOuter(),pc) then return -1 end
    local t=StaticFindObject("/Game/Gameplay/Inventory/Data/CurrencyItemsData.CurrencyItemsData")
    local h={DataTable=t,RowName=FName(row or "Currency.Gold")}
    local function balance()
        local v={}
        bag:HasItem(h,v,0)
        return v.OutItemCount or v[1] or -1
    end
    if amount and balance()>=0 then
        bag:AddItemToStorage({ItemDataHandle=h,ItemCount=amount,bScaledByRandomComponent=true,bShowNotification=true},3,{},0)
    end
    return balance()
end
local function fire(pc,n)
    local before=pc.Pawn:GetWitchfireStacks()
    local after=credit(pc,n,"Currency.Witchfire.Volatile")
    log("home fire before="..before.." after="..after.." stacks="..pc.Pawn:GetWitchfireStacks())
end
-- Script one kill per player and let the real game generate any essence.
-- Never give currency directly on this route.
local sequence,last=0,nil
local function hunt(pc,dt)
    if departure then return true end
    local b=pc.Pawn
    local remote=role=="host" and valid(peer) and peer:GetWitchfireStacks() or -1
    local snapshot=b:GetWitchfireStacks().." remote="..remote
    if last~=snapshot then last=snapshot log("hunt balance="..snapshot) end
    if role~="host" or not valid(peer) or sequence>=2 or dt<6+sequence*11 then return end
    local instigator=sequence==0 and b or peer
    local p=instigator:K2_GetActorLocation()
    local target,range=nil,85000
    for _,e in ipairs(FindAllOf("DimensionCharacter") or {}) do
        if valid(e) and e:HasAuthority() and e.bReplicates and class(e)~=body and e:GetHealth()>0 and
            e:GetFullName():find(" /Game/Maps/"..levelName.."/",1,true) and class(e:GetController())=="DimensionAIController_C"
            and e:CanTakeDamage() then
            local q=e:K2_GetActorLocation()
            local d=math.sqrt((p.X-q.X)^2+(p.Y-q.Y)^2+(p.Z-q.Z)^2)
            if d<range then target,range=e,d end
        end
    end
    if not target then return end
    sequence=sequence+1
    -- Keep the target clear of both players and the portal. An overlap
    -- or impact can displace the party and rightly invalidate the vote.
    target:K2_SetActorLocation({X=p.X+1650,Y=p.Y-650,Z=p.Z+95},false,{},true)
    local lib=StaticFindObject("/Script/Astro2.Default__DimensionDamageLibrary")
    local data={Damage=target:GetMaxHealth()*4,DamageType=1,DamageApplyPolicy=4,CustomDamageMultiplier=1.0}
    lib:ApplyDamage(target,{Instigator=instigator,DamageCauser=instigator,DamageObject=instigator},
        data,0.0,{Instigator=instigator,NetExecutionPolicy=3,InitialNetRole=3},true)
    log("hunt hit "..sequence.." defeated="..tostring(not valid(target) or target:GetHealth()<=0))
end
local function run()
    if not playing or not (marked("home") or marked("loot") or marked("hunt")) then return false end
    local dt=os.time()-playing
    if dt<5 then return false end
    local w=ue.GetWorld()
    if not valid(w) then return false end
    local pc=gs:GetPlayerController(w,0)
    local m=(FindAllOf("DimensionGameLoopSubsystem") or {})[1]
    if not valid(pc) or not valid(m) or not valid(pc.Pawn) or class(pc.Pawn)~=body then return false end
    if levelName=="Tower" and not given then
        for _,site in ipairs(FindAllOf("ExtractionSite_C") or {}) do
            local a=valid(site) and site.ExtractionPortal
            if valid(a) then
                local p=a:K2_GetActorLocation()
                local z=valid(site.ExtractionVolume) and site.ExtractionVolume:IsOverlappingActor(pc.Pawn)
                log("island arch "..a:GetFName():ToString().." open="..tostring(a.IsOpen).." active="..tostring(site.IsActive).." inside="..tostring(z).." pos="..math.floor(p.X).."/"..math.floor(p.Y).."/"..math.floor(p.Z))
            end
        end
    end
    if marked("hunt") then given=true return hunt(pc,dt) end
    local level={TagName=FName("Level."..levelName)}
    if given then return true end
    given=true
    local function reportStats(label,b)
        local m=b:GetPlayerAttributeComponent()
        if valid(m) then log("stats "..label.." level="..m:GetPlayerLevel().." health="..b:GetMaxHealth().." current="..b:GetHealth()) end
    end
    reportStats("own",pc.Pawn)
    if valid(peer) then reportStats("other",peer) end
    log("home starting gold="..credit(pc).." wins="..m:GetLevelExtractionsCount(level))
    if marked("loot") then
        if role=="host" then log("home marker="..credit(pc,2)) end
        return true
    end
    if role=="host" then
        fire(peer:GetController(),73)
        log("home starting remote="..credit(peer:GetController()))
        log("home remote grant="..credit(peer:GetController(),3))
        for _,s in ipairs(FindAllOf("ExtractionSite_C") or {}) do
            local a=valid(s) and s.ExtractionPortal
            if valid(a) and a:GetFName():ToString()=="BP_ExtractionSitePortal_FishermenVillage" then
                log("home check open="..tostring(a.IsOpen).." site="..tostring(s.PortalOpen).." canClose="..tostring(s.CanClose).." closedIn="..tostring(s.TimeToClose).." unsafe="..tostring(s.HasEnemiesIn))
            end
        end
    end
    fire(pc,role=="host" and 121 or 73)
    log("home credited gold="..credit(pc,role=="host" and 5 or 3))
    return true
end
LoopInGameThreadWithDelay(300,function()
    local ok,done=pcall(run)
    if not ok then log("home error "..tostring(done)) return true end
    return done
end)
end
