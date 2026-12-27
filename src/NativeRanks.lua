-- The host's copy of a guest starts from the listen server's stats.
-- Match only purchased ranks once at spawn. Effects and modifiers stay live.
local Ranks={}
local function valid(o) return o and o:IsValid() end
local function same(a,b) return valid(a) and valid(b) and a:GetAddress()==b:GetAddress() end
local keys={"FleshLevel","MindLevel","BloodLevel","WitcheryLevel","ArsenalLevel","FaithLevel"}
local function read(dir,token)
    local f=assert(io.open(dir.."guest.ranks","rb"))
    local s=f:read(80)
    f:close()
    assert(s and s:sub(1,33)==token.." ","wrong rank session")
    local nums={s:sub(34):match("^(%d+),(%d+),(%d+),(%d+),(%d+),(%d+)!$")}
    assert(#nums==6,"invalid ranks")
    local expected={}
    for i,k in ipairs(keys) do
        local n=tonumber(nums[i])
        assert(n<=100,"invalid rank")
        expected[k]=n
    end
    return expected
end
local function stats(b)
    local a=b:GetDimensionAbilitySystemComponent()
    if not valid(a) then return end
    local obj
    a.SpawnedAttributes:ForEach(function(_,entry)
        local t=entry:get()
        if valid(t) and t:GetClass():GetFName():ToString()=="DimensionPlayerAttribSet" then
            assert(not obj,"ambiguous player stats")
            obj=t
        end
    end)
    return obj,a
end
local function snapshot(s)
    local t={}
    for _,k in ipairs(keys) do t[#t+1]=s[k] end
    return table.concat(t,",")
end
-- Read ranks from this controller's own live attribute set. At home
-- the game may persist the new PlayerLevel without the purchased point.
function Ranks.atHome(pc)
    local b=pc.Pawn
    if not valid(b) or not b:IsLocallyControlled() or not same(b:GetController(),pc) then return end
    local s=stats(b)
    local m=b:GetPlayerAttributeComponent()
    if not s or not valid(m) or not same(m:GetOwner(),b) or m:HasAnyAttributeUpdates() then return end
    local out={level=1,owner=b:GetAddress()}
    for i,k in ipairs(keys) do
        local n=s[k]
        if not n or n<0 or n>100 or n%1~=0 then return end
        out[i]=math.floor(n)
        out.level=out.level+n
    end
    if m:GetPlayerLevel()==out.level then return out,m,s end
end
function Ranks.purchase(pc,before,paid)
    if not before or paid<=0 then return "" end
    local now,m,s=Ranks.atHome(pc)
    if not now or now.owner~=before.owner or now.level<=before.level then return "" end
    for i=1,6 do if now[i]<before[i] then return "" end end
    local cost=0
    for i=before.level,now.level-1 do
        local amount=m:GetAttributeIncreaseWitchfireCost(i,1)
        if not amount or amount<=0 or amount%1~=0 then return "" end
        cost=cost+amount
    end
    if cost~=paid then return "" end
    local points,free,gnosis,progress=s.LevelPoints,s.AvailableLevelPoints,s.GnosisLevel,s.GnosisLevelUpCounter
    if points~=now.level-1 or free~=0 or type(gnosis)~="number" or type(progress)~="number" then return "" end
    if gnosis<0 or progress<0 or gnosis>999 or progress>999 or gnosis%1~=0 or progress%1~=0 then return "" end
    return "R"..table.concat(now,",")..","..math.floor(cost)..","..math.floor(gnosis)..","..math.floor(progress)
end

-- The guest's project list survives travel, but the subsystem can lose
-- the local controller and hide every project. Repair just the missing
-- link. Let the installed game decide costs, visibility and unlocks.
function Ranks.bindResearch(pc,game)
    if not valid(pc) or not valid(pc.Pawn) or pc.Pawn:HasAuthority() or
        not pc.Pawn:IsLocallyControlled() or not same(pc.Pawn:GetController(),pc) or
        not same(pc.AcknowledgedPawn,pc.Pawn) or not valid(pc.ItemStorage) or
        not same(pc.ItemStorage:GetOuter(),pc) then return end
    local inv=pc.Pawn:GetInventoryComponent()
    if not valid(inv) or not same(inv:GetItemStorage(),pc.ItemStorage) then return end
    local list=FindAllOf("DimensionResearchSubsystem") or {}
    local r=list[1]
    if #list~=1 or not valid(r) or not valid(game) or not same(r:GetOuter(),game)
        or valid(r.CachedPlayerController) or not valid(r.ResearchProjectsDataTable)
        or r.ResearchProjectsDataTable:GetFullName()~="DataTable /Game/Gameplay/Research/ResearchProjectsData.ResearchProjectsData" then return end
    r.CachedPlayerController=pc
    return same(r.CachedPlayerController,pc)
end

function Ranks.new(dir,token,log,marked)
    local equip=require("NativeEquipment").new(marked,log)
    local hostGear=require("NativeEquipment").host(marked,log)
    local expected,pass,address,initial,gearWait
    return function(pc,states,role,game,seed)
        local host=role=="host"
        local me=pc.Pawn
        local other
        for _,s in ipairs(states) do
            local p=s.PawnPrivate
            if valid(p) and not same(p,me) and not p:IsLocallyControlled() then other=p end
        end
        if not valid(other) or not valid(me) or not me:IsLocallyControlled() or not same(me:GetController(),pc) then return false end
        local b=host and other or me
        local c=b:GetController()
        if b:HasAuthority()~=host or not valid(c) or not same(c.Pawn,b) or (host and same(c,pc)) then return false end
        local s,a=stats(b)
        local m=b:GetPlayerAttributeComponent()
        if not s or not valid(m) then return false end
        if not expected then expected=read(dir,token) end
        if host then
            local readyHost=hostGear(pc)
            if not equip(pc,b) or not readyHost then return false end
        end
        local _,want=require("NativeEquipment").selection(marked,"secondary")
        if not host and want then
            local gun=require("NativeInventory").second(pc,log)
            if not valid(gun) or gun:GetClass():GetFName():ToString()~=want or gun:GetCurrentAmmo(false)<=0 or gun:GetCurrentAmmoInClip()<=0 then
                gearWait=(gearWait or 0)+1
                assert(gearWait<60,"no confirmed second weapon")
                return false
            end
            if not pass then log("equipment second confirmed "..want) end
        end
        if not pass then
            address,initial=b:GetAddress(),seed
            if host then
                local balance=b:GetWitchfireStacks()
                local full=b:GetHealth()==b:GetMaxHealth()
                local mine=stats(me)
                assert(mine and not same(mine,s) and same(m:GetOwner(),b),"attribute owner")
                local before=snapshot(mine)
                local changed,level=false,1
                for _,k in ipairs(keys) do
                    level=level+expected[k]
                    if expected[k]~=s[k] then changed=true end
                end
                if changed then
                    for _,entry in ipairs(m:GetAllPlayerAttributes()) do
                        assert(entry:type()=="LocalUnrealParam","missing player stat")
                        local attr=entry:get()
                        assert(attr:type()=="UScriptStruct","missing stat handle")
                        local name=a:ToStringAttribute(attr):ToString():match("^Attribute: (%w+),")
                        local n=expected[name]
                        assert(n and n<=m:GetPlayerAttributeMaxValue(),"unsupported stat")
                        if s[name]~=n then
                            m:UpdateAttribute(attr,n-s[name],{},false)
                        end
                    end
                    assert(m:HasAnyAttributeUpdates() and m:GetUpdatedPlayerLevel()==level,"incorrect preview")
                    m:ApplyAttributeUpdates()
                    -- Native level-up also rolls the next expedition seed.
                    -- Keep the active level on the seed already agreed at Base.
                    local tag={TagName=game.CurrentLevelTag.TagName}
                    if tag.TagName:ToString()=="Level.Base" then tag={TagName=FName("Level.Village")} end
                    local out={}
                    game:GetSeedForLevelAsInt(tag,out)
                    if out.OutInitialSeed~=seed then
                        assert(game:SetNewSeed(seed,tag),"could not preserve expedition seed")
                    end
                end
                assert(balance==b:GetWitchfireStacks() and before==snapshot(mine),"other character changed")
                if full and b:GetHealth()>0 and b:GetHealth()<b:GetMaxHealth() then
                    a.SpawnedAttributes:ForEach(function(_,entry)
                        local h=entry:get()
                        if valid(h) and h:GetClass():GetFName():ToString()=="DimensionHealthAttribSet" then
                            if h.Health==b:GetHealth() and h.MaxHealth==b:GetMaxHealth() then h.Health=h.MaxHealth end
                        end
                    end)
                end
                b:ForceNetUpdate()
            end
            pass=0
        end
        assert(address==b:GetAddress(),"player changed during setup")
        assert(initial==seed,"seed changed during setup")
        pass=pass+1
        if pass<6 then return false end
        for _,k in ipairs(keys) do assert(s[k]==expected[k],"incorrect player rank "..k) end
        if not host then
            local ok,bound=pcall(function()
                local gs=require("UEHelpers").GetGameplayStatics()
                return Ranks.bindResearch(pc,gs:GetGameInstance(pc))
            end)
            if not ok then log("research setup unavailable "..tostring(bound))
            elseif bound then log("research guest controller restored") end
        end
        log("ranks ready")
        return true
    end
end
return Ranks
