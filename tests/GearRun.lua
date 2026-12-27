-- Rehearsal only. Read both inventories and their native weapon actors.
do
local prior={}
-- Delay only what the guest sees. The real authoritative slot must already
-- match before the driver can send the early trigger.
if role=="guest" then
    local update,first=weaponStatus,nil
    weaponStatus=function(pc,other,out,packet,now)
        if packet and packet.accepted>=2 and marked("delaydraw") then
            first=first or now
            if now-first<4.6 then
                update(pc,other,out,{accepted=0,patient=packet.patient},now)
                return
            end
        end
        update(pc,other,out,packet,now)
    end
end
local baseline,punch
local function checkMelee(b)
    local g=b:GetWeapon()
    if not valid(g) or not valid(g.Mesh1P) or not valid(b.Mesh1P) or not same(g,b:GetInventoryComponent():GetSecondaryWeapon()) then return end
    local state=table.concat({g:GetAddress(),g:GetCurrentAmmoInClip(),g:GetCurrentAmmo(false)},"/")
    if not baseline and g:IsIdle() and g:IsEquipped() and g.Mesh1P:IsVisible() then baseline=state end
    local anim=b.Mesh1P:GetAnimInstance()
    local montage=valid(anim) and anim:GetCurrentActiveMontage()
    if not punch and baseline and g:IsInAbilityState() and valid(montage) and montage:GetFName():ToString():find("Punch") then
        punch=gs:GetRealTimeSeconds(ue.GetWorld())
        log("gear punch "..class(g))
    elseif punch and punch>0 and g:IsIdle() and g:IsEquipped() and g.Mesh1P:IsVisible() and not g.Mesh1P.bHiddenInGame
        and not g.bHidden and state==baseline and gs:GetRealTimeSeconds(ue.GetWorld())-punch<4 then
        punch=-1
        log("gear melee returned "..class(g))
    end
end
local function check(g)
    local m=g:GetStateMachineComponent()
    if valid(m) then
        local name=m:GetCurrentStateTag().TagName:ToString()
        return name~="" and name or "none"
    end
    return "absent"
end
local function report(label,b)
    if not valid(b) then return end
    local inv=b:GetInventoryComponent()
    if not valid(inv) then return end
    local primary,secondary,gun=inv:GetPrimaryWeapon(),inv:GetSecondaryWeapon(),b:GetWeapon()
    local function desc(g)
        if not valid(g) then return "-" end
        return class(g).."/"..g:GetCurrentAmmoInClip().."/"..g:GetCurrentAmmo(false).."/"..math.floor(g:GetMaxRange()).."/"..math.floor(g:GetActualTimeBetweenShots()*1000)
    end
    local msg="index="..inv.CurrentWeaponIndex.." enabled="..tostring(inv:IsWeaponSlotEnabled(1))..
        " primary="..desc(primary).." secondary="..desc(secondary).." held="..desc(gun)
    if valid(primary) and valid(secondary) then msg=msg.." states="..check(primary).."/"..check(secondary) end
    for _,o in ipairs(FindAllOf("DimensionWeapon") or {}) do
        if valid(o) and (same(o:GetOwner(),b) or same(o.MyPawn,b)) then
            msg=msg.." actor="..class(o).."/"..tostring(same(o:GetOwner(),b)).."/"..tostring(same(o.MyPawn,b))
        end
    end
    if prior[label]~=msg then prior[label]=msg log("gear "..label.." "..msg) end
end
-- After both weapons were fired and reloaded, place one real ammo drop
-- near the guest. Let the player's E input operate the normal pickup code.
local drop,source,opened,point,guestStart,hostStart,done
local function totals(b)
    local inv=b:GetInventoryComponent()
    local w=b:GetWeapon()
    assert(valid(w) and same(inv:GetSecondaryWeapon(),w) and same(w:GetOwner(),b) and same(w.MyPawn,b))
    return {id=w:GetAddress(),total=w:GetCurrentAmmo(false),clip=w:GetCurrentAmmoInClip(),
        first=inv:GetPrimaryWeapon():GetCurrentAmmo(false),firstClip=inv:GetPrimaryWeapon():GetCurrentAmmoInClip()}
end
local function checkDrop(pc)
    if role~="host" or done or not marked("gearammo") then return end
    if not opened then
        opened=os.time()
        local chest=(FindAllOf("BP_AmmoChest_C") or {})[1]
        assert(valid(chest),"no test chest")
        chest:InteractionSuccess_Implementation(pc,0)
        return
    end
    if not point then
        assert(os.time()-opened<10,"no ammo from test chest")
        for _,o in ipairs(FindAllOf("AmmoDrop_C") or {}) do
            if valid(o) and not o.bPicked and not o.bLocked and not o.IsCursed and #o.ItemsToDrop==1 then
                source=o
                break
            end
        end
        if not valid(source) then return end
        guestStart,hostStart=totals(peer),totals(pc.Pawn)
        local p=peer:K2_GetActorLocation()
        point={X=p.X+95,Y=p.Y,Z=p.Z-45}
        local t={Translation=point,Scale3D={X=1,Y=1,Z=1},Rotation={X=0,Y=0,Z=0,W=1}}
        drop=gs:BeginDeferredActorSpawnFromClass(pc,source:GetClass(),t,1,CreateInvalidObject())
        assert(valid(drop),"no test actor")
        drop:SetAddReason(source.AddReason)
        gs:FinishSpawningActor(drop,t)
        drop:SetItems(source.ItemsToDrop)
        log("gear pickup placed")
    end
    assert(valid(drop) and not drop.bPicked and #drop.ItemsToDrop==1,"guest consumed the host drop")
    drop:K2_SetActorLocation(point,false,{},true)
    local guest,host=totals(peer),totals(pc.Pawn)
    for k,v in pairs(hostStart) do assert(host[k]==v,"guest credited host weapon") end
    assert(guest.id==guestStart.id and guest.firstClip==guestStart.firstClip and guest.clip==guestStart.clip,"wrong reserve")
    if guest.total>guestStart.total then
        assert(guest.first>guestStart.first,"stowed gun not credited")
        log("gear pickup independent "..guestStart.total.." to "..guest.total.." clip="..guest.clip.." primary="..guest.first)
        done=true
        local taken=drop:PickupDrop(pc.Pawn,{})
        local after=totals(peer)
        for k,v in pairs(guest) do assert(after[k]==v,"host credited guest weapon") end
        local now=totals(pc.Pawn)
        assert(now.total>host.total and now.first>host.first,"native pickup did not feed both guns")
        log("gear original "..tostring(taken).." "..host.total.." to "..now.total.." primary="..now.first)
    end
end
LoopInGameThreadWithDelay(200,function()
    if not playing or not marked("gear") then return false end
    if departure then return true end
    local ok,err=pcall(function()
        local pc=gs:GetPlayerController(ue.GetWorld(),0)
        checkMelee(pc.Pawn)
        checkDrop(pc)
        report("own",pc.Pawn)
        report("other",peer)
    end)
    if not ok then log("gear error "..tostring(err)) return true end
    return false
end)
end
