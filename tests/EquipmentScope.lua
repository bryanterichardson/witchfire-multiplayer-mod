-- Existing ownership is never borrowed. Failed equips roll back immediately.
local Equipment=dofile("src/NativeEquipment.lua")
function FName(name) return name end
local function wrap(v) return {get=function() return v end} end
local function key(t) return wrap({ToString=function() return t end}) end
local cat="Progression.Category.Unlocked.Items"
local a,b="Type.Item.Weapon.HandCannon.Medium","Type.Item.Weapon.HandCannon.Heavy"
local map={[a]=1}
local m={IntegerMaps={},writes=0}
function m:IsValid() return true end
function m.IntegerMaps:ForEach(f)
    f(key(cat),wrap({Map={ForEach=function(_,visit)
        for k,v in pairs(map) do visit(key(k),wrap(v)) end
    end}}))
end
function m:SetIntValue(group,id,value)
    assert(group.TagName==cat and id.TagName==b and not map[b] and value==1)
    self.writes=self.writes+1
    map[b]=1
end
function m:RemoveIntValue(group,id)
    assert(group.TagName==cat and id.TagName==b)
    map[b]=nil
    self.writes=self.writes+1
end
local calls=0
local function attach() assert(map[b]==1) calls=calls+1 end
function m:GetAddress() return 42 end
function m:GetClass() return {GetFName=function() return key("BPDimensionProgressManager_C"):get() end} end
local function log() end
Equipment.resolve(m,"Heavy",attach,log)
assert(map[b]==1 and map[a]==1 and calls==1 and m.writes==1)
assert(not pcall(Equipment.resolve,m,"Heavy",attach,log))
assert(not pcall(Equipment.release,nil,log))
Equipment.release(m,log)
Equipment.release(m,log)
assert(not map[b] and map[a]==1 and m.writes==2)
assert(not pcall(Equipment.resolve,m,"Heavy",function() error("failed add") end,log))
assert(not map[b] and calls==1 and m.writes==4)
assert(not pcall(Equipment.resolve,m,"unknown",attach,log))
map[b]=1
Equipment.resolve(m,"Heavy",attach,log)
Equipment.release(m,log)
assert(map[b]==1 and m.writes==4 and calls==2)
print("PASS existing ownership, visit permission, foreign owner, failed equip and repeated departure")

local function obj(n)
    return {IsValid=function() return true end,GetAddress=function() return n end}
end
local gun,bag,c,pawn,ammo=obj(1),obj(2),obj(3),obj(4),obj(5)
gun.AbilitySystem={SpawnedAttributes={ForEach=function(_,cb) cb(1,wrap(ammo)) end}}
function bag:GetOrCreateItemInstance(i) assert(i==5) return gun end
function gun:GetOwner() return c end
function gun:HasAuthority() return true end
function gun:GetCurrentAmmo() return ammo.CurrentAmmo end
function gun:GetCurrentAmmoInClip() return ammo.CurrentAmmoInClip end
function gun:GetMaxAmmo() return 180 end
function gun:GetClipSize() return 12 end
function gun:GetClass() return {GetFName=function() return key("BP_HandCannon_Light_C"):get() end} end
function ammo:GetClass() return {GetFName=function() return key("DimensionAmmoAttribSet"):get() end} end
function gun:ForceNetUpdate() self.updates=(self.updates or 0)+1 end
for _,case in ipairs({{0,0,180,12},{180,0,180,12},{3,0,3,3},{92,4,92,4}}) do
    ammo.CurrentAmmo,ammo.CurrentAmmoInClip=case[1],case[2]
    Equipment.prime(pawn,c,bag,5,gun,log)
    Equipment.prime(pawn,c,bag,5,gun,log)
    assert(ammo.CurrentAmmo==case[3] and ammo.CurrentAmmoInClip==case[4])
end
assert(gun.updates==3)
assert(not pcall(Equipment.prime,pawn,obj(42),bag,5,gun,log))
print("PASS fresh and partially loaded remote clips, full reserve at home and repeat initialization")
