-- Exercise the server claim logic against inert drops and two native slots.
local function yes() return true end
local function no() return false end
local function object(name)
    local o={IsValid=yes}
    function o:GetAddress() return self end
    function o:GetClass() return {GetFName=function() return {ToString=function() return name end} end} end
    function o:K2_GetActorLocation() return {X=0,Y=0,Z=0} end
    return o
end
local id=1
local drop=object("AmmoDrop_C")
function drop:GetFullName() return "AmmoDrop_C /Game/Maps/Village/Test."..id end
function drop:GetRemainingTimeToLive() return 50 end
local msgs={}
local b,c,inv=object(),object(),object()
c.Pawn,b.HasAuthority,b.IsLocallyControlled=b,yes,no
function b:GetController() return c end
function b:GetHealth() return 1 end
function b:GetInventoryComponent() return inv end
function b:GetWeapon() return self.current end
function c:ClientMessage(msg) msgs[#msgs+1]=msg end
inv.IsWeaponIndexValid=yes
local function make(name,total)
    local g=object("BP_HandCannon_"..name.."_C")
    local ammo=object("DimensionAmmoAttribSet")
    ammo.CurrentAmmo,ammo.CurrentAmmoInClip=total,4
    g.HasAuthority,g.MyPawn,g.IsEquipped=yes,b,yes
    g.AbilitySystem=object()
    g.AbilitySystem.SpawnedAttributes={ForEach=function(_,f) f(1,{get=function() return ammo end}) end}
    function g:GetOwner() return b end
    function g:GetCurrentAmmo() return ammo.CurrentAmmo end
    function g:GetMaxAmmo() return 90 end
    function g:GetCurrentAmmoInClip() return ammo.CurrentAmmoInClip end
    function g:ForceNetUpdate() self.updated=(self.updated or 0)+1 end
    return g
end
local primary,secondary=make("Medium",60),make("Heavy",87)
function inv:GetPrimaryWeapon() return primary end
function inv:GetSecondaryWeapon() return secondary end
local bag=object()
c.ItemStorage=bag
inv.IsWeaponSlotEnabled=yes
function inv:GetItemStorage() return bag end
function bag:GetOuter() return c end
function bag:GetEquippedItemSlotID(_,slot) return slot+5 end
function bag:GetItemInstance(i) if i==5 then return primary elseif i==6 then return secondary end end
function FindAllOf(name) assert(name=="DimensionItemDrop") return {drop} end
function FName(n) return n end
local originalRequire=require
function require(key)
    if key=="NativeEquipment" then return dofile("src/NativeEquipment.lua") end
    if key=="NativeLoot" then return {describe=function() return 7,"ammo" end} end
    if key=="NativeManifest" then return {new=function() return {observe=yes,update=yes} end} end
    if key=="NativeExit" then return {gold=function() return 0 end} end
    assert(key=="NativeRoutes")
    return {}
end
local ammo=dofile("src/NativeAmmo.lua").new("host",nil,nil,function() end)
local time=0
local function tick(request,reported,accepted)
    time=time+1
    ammo({},b,{patient=0,progress=0,accepted=accepted},{collect=request,weapon=reported},time)
end
b.current,inv.CurrentWeaponIndex=secondary,1
tick(0,3,3)
tick(1,1,3)
tick(0,3,0)
tick(1,3,0)
assert(not secondary.updated and not primary.updated)
tick(0,3,3)
tick(1,3,3)
assert(secondary:GetCurrentAmmo()==90 and secondary:GetCurrentAmmoInClip()==4)
assert(primary:GetCurrentAmmo()==67 and primary:GetCurrentAmmoInClip()==4)
tick(0,1,1)
b.current,inv.CurrentWeaponIndex=primary,0
tick(1,1,1)
assert(primary.updated==1 and secondary.updated==1)
id=2
tick(0,1,1)
tick(2,1,1)
assert(primary:GetCurrentAmmo()==74 and secondary.updated==1)
-- The held gun is full, so only the correctly stowed primary can gain.
b.current,inv.CurrentWeaponIndex=secondary,1
id=3
tick(0,3,3)
function bag:GetOuter() return object() end
tick(3,3,3)
assert(primary:GetCurrentAmmo()==74 and secondary.updated==1)
function bag:GetOuter() return c end
tick(0,3,3)
tick(3,3,3)
tick(0,3,3)
tick(3,3,3)
assert(primary:GetCurrentAmmo()==81 and primary.updated==3 and secondary.updated==1)
local results=table.concat(msgs," ")
assert(results:find("got 1 10") and results:find("got 2 7") and results:find("full 3 0") and results:find("got 3 7"))
require=originalRequire
print("PASS held and stowed reserves, full clip, stale selection, mismatched bag, cap and replay")
