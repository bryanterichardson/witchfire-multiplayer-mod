-- In-memory storage and native ownership checks. No UE4SS installation needed.
local Inventory=dofile("src/NativeInventory.lua")
local index=0
local function yes() return true end
local function no() return false end
local function object()
    index=index+1
    local o={id=index,IsValid=yes}
    function o:GetAddress() return self.id end
    function o:GetFName() return {ToString=function() return "mock" end} end
    return o
end
local pc,b,bag,inv,kind,host=object(),object(),object(),object(),object(),object()
pc.Pawn,pc.ItemStorage=b,bag
b.HasAuthority,b.IsLocallyControlled=no,yes
function b:GetController() return pc end
function b:GetInventoryComponent() return inv end
function inv:GetItemStorage() return bag end
function bag:GetOuter() return pc end
local function gun(owner,authority,pawn)
    local g=object()
    g.MyPawn,g.Role,g.bReplicates,g.HasAuthority,g.IsEquipped=pawn,authority and 3 or 1,true,authority and yes or no,no
    function g:GetOwner() return owner end
    function g:GetClass() return kind end
    return g
end
local primary,localCopy,other,remote=gun(b,false,b),gun(pc,true),gun(host,false,host),gun(pc,false)
local slot={SlotID=17,ItemInstance=localCopy}
function bag:GetItemInstance(id) if id==17 then return slot.ItemInstance end end
function bag:FindSlotIDForItemInstance(o) return slot.ItemInstance==o and 17 or -1 end
function bag:GetEquippedItemSlotID(_,which) assert(which==1) return 17 end
bag.ItemContainers={ForEach=function(_,f) f(1,{get=function() return slot end}) end}
function inv:GetSecondaryWeapon() return slot.ItemInstance end
function inv:GetPrimaryWeapon() return primary end
inv.IsWeaponIndexValid,inv.IsWeaponSlotEnabled=yes,yes
local all={}
function FindAllOf(name) assert(name=="DimensionWeapon") return all end
function FName(name) return name end
local function bind() return Inventory.second(pc,function() end) end
local function refused() assert(not bind() and slot.ItemInstance==localCopy) end
all={localCopy,other}
refused()
all={localCopy,other,remote,gun(pc,false)}
refused()
all={other,remote}
remote.bReplicates=false
refused()
remote.bReplicates=true
inv.IsWeaponIndexValid=function() return slot.ItemInstance==localCopy end
refused()
inv.IsWeaponIndexValid=yes
assert(bind()==remote and bind()==remote and slot.ItemInstance==remote and inv:GetPrimaryWeapon()==primary)
slot.ItemInstance=localCopy
all={other,gun(b,false,b)}
assert(bind()==all[2])
print("PASS stowed and drawn replicas, distinct owners, ambiguity and rollback")
