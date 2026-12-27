-- Prefer the storage Unreal already created for this controller, even
-- when it receives a pawn before its storage reference is assigned.
local Inventory={}
local function valid(o) return o and o:IsValid() end
local function same(a,b) return valid(a) and valid(b) and a:GetAddress()==b:GetAddress() end
local function ref(o) return valid(o) and o:GetFName():ToString() or "none" end
-- Keep the already attached weapon when another connection causes the
-- game to repopulate the incumbent player's storage. The record retains
-- identifiers only. Never hold native pointers across frames or travel.
local function uniqueSlot(bag,id,item,fn)
    local count=0
    bag.ItemContainers:ForEach(function(_,entry)
        local slot=entry:get()
        if slot.SlotID==id then
            count=count+1
            if not same(slot.ItemInstance,item) then count=count+1 end
        end
    end)
    if count~=1 then return false end
    if fn then
        bag.ItemContainers:ForEach(function(_,entry)
            local slot=entry:get()
            if slot.SlotID==id and same(slot.ItemInstance,item) then fn(slot) end
        end)
    end
    return true
end
local function identify(pc)
    local b=pc.Pawn
    if not valid(b) or not b:IsA("/Script/Astro2.DimensionPlayerCharacter") or not b:HasAuthority() or not b:IsLocallyControlled() or not same(b:GetController(),pc) then return end
    local inv=b:GetInventoryComponent()
    local bag=pc.ItemStorage
    if not valid(inv) or not valid(bag) or not same(inv:GetItemStorage(),bag) or not same(bag:GetOuter(),pc) then return end
    local index=inv.CurrentWeaponIndex
    if index<0 or not inv:IsWeaponIndexValid(index) or not inv:IsWeaponSlotEnabled(index) then return end
    local category={TagName=FName("Type.Item.Weapon")}
    local slot=bag:GetEquippedItemSlotID(category,index)
    if slot<0 then return end
    local item=bag:GetItemInstance(slot)
    if not valid(item) or not item:IsA("/Script/Astro2.DimensionWeapon") then return end
    return b,bag,inv,slot,item
end
local function attached(item,body)
    return item:HasAuthority() and same(item:GetOwner(),body) and same(item.MyPawn,body) and item:IsEquipped()
end
local function replace(bag,id,from,to,verify)
    if not same(bag:GetItemInstance(id),from) or bag:FindSlotIDForItemInstance(to)~=-1 then return false end
    local function update(old,new)
        return uniqueSlot(bag,id,old,function(entry) entry.ItemInstance=new end)
    end
    if not update(from,to) then return false end
    local ok,ready=pcall(function()
        return same(bag:GetItemInstance(id),to) and bag:FindSlotIDForItemInstance(to)==id and
            bag:FindSlotIDForItemInstance(from)==-1 and verify()
    end)
    if ok and ready then return true end
    if same(bag:GetItemInstance(id),to) then
        assert(update(to,from) and same(bag:GetItemInstance(id),from),"inventory rollback")
    end
    return false
end

function Inventory.keepHost(log)
    local previous,pending
    return function(world,mode,pc,states)
        if mode~="host" or not valid(pc) or #states<1 then previous,pending=nil,nil return end
        local n=#states
        local now=world:GetAddress()
        local b,bag,inv,id,item=identify(pc)
        if previous and n>previous.count and previous.world==now then pending=previous pending.tries=0 end
        previous=nil
        if pending then
            local rec=pending
            rec.tries=rec.tries+1
            if n<=rec.count or now~=rec.world or rec.tries>6 or not b or
                rec.pc~=pc:GetAddress() or rec.body~=b:GetAddress() or rec.bag~=bag:GetAddress() or
                rec.index~=inv.CurrentWeaponIndex or rec.slot~=id then
                pending=nil
            elseif item:GetAddress()~=rec.weapon then
                pending=nil
                if valid(b:GetWeapon()) or valid(item.MyPawn) or not same(item:GetOwner(),pc) or
                    item:GetClass():GetFullName()~=rec.kind or item:IsEquipped() then return end
                for _,w in ipairs(FindAllOf("DimensionWeapon") or {}) do
                    if valid(w) and w:GetAddress()==rec.weapon and w:GetFullName()==rec.name and attached(w,b) then
                        local ok=replace(bag,id,item,w,function()
                            return same(b:GetWeapon(),w) and same(inv:GetCurrentWeapon(),w)
                        end)
                        log("equipment host "..(ok and "retained " or "refused ")..ref(w).." slot="..id)
                        return
                    end
                end
            end
        end
        if b and same(b:GetWeapon(),item) and attached(item,b) then
            previous={world=now,count=n,pc=pc:GetAddress(),body=b:GetAddress(),bag=bag:GetAddress(),
                slot=id,index=inv.CurrentWeaponIndex,weapon=item:GetAddress(),name=item:GetFullName(),
                kind=item:GetClass():GetFullName()}
        end
    end
end
local function ownReplica(held,slot,placeholder,body,pc,inv,log,second)
    if not same(placeholder:GetOwner(),pc) or valid(placeholder.MyPawn) then return end
    local replica
    for _,w in ipairs(FindAllOf("DimensionWeapon") or {}) do
        if valid(w) and same(w:GetClass(),placeholder:GetClass()) and not w:HasAuthority()
            and w.Role==1 and w.bReplicates and ((same(body,w.MyPawn) and same(w:GetOwner(),body))
                or (second and not valid(w.MyPawn) and same(w:GetOwner(),pc) and not w:IsEquipped())) then
            if replica then return end
            replica=w
        end
    end
    if not replica then return end
    local ok=replace(held,slot,placeholder,replica,function()
        if second then return same(inv:GetSecondaryWeapon(),replica) and inv:IsWeaponIndexValid(1) end
        return same(inv:GetPrimaryWeapon(),replica) and inv:IsWeaponIndexValid(0)
    end)
    log("equipment guest "..(ok and "bound " or "refused ")..ref(replica).." slot="..slot)
    if ok then return replica end
end

function Inventory.second(pc,log)
    local b=pc.Pawn
    local inv=b:GetInventoryComponent()
    local bag=pc.ItemStorage
    if b:HasAuthority() or not b:IsLocallyControlled() or not same(b:GetController(),pc)
        or not valid(inv) or not valid(bag) or not same(inv:GetItemStorage(),bag) or not same(bag:GetOuter(),pc) then return end
    local id=bag:GetEquippedItemSlotID({TagName=FName("Type.Item.Weapon")},1)
    local gun=inv:GetSecondaryWeapon()
    if id<0 or not same(bag:GetItemInstance(id),gun) or not inv:IsWeaponIndexValid(1)
        or not inv:IsWeaponSlotEnabled(1) or same(gun,inv:GetPrimaryWeapon()) then return end
    if not gun:HasAuthority() and gun.Role==1 and gun.bReplicates and ((same(gun.MyPawn,b) and same(gun:GetOwner(),b))
        or (not valid(gun.MyPawn) and same(gun:GetOwner(),pc))) then return gun end
    return ownReplica(bag,id,gun,b,pc,inv,log,true)
end

function Inventory.new(log)
    local pending
    local function acquire(pc,cl)
        local bag
        for _,o in ipairs(FindAllOf("DimensionItemStorage") or {}) do
            if valid(o) and same(o:GetOuter(),pc) and same(o:GetClass(),cl) then
                assert(not bag,"ambiguous early item storage")
                bag=o
            end
        end
        local existing=valid(bag)
        if not existing then bag=StaticConstructObject(cl,pc) end
        if not valid(bag) or not same(bag:GetOuter(),pc) or not same(bag:GetClass(),cl) then return end
        pending={pc=pc:GetAddress(),storage=bag:GetFullName(),address=bag:GetAddress(),attempts=0}
        log("inventory early "..ref(pc).." "..ref(bag).." reused="..tostring(existing))
        return bag
    end
    local function observe(pc,mode,states)
        local r=pending
        if not r or mode~="guest" or #states<2 or not valid(pc) or pc:GetAddress()~=r.pc then return end
        local body=pc.Pawn
        if not valid(body) or not body:IsA("/Script/Astro2.DimensionPlayerCharacter") or not body:IsLocallyControlled() or body:HasAuthority() or not same(body:GetController(),pc) then return end
        local inv=body:GetInventoryComponent()
        if not valid(inv) then return end
        r.attempts=r.attempts+1
        if r.attempts>50 or valid(body:GetWeapon()) then pending=nil return end
        local held,active=pc.ItemStorage,inv:GetItemStorage()
        if not same(held,active) or not same(held:GetOuter(),pc) then return end
        local tag={TagName=FName("Type.Item.Weapon")}
        if held:GetAddress()~=r.address or held:GetFullName()~=r.storage then
            pending=nil
            log("inventory changed during possession")
            return
        end
        local slot=held:GetEquippedItemSlotID(tag,0)
        local gun=slot>=0 and held:GetItemInstance(slot)
        local status="inventory view controller="..ref(held).." primary="..ref(gun)
        if r.previous~=status then log(status) r.previous=status r.confirm=0 end
        if not valid(gun) or not gun:IsA("/Script/Astro2.DimensionWeapon") or
            not (same(gun:GetOwner(),pc) or same(gun:GetOwner(),body)) or held:FindSlotIDForItemInstance(gun)~=slot or
            not same(inv:GetPrimaryWeapon(),gun) or not inv:IsWeaponIndexValid(0) or not inv:IsWeaponSlotEnabled(0) then
            r.confirm=0
            return
        end
        r.confirm=r.confirm+1
        if r.confirm<4 then return end
        local replica=ownReplica(held,slot,gun,body,pc,inv,log)
        if not replica then return end
        pending=nil
        inv:SelectWeapon(0)
        log("inventory result active="..ref(inv:GetItemStorage()).." primary="..ref(inv:GetPrimaryWeapon()).." held="..ref(body:GetWeapon()))
    end
    return acquire,observe
end
-- Village has a single local booster UI. On a listen server it can
-- retain the host character while selecting the last joining controller.
-- Repair only that exact mismatch. No picker, grant or selection here.
function Inventory.bindChoices(pc,peer,log)
    local managers=FindAllOf("DimensionBoosterManager") or {}
    local m=managers[1]
    if #managers~=1 or not valid(m) or ref(m:GetClass())~="BP_BoosterManager_C" or
        not pc.Pawn:HasAuthority() or not pc.Pawn:IsLocallyControlled() or not same(pc.Pawn:GetController(),pc) or
        not same(m.CachedPlayer,pc.Pawn) or not same(m.PlayerController,peer:GetController()) or
        not same(m.PlayerController.Pawn,peer) or peer:IsLocallyControlled() then return end
    m.PlayerController=pc
    if same(m.PlayerController,pc) and same(m.CachedPlayer,pc.Pawn) then log("ability menu owner restored") end
end
return Inventory
