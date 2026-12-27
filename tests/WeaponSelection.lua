-- Test the authority decision without a game, files, or transport.
local Equipment=dofile("src/NativeEquipment.lua")
local function yes() return true end
local function no() return false end
local function object()
    local o={IsValid=yes}
    function o:GetAddress() return self end
    return o
end
local pc,b,c,bag,inv=object(),object(),object(),object(),object()
pc.Pawn,pc.ItemStorage=object(),object()
c.Pawn,c.ItemStorage=b,bag
b.HasAuthority,b.IsLocallyControlled=yes,no
function b:GetController() return c end
function b:GetHealth() return 70 end
function b:GetInventoryComponent() return inv end
function bag:GetOuter() return c end
function bag:GetEquippedItemSlotID(_,index) return index+4 end
function inv:GetItemStorage() return bag end
inv.CurrentWeaponIndex,inv.IsWeaponIndexValid,inv.IsWeaponSlotEnabled=0,yes,yes
local function gun(kind,owner)
    local g=object()
    g.MyPawn,g.HasAuthority=owner,yes
    function g:GetOwner() return owner end
    function g:GetClass() return {GetFName=function() return {ToString=function() return "BP_HandCannon_"..kind.."_C" end} end} end
    return g
end
local primary,second,host=gun("Medium",b),gun("Light",b),gun("Heavy",pc.Pawn)
function pc.Pawn:GetWeapon() return host end
function bag:GetItemInstance(i) if i==4 then return primary elseif i==5 then return second end end
local current,calls,fail=primary,0,false
function b:GetWeapon() return current end
function inv:GetCurrentWeapon() return current end
function inv:SelectWeapon(i)
    calls=calls+1
    assert(self.CurrentWeaponIndex==-1)
    if fail then error("failed selection") end
    self.CurrentWeaponIndex=i
    current=bag:GetItemInstance(i+4)
end
function FName(tag) return tag end
local function marked(name) return name=="secondary1" end
local apply=Equipment.status("host",marked,function() end)
local out={patient=0,progress=0}
local function step(id,t)
    apply(pc,b,out,{weapon=id},t)
    assert(out.weapon==3)
    return out.accepted
end
step(3,1)
out.patient=2
step(2,2)
out.patient=0
c.ItemStorage=pc.ItemStorage
step(2,3)
c.ItemStorage=bag
assert(calls==0 and current==primary)
assert(step(2,4)==0 and step(2,4.1)==2 and current==second and calls==1)
assert(step(1,4.2)==0 and current==second)
step(1,5)
assert(step(1,5.1)==1 and current==primary and calls==2)
fail=true
step(2,6)
assert(inv.CurrentWeaponIndex==0 and current==primary and out.accepted==0)
print("PASS validated weapon choices, downed, mismatched bag, cooldown and rollback")
