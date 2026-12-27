-- Owner and replica actors from separate maps. No game files or network.
local Weapons=dofile("src/NativeWeapons.lua")
local id=0
local function yes() return true end
local function no() return false end
local function actor()
    id=id+1
    local o={id=id,IsValid=yes}
    function o:GetAddress() return self.id end
    return o
end
local function pair(authority)
    local pc,b,inv,bag=actor(),actor(),actor(),actor()
    pc.Pawn,pc.ItemStorage=b,bag
    function b:GetController() return pc end
    function b:GetInventoryComponent() return inv end
    function b:GetWeapon() return self.current end
    function b:GetHealth() return 40 end
    function inv:GetItemStorage() return bag end
    function inv:GetSecondaryWeapon() return b.secondary end
    function bag:GetOuter() return pc end
    function bag:GetEquippedItemSlotID(tag,slot) assert(slot==1) return 6 end
    function bag:GetItemInstance(slot) assert(slot==6) return b.secondary end
    b.IsLocallyControlled,b.IsA,b.HasAuthority=yes,yes,authority and yes or no
    local function gun(kind,rate)
        local g,a=actor(),actor()
        g.MyPawn,g.AbilitySystem,g.HasAuthority,g.IsIdle,g.IsEquipped=b,actor(),b.HasAuthority,yes,yes
        g.bReplicates,g.Role,g.IsFiring,g.IsReloading=true,authority and 3 or 1,no,no
        a.TimeBetweenShots,a.AutoReloadDelay,a.RateOfFireMultiplier=rate,2,1
        a.BurstSize,a.BurstDelay,a.OpticsMultiplier=1,0,2
        a.BaseRange,a.FalloffRange,a.CutoffRange=750,500,100
        a.ActualTimeBetweenShots,a.MaxRange=authority and rate or 0,authority and 1350 or 0
        g.AbilitySystem.SpawnedAttributes={ForEach=function(_,f) f(1,{get=function() return a end}) end}
        function a:GetClass() return {GetFName=function() return {ToString=function() return "DimensionWeaponAttribSet" end} end} end
        function g:GetClass() return {GetFullName=function() return kind end} end
        function g:GetFName() return {ToString=function() return kind end} end
        function g:GetOwner() return b end
        function g:GetFiringMode() return 1 end
        function g:GetActualTimeBetweenShots() return a.ActualTimeBetweenShots end
        function g:GetMaxRange() return a.MaxRange end
        function g:GetClipSize() return 6 end
        function g:RefreshFiringMode() self.refresh=(self.refresh or 0)+1 end
        function g:GetOpticsFOVMultiplier() return self.optics or 0 end
        function g:CacheOpticsMultiplier(m) self.optics=m end
        return g
    end
    b.primary,b.secondary=gun("Medium",0.32),gun("Heavy",0.6)
    b.current=b.primary
    return pc
end
function FName(v) return v end
local remember,observe=Weapons.new(function() end)
remember(pair(true))
local pc=pair(false)
local b=pc.Pawn
local function select(g,count)
    b.current=g
    for i=1,count do observe(pc,"guest",{1,2}) end
end
select(b.primary,2)
select(b.secondary,2)
select(b.primary,2)
assert(not b.primary.refresh)
select(b.primary,2)
assert(b.primary.refresh==1 and b.primary:GetActualTimeBetweenShots()==0.32)
select(b.secondary,2)
select(b.primary,105)
assert(not b.secondary.refresh)
select(b.secondary,5)
assert(b.secondary.refresh==1 and b.secondary.optics==2 and b.secondary:GetActualTimeBetweenShots()==0.6)
select(b.primary,6)
assert(b.primary.refresh==1 and b.primary:GetMaxRange()==1350)
remember(pair(true))
observe(pc,"guest",{1,2})
local other=pair(false)
for i=1,8 do observe(other,"guest",{1,2}) end
assert(not other.Pawn.primary.refresh)
print("PASS rapid switches, independent timing, sights and controller change")
