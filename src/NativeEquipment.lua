-- The host creates a temporary guest pawn from its own inventory.
-- Repair only this remote controller's second slot before gameplay.
local Equipment={}
local function valid(v) return v and v:IsValid() end
local function same(a,b) return valid(a) and valid(b) and a:GetAddress()==b:GetAddress() end
local function kind(g) return valid(g) and g:GetClass():GetFName():ToString() or "none" end
-- Keep actor classes, table rows and identifiers paired. Local numeric
-- signals never contain an Unreal asset path supplied by another PC.
local supported={
    Light={"HandCannon.Light","HandCannons","BP_HandCannon_Light_C"},
    Heavy={"HandCannon.Heavy","HandCannons","BP_HandCannon_Heavy_C"},
    Shotgun={"Shotgun.Medium","Shotguns","BP_Shotgun_Medium_C"},
    Rifle={"AutoRifle.Heavy","AutoRifles","BP_AutoRifle_Heavy_C"}
}
local options={"Light","Heavy","Shotgun","Rifle"}
local identifiers={BP_HandCannon_Medium_C=1}
local classes={"BP_HandCannon_Medium_C"}
local rows={BP_HandCannon_Medium_C="HandCannon.Medium"}
local secondary={}
for index,name in ipairs(options) do
    local row,actor=supported[name][1],supported[name][3]
    identifiers[actor],classes[index+1]=index+1,actor
    rows[actor],secondary[actor]=row,index
end
-- One set of actor names drives ownership, draw confirmation, partner
-- display, ammo, sound tables and shot notifications.
Equipment.ids,Equipment.classes,Equipment.rows,Equipment.secondary=identifiers,classes,rows,secondary
function Equipment.selection(marked,prefix)
    local chosen
    for index,name in ipairs(options) do
        if marked(prefix..index) then
            assert(not chosen,"ambiguous weapon signals")
            chosen=name
        end
    end
    if chosen then return chosen,supported[chosen][3] end
end
local function handle(choice)
    local row=supported[choice]
    local table=row[2].."ItemData"
    local dt=StaticFindObject("/Game/Gameplay/Inventory/Data/Weapons/"..table.."."..table)
    assert(valid(dt),"missing weapon table")
    return {DataTable=dt,RowName=FName(row[1]..".Common")}
end
-- The listen server can save the pre-visit bag after the host equips
-- a newly researched item. Capture an exact local Common item only.
function Equipment.homeSlot(pc,code)
    local choice=options[code]
    local b,bag=pc.Pawn,pc.ItemStorage
    if not choice or not valid(b) or not b:IsLocallyControlled() or not b:HasAuthority()
        or not same(b:GetController(),pc) or not valid(bag) or not same(bag:GetOuter(),pc) then return end
    local inv=b:GetInventoryComponent()
    if not valid(inv) or not same(inv:GetItemStorage(),bag) then return end
    local slot=bag:GetEquippedItemSlotID({TagName=FName("Type.Item.Weapon")},1)
    if slot<1 or slot>65535 or slot%1~=0 then return end
    local gun=bag:GetItemInstance(slot)
    if kind(gun)~=supported[choice][3] or not same(gun,inv:GetSecondaryWeapon())
        or not gun:HasAuthority() or not (same(gun:GetOwner(),pc) or same(gun:GetOwner(),b)) then return end
    local expected=handle(choice)
    local h=bag:GetItemDataHandleBySlotID(slot)
    if not same(h.DataTable,expected.DataTable) or h.RowName:ToString()~=expected.RowName:ToString()
        or not bag:HasItem(expected,{},0) then return end
    return slot
end
function Equipment.prime(b,c,bag,slot,gun,log)
    assert(same(bag:GetOrCreateItemInstance(slot),gun) and gun:HasAuthority()
        and (same(gun:GetOwner(),c) or same(gun:GetOwner(),b)),"unexpected storage weapon")
    local amount,loaded=gun:GetCurrentAmmo(false),gun:GetCurrentAmmoInClip()
    -- In the Hermitorium a newly created stowed weapon can already have
    -- a reserve, but no rounds in the clip. The total includes the clip.
    if loaded==0 then
        local ammo
        gun.AbilitySystem.SpawnedAttributes:ForEach(function(_,entry)
            local a=entry:get()
            if valid(a) and kind(a)=="DimensionAmmoAttribSet" then assert(not ammo) ammo=a end
        end)
        local max,clip=gun:GetMaxAmmo(),gun:GetClipSize()
        assert(ammo and ammo.CurrentAmmo==amount and ammo.CurrentAmmoInClip==0 and amount>=0
            and amount<=max and max>clip and clip>0 and max<=1000,"gun reserve unknown")
        if amount==0 then ammo.CurrentAmmo=max end
        ammo.CurrentAmmoInClip=math.min(clip,ammo.CurrentAmmo)
        assert(gun:GetCurrentAmmo(false)==(amount==0 and max or amount) and gun:GetCurrentAmmoInClip()>0,
            "weapon initialization failed")
        gun:ForceNetUpdate()
    end
    log("second weapon ready "..kind(gun).." "..gun:GetCurrentAmmoInClip().."/"..gun:GetCurrentAmmo(false))
end
-- The game checks a single unlock table for both controllers. Removing a
-- weapon key also deletes the corresponding guest actor. Keep a missing
-- key only until the pair commits to leave, never in the host's inventory.
local lent
local category="Progression.Category.Unlocked.Items"
local start="Type.Item.Weapon.HandCannon.Medium"
local function owned(manager,label)
    local value
    manager.IntegerMaps:ForEach(function(k,v)
        if k:get():ToString()==category then
            v:get().Map:ForEach(function(row,n)
                if row:get():ToString()==label then value=n:get() end
            end)
        end
    end)
    return value
end
function Equipment.release(manager,log)
    if not lent then return end
    assert(valid(manager) and lent.owner==manager:GetAddress() and owned(manager,lent.target)==1,"unexpected visit permission")
    manager:RemoveIntValue({TagName=FName(category)},{TagName=FName(lent.target)})
    assert(owned(manager,lent.target)==nil and owned(manager,start)==1,"unexpected progression change")
    log("equipment retired "..lent.target)
    lent=nil
end
function Equipment.resolve(manager,choice,fn,log)
    assert(not lent and supported[choice],"unsupported equipment")
    assert(valid(manager) and kind(manager)=="BPDimensionProgressManager_C" and owned(manager,start)==1,"missing equipment manager")
    local target="Type.Item.Weapon."..supported[choice][1]
    local prior=owned(manager,target)
    if prior then assert(prior==1,"unavailable weapon") fn() return end
    manager:SetIntValue({TagName=FName(category)},{TagName=FName(target)},1)
    assert(owned(manager,target)==1,"missing visit permission")
    lent={owner=manager:GetAddress(),target=target,choice=choice}
    local ok,err=pcall(fn)
    if not ok then Equipment.release(manager,log) error(err) end
    log("equipment visiting "..choice)
end
-- An unlock belongs to the guest actor only. Recheck the live host bag,
-- including the stowed slot, without holding UObject references across ticks.
local function checkHost(pc,log,now)
    if not lent or lent.next and now<lent.next then return end
    local bag=pc.ItemStorage
    local inv=pc.Pawn:GetInventoryComponent()
    assert(valid(bag) and valid(inv) and same(bag:GetOuter(),pc) and same(bag,inv:GetItemStorage()),
        "missing host inventory")
    local h=handle(lent.choice)
    assert(not bag:HasItem(h,{},0) and kind(inv:GetSecondaryWeapon())~=supported[lent.choice][3],
        "guest weapon leaked into host inventory")
    if not lent.next then log("equipment verified separate host bag") end
    lent.next=now+1.5
end
local function provision(pc,bag,inv,h,choice,log)
    local function selected()
        local index
        bag.ItemContainers:ForEach(function(_,entry)
            local i=entry:get().SlotID
            if i>=0 then
                local item=bag:GetItemDataHandleBySlotID(i)
                if item.RowName:ToString()==h.RowName:ToString() and same(item.DataTable,h.DataTable) then
                    assert(not index,"duplicate weapon")
                    index=i
                end
            end
        end)
        return index
    end
    local function attach(index)
        assert(index and bag:CanEquipItemAtSlot(index,1,{},{}),"no valid second slot")
        local gun=bag:GetOrCreateItemInstance(index)
        assert(valid(gun) and same(bag:GetItemInstance(index),gun),"missing weapon actor")
        log("equipment actor "..kind(gun).." slot="..index)
        local category={TagName=FName("Type.Item.Weapon")}
        assert(bag:GetEquippedItemSlotID(category,1)==-1,"weapon selection changed")
        bag.EquippedItems:ForEach(function(key,val)
            if key:get().TagName:ToString()=="Type.Item.Weapon" then
                val:get().EquippedSlotIDs[2]=index
            end
        end)
        assert(bag:GetEquippedItemSlotID(category,1)==index,"second slot not assigned")
        inv:OnEquipItemUpdateCallback({ItemStorage=bag,EquipCategoryTag=category,EquipSlotIndex=1,PreviousSlotID=-1,bForcedSwitch=false})
        log("equipment equipped "..kind(inv:GetSecondaryWeapon()))
        local c=bag:GetOuter()
        Equipment.prime(c.Pawn,c,bag,index,gun,log)
    end
    local index=selected()
    if index then return attach(index) end
    local gs=require("UEHelpers").GetGameplayStatics()
    local gi=gs:GetGameInstance(pc)
    assert(valid(gi) and not pc.ItemStorage:HasItem(h,{},0),"unconfirmed local weapon")
    Equipment.resolve(gi.ProgressManagerInstance,choice,function()
        local blocked={}
        local allowed=bag:CanAddItem(h,1,true,blocked,{},{},0)
        log("equipment permitted="..tostring(allowed).." locked="..tostring(blocked.bOutItemLocked))
        assert(allowed,"cannot restore remote weapon")
        -- EItemAddReason.Restored on the pinned game build.
        local spec={ItemDataHandle=h,ItemCount=1,bScaledByRandomComponent=true,bShowNotification=false}
        bag:AddItemForEquip(spec,12,{},0)
        index=selected()
        if not index then
            bag:AddItemToStorage(spec,12,{},0)
            index=selected()
        end
        attach(index)
    end,log)
    assert(not pc.ItemStorage:HasItem(h,{},0),"unexpected weapon in host storage")
    return index
end
function Equipment.new(marked,log)
    local done,attempt,age
    return function(pc,b)
        if done then return true end
        local choice=Equipment.selection(marked,"secondary")
        if not choice then done=true return true end
        age=(age or 0)+1
        assert(age<45,"missing equipment owner")
        local c=b:GetController()
        if not b:HasAuthority() or b:IsLocallyControlled() or not valid(c) or not same(c.Pawn,b)
            or not same(pc.Pawn:GetController(),pc) or same(c,pc) then return false end
        local inv=b:GetInventoryComponent()
        local bag=c.ItemStorage
        if not valid(inv) or not valid(bag) or not same(bag,inv:GetItemStorage()) or not same(bag:GetOuter(),c)
            or same(bag,pc.ItemStorage) or not valid(pc.ItemStorage) then return false end
        local primary=inv:GetPrimaryWeapon()
        if not valid(primary) or inv.CurrentWeaponIndex~=0 or not same(b:GetWeapon(),primary) or not same(primary.MyPawn,b)
            or not same(primary:GetOwner(),b) or primary:GetCurrentAmmoInClip()<=0 then return false end
        local category={TagName=FName("Type.Item.Weapon")}
        local slot=bag:GetEquippedItemSlotID(category,1)
        local gun=inv:GetSecondaryWeapon()
        local wanted=supported[choice][3]
        if kind(gun)==wanted and slot>=0 then
            if not attempt then Equipment.prime(b,c,bag,slot,gun,log) end
            done=true
            log("second weapon confirmed "..wanted)
            return true
        end
        if attempt then
            attempt=attempt+1
            assert(attempt<14,"second weapon unavailable")
            return false
        end
        assert(slot<0 and not valid(gun),"unexpected guest equipment")
        local h=handle(choice)
        assert(bag:IsItemHandleAllowedAtSlot(h,1),"weapon incompatible")
        provision(pc,bag,inv,h,choice,log)
        attempt=1
        b:ForceNetUpdate()
        return false
    end
end
function Equipment.host(marked,log)
    local tried,complete=0,false
    return function(pc)
        if complete then return true end
        local choice=Equipment.selection(marked,"deferred")
        if not choice then complete=true return true end
        local b=pc.Pawn
        local inv=b:GetInventoryComponent()
        local bag=pc.ItemStorage
        if not valid(inv) or not valid(bag) or not same(bag,inv:GetItemStorage()) or not same(bag:GetOuter(),pc)
            or not same(pc.Pawn:GetController(),pc) or not b:IsLocallyControlled() or not b:HasAuthority() then return false end
        local gun=inv:GetSecondaryWeapon()
        local cat={TagName=FName("Type.Item.Weapon")}
        local slot=bag:GetEquippedItemSlotID(cat,1)
        if kind(gun)==supported[choice][3] and slot>=0 and same(bag:GetItemInstance(slot),gun) then
            log("second weapon host "..kind(gun))
            complete=true
            return true
        end
        tried=tried+1
        assert(tried<16,"could not restore host equipment")
        if tried==1 then
            assert(not valid(gun) and slot<0 and inv.CurrentWeaponIndex==0,"unexpected weapon slot")
            local h=handle(choice)
            assert(bag:HasItem(h,{},0),"missing host weapon")
            local all=FindAllOf("DimensionInventoryWidgetController2") or {}
            if #all==1 and same(all[1]:GetOuter(),pc) then
                log("second weapon host widget")
                all[1]:EquipItemHandle(h,1)
            else error("no verified local equipment menu") end
            log("second weapon host equip "..kind(inv:GetSecondaryWeapon()))
        end
        return false
    end
end
local function active(b)
    local w=b:GetWeapon()
    if not valid(w) or not same(w:GetOwner(),b) or not same(w.MyPawn,b) then return 0 end
    return identifiers[kind(w)] or 0
end
-- A guest can finish drawing before its server pawn has left a reload.
-- Give normal aim and movement priority while the native animation owns
-- the switch. Suppress input only when firing would otherwise be possible
-- on a different server weapon or a replica with no derived values.
local function drawGuard(marked,log,gs)
    local enabled,last,waiting,block,disagree
    return function(pc,id,packet,now)
        if enabled==nil then enabled=Equipment.selection(marked,"secondary")~=nil end
        if not enabled then return end
        local b=pc.Pawn
        if not same(b:GetController(),pc) or b:HasAuthority() or not same(b,pc.AcknowledgedPawn) then return end
        if block and (block.pc~=pc:GetAddress() or block.pawn~=b:GetAddress()) then
            error("weapon owner changed")
        end
        if b:GetHealth()<=0 or packet and packet.patient>=2 then
            -- The revive controller owns input until the guest is standing.
            block,waiting,disagree=nil,nil,nil
            last=nil
            return
        end
        if id~=0 and id~=last then
            if last or id~=1 then waiting,disagree=now,nil end
            last=id
        end
        if not waiting then return end
        local gi=gs:GetGameInstance(pc)
        if not valid(gi) or not gi:IsGameplayEnabled() or not gi:IsGlobalInputEnabled() or
            gi:IsLoadingScreenShown() or gs:IsGamePaused(pc) or pc.bShowMouseCursor or
            pc:IsMoveInputIgnored() or pc:IsLookInputIgnored() then disagree=nil return end
        local g=b:GetWeapon()
        if not valid(g) or id==0 then return end
        if packet and packet.accepted==id and g:GetMaxRange()>0 and g:GetActualTimeBetweenShots()>0 then
            if block then
                pc:SetInputEnabled(true)
                log("equipment input ready "..id)
                block=nil
            end
            waiting=nil
        elseif not block and (now-waiting>0.20 or g:IsIdle()) then
            pc:SetInputEnabled(false)
            block={pc=pc:GetAddress(),pawn=b:GetAddress()}
            log("equipment waiting for draw "..id)
        end
        -- A relay outage has its own reconnect window. Only time out
        -- continuous disagreement while fresh peer messages are arriving.
        if block and packet then
            disagree=disagree or now
            if now-disagree>8 then error("weapon switch not confirmed") end
        else disagree=nil end
    end
end
function Equipment.status(role,marked,log,gs)
    local wait=role=="guest" and drawGuard(marked,log,gs)
    local last,attempts,tracked,previous
    return function(pc,other,out,packet,now)
        out.weapon=active(pc.Pawn)
        if role~="host" then
            if wait then wait(pc,out.weapon,packet,now) end
            if packet and last~=packet.accepted then
                last=packet.accepted
                log("equipment authority "..last.." own="..out.weapon)
            end
            return
        end
        checkHost(pc,log,now)
        local actual=active(other)
        out.accepted=0
        if not packet or not other:HasAuthority() or other:IsLocallyControlled() then return end
        local id=packet.weapon
        if not tracked then
            local _,actor=Equipment.selection(marked,"secondary")
            tracked=identifiers[actor] or 0
        end
        if id==0 or id~=1 and id~=tracked or out.patient>=2 or other:GetHealth()<=0 then return end
        if tracked==0 then
            if id==1 and actual==id then out.accepted=id end
            return
        end
        local controller=other:GetController()
        if not valid(controller) or same(controller,pc) or not same(controller.Pawn,other) then return end
        local inv,bag=other:GetInventoryComponent(),controller.ItemStorage
        if not valid(inv) or not valid(bag) or same(bag,pc.ItemStorage) or not same(bag:GetOuter(),controller)
            or not same(inv:GetItemStorage(),bag) then return end
        local index=id==1 and 0 or 1
        local slot=bag:GetEquippedItemSlotID({TagName=FName("Type.Item.Weapon")},index)
        local w=slot>=0 and bag:GetItemInstance(slot)
        if not valid(w) or identifiers[kind(w)]~=id or not w:HasAuthority() or not inv:IsWeaponIndexValid(index)
            or not inv:IsWeaponSlotEnabled(index) or not (same(w:GetOwner(),other) or same(w:GetOwner(),controller)) then return end
        if id~=last then
            last,attempts=id,0
            log("equipment request "..id.." authority="..actual)
        end
        if actual==id and same(other:GetWeapon(),w) and inv.CurrentWeaponIndex==index then
            out.accepted=id
            return
        end
        if out.progress>0 or attempts>0 or previous and now-previous<0.35 then return end
        attempts=attempts+1
        previous=now
        local orig=inv.CurrentWeaponIndex
        if orig~=0 and orig~=1 then return end
        -- The remote pawn can wait indefinitely for a first-person reload
        -- notify. Start a fresh native equip on that pawn only.
        inv.CurrentWeaponIndex=-1
        local ok,err=pcall(function() inv:SelectWeapon(index) end)
        if not ok or inv.CurrentWeaponIndex==-1 then inv.CurrentWeaponIndex=orig end
        log("equipment selected "..tostring(ok).." index="..inv.CurrentWeaponIndex.." held="..kind(other:GetWeapon()).." "..tostring(err))
    end
end
return Equipment
