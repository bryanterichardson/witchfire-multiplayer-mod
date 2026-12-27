-- Record the local gun's derived values before joining. No actor references
-- cross travel. The host retains authority for ammunition and damage.
local Weapons={}
local function valid(o) return o and o:IsValid() end
local function same(a,b) return valid(a) and valid(b) and a:GetAddress()==b:GetAddress() end
local function weapon(pc,second)
    local b=valid(pc) and pc.Pawn
    if not valid(b) or not b:IsA("/Script/Astro2.DimensionPlayerCharacter") or not b:IsLocallyControlled() or not same(b:GetController(),pc) or b:GetHealth()<=0 then return end
    local w=second and b:GetInventoryComponent():GetSecondaryWeapon() or b:GetWeapon()
    if second and same(w,b:GetWeapon()) then return end
    if not valid(w) or not valid(w.AbilitySystem) then return end
    if second then
        local bag=pc.ItemStorage
        if not valid(bag) or not same(bag:GetOuter(),pc) or not same(b:GetInventoryComponent():GetItemStorage(),bag) then return end
        local id=bag:GetEquippedItemSlotID({TagName=FName("Type.Item.Weapon")},1)
        if id<0 or not same(w,bag:GetItemInstance(id)) then return end
    elseif not same(w:GetOwner(),b) or not same(w.MyPawn,b) or not w:IsEquipped() then return end
    local a,count=nil,0
    w.AbilitySystem.SpawnedAttributes:ForEach(function(_,entry)
        local obj=entry:get()
        if valid(obj) and obj:GetClass():GetFName():ToString()=="DimensionWeaponAttribSet" then
            a,count=obj,count+1
        end
    end)
    if count==1 then return w,a end
end
local fields={"BaseRange","FalloffRange","CutoffRange","TimeBetweenShots","RateOfFireMultiplier","BurstSize","BurstDelay"}
local function number(v) return type(v)=="number" and v>=0 and v<math.huge end
local function capture(pc,second)
    local w,a=weapon(pc,second)
    if not w or not w:HasAuthority() or not pc.Pawn:HasAuthority() or (not second and not w:IsIdle())
        or w:IsFiring() or w:IsReloading() then return end
    local r={kind=w:GetClass():GetFullName(),mode=w:GetFiringMode(),interval=w:GetActualTimeBetweenShots(),
        range=w:GetMaxRange(),delay=a.AutoReloadDelay,clip=w:GetClipSize(),age=0,ready=0}
    if not number(r.interval) or r.interval==0 or not number(r.range) or r.range==0 or
        not number(r.delay) or not number(r.mode) or not number(r.clip) or r.clip==0 then return end
    for _,k in ipairs(fields) do
        if not number(a[k]) then return end
        r[k]=a[k]
    end
    return r
end
-- A field visit can remove a range bonus that the original gun had in
-- the hub. Require the same gun and timing, then use the host-replicated
-- range components. Never copy a hub bonus into the expedition.
local function close(a,b)
    return math.abs(a-b)<=math.max(0.001,math.abs(b)*0.000001)
end
local function rangeFor(w,a,r)
    if w:GetClass():GetFullName()~=r.kind or w:GetClipSize()~=r.clip then return end
    for _,k in ipairs(fields) do
        if not number(a[k]) then return end
        if k~="BaseRange" and k~="FalloffRange" and a[k]~=r[k] then return end
    end
    if r.BaseRange==a.BaseRange and r.FalloffRange==a.FalloffRange then return r.range end
    if a.BaseRange<=0 or a.FalloffRange<=0 or not close(r.BaseRange+r.FalloffRange+r.CutoffRange,r.range)
        or not close(a.BaseRange-a.FalloffRange,r.BaseRange-r.FalloffRange) then return end
    local value=a.BaseRange+a.FalloffRange+a.CutoffRange
    if number(value) and value>0 then return value end
end

function Weapons.new(log)
    local records,owner={},nil
    local function remember(pc)
        records,owner={},nil
        for _,second in ipairs({false,true}) do
            local r=capture(pc,second)
            if r then
                records[r.kind]=r
                log("weapon recorded "..r.kind.." range="..r.range.." interval="..r.interval.." mode="..r.mode)
            elseif not second then log("weapon missing before travel") end
        end
    end
    local function observe(pc,mode,states)
        if not next(records) then return end
        if mode~="guest" then
            if owner then records={} end
            return
        end
        if not valid(pc) or not valid(pc.Pawn) or #states~=2 then return end
        if owner and owner~=pc:GetAddress() then records={} return end
        owner=pc:GetAddress()
        local gun=pc.Pawn:GetWeapon()
        local r=valid(gun) and records[gun:GetClass():GetFullName()]
        -- A quick switch can stow a new gun before its first idle window.
        -- Keep each record until that exact replica has settled.
        for _,item in pairs(records) do if item~=r then item.ready=0 end end
        if not r then return end
        r.age=r.age+1
        if r.age>100 then log("weapon expired "..r.kind) records[r.kind]=nil return end
        local w,a=weapon(pc)
        if not w or pc.Pawn:HasAuthority() or w:HasAuthority() or w.Role~=1 or not w.bReplicates or not w:IsIdle()
            or w:IsFiring() or w:IsReloading() then r.ready=0 return end
        local range=rangeFor(w,a,r)
        if not range then r.ready=0 return end
        local id=w:GetAddress()
        if r.id~=id or r.base~=a.BaseRange or r.falloff~=a.FalloffRange then
            r.id,r.base,r.falloff,r.ready=id,a.BaseRange,a.FalloffRange,0
        end
        r.ready=r.ready+1
        if r.ready<4 then return end
        records[r.kind]=nil
        if a.MaxRange~=0 or a.ActualTimeBetweenShots~=0 then log("weapon attributes present") return end
        -- On this build the replica has its underlying attributes but both
        -- derived fields stay zero. Rebuild the idle firing state exactly once.
        local oldDelay=a.AutoReloadDelay
        local changed=w:GetFiringMode()~=r.mode
        local ok,err=pcall(function()
            a.MaxRange=range
            a.ActualTimeBetweenShots=r.interval
            if oldDelay==0 then a.AutoReloadDelay=r.delay end
            if changed then w:SetFiringMode(r.mode,0,"CoopInitial") end
            w:RefreshFiringMode()
            assert(w:GetFiringMode()==r.mode and close(w:GetMaxRange(),range) and
                w:GetActualTimeBetweenShots()==r.interval,"gun rejected owner settings")
        end)
        if not ok then
            a.MaxRange,a.ActualTimeBetweenShots,a.AutoReloadDelay=0,0,oldDelay
            if changed then w:RemoveFiringMode("CoopInitial") end
            log("weapon restore refused "..tostring(err))
            return
        end
        -- The guest receives OpticsMultiplier but the local sight cache
        -- remains zero. Aim then divides by zero on alternate frames.
        -- Populate the cache once. Unreal owns zoom and release thereafter.
        local optics=a.OpticsMultiplier
        if w:GetOpticsFOVMultiplier()==0 and number(optics) and optics>=1 and optics<=8 then
            w:CacheOpticsMultiplier(optics)
            log("sights initialized "..optics)
        end
        log("weapon restored "..w:GetFName():ToString().." range="..w:GetMaxRange()..
            " interval="..w:GetActualTimeBetweenShots().." mode="..w:GetFiringMode())
    end
    return remember,observe
end
-- Record one summary per deliberate sight hold. Never drive player input.
function Weapons.measure(log)
    local held,first,count,broken,low,high,last
    return function(pc,now)
        local b=pc.Pawn
        local w=b:GetWeapon()
        if not valid(w) then held=nil return end
        if b:HasTargetingFOV() then
            if not held then
                first,held,count,broken,low,high=now,true,0,0,360,0
            end
            last=now
            if now-first>=0.55 then
                local f=pc.PlayerCameraManager:GetFOVAngle()
                if not (w.WeaponFOV>0 and w.WeaponFOV<180 and f>0 and f<180) then broken=broken+1
                else low=math.min(low,f) high=math.max(high,f) end
                count=count+1
            end
        elseif held and now-last>0.55 then
            if count>=6 then
                log(string.format("sights samples=%d invalid=%d min=%.2f max=%.2f released=%.2f",
                    count,broken,low,high,pc.PlayerCameraManager:GetFOVAngle()))
            end
            held=nil
        end
    end
end
return Weapons
