-- Each loose drop keeps its native host pickup. The server validates
-- a separate personal guest claim, including range and actual contents.
local Loot=require("NativeLoot")
local Manifest=require("NativeManifest")
local Ammo={}
local tag="VillageAmmo"
local function valid(o) return o and o:IsValid() end
local function same(a,b) return valid(a) and valid(b) and a:GetAddress()==b:GetAddress() end
local function distance(p,q) return (p.X-q.X)^2+(p.Y-q.Y)^2+(p.Z-q.Z)^2 end
local function getReserve(gun)
    if not valid(gun.AbilitySystem) then return end
    local a,n=nil,0
    gun.AbilitySystem.SpawnedAttributes:ForEach(function(_,entry)
        local attr=entry:get()
        local cl=valid(attr) and attr:GetClass():GetFName():ToString()
        if cl=="DimensionAmmoAttribSet" then a,n=attr,n+1 end
    end)
    if n==1 then return a end
end
-- Only use the server's actual held slot. The two hand cannons can
-- both have ammo attributes while a draw or a reload is still pending.
local ids={BP_HandCannon_Medium_C=1,BP_HandCannon_Light_C=2,BP_HandCannon_Heavy_C=3}
local function held(b,packet,out)
    local gun=b:GetWeapon()
    if not valid(gun) or not same(gun:GetOwner(),b) or not same(gun.MyPawn,b)
        or not gun:HasAuthority() or not gun:IsEquipped() then return end
    local id=ids[gun:GetClass():GetFName():ToString()]
    if not id or packet.weapon~=id or out.accepted~=id then return end
    local inv=b:GetInventoryComponent()
    local slot=id==1 and 0 or 1
    if not valid(inv) or inv.CurrentWeaponIndex~=slot or not inv:IsWeaponIndexValid(slot) then return end
    if slot==0 and not same(inv:GetPrimaryWeapon(),gun) or slot==1 and not same(inv:GetSecondaryWeapon(),gun) then return end
    return gun
end
-- A standard pickup feeds both equipped hand cannons in the native
-- game. Only include an actual second actor in the same guest's bag.
-- Never look up an unequipped item, spawn a gun or refill a magazine.
local function stored(b,gun)
    local inv,c=b:GetInventoryComponent(),b:GetController()
    local bag=c.ItemStorage
    if not valid(bag) or not same(bag:GetOuter(),c) or not same(bag,inv:GetItemStorage()) then return end
    local index=1-inv.CurrentWeaponIndex
    if not inv:IsWeaponIndexValid(index) or not inv:IsWeaponSlotEnabled(index) then return end
    local slot=bag:GetEquippedItemSlotID({TagName=FName("Type.Item.Weapon")},index)
    local w=slot>=0 and bag:GetItemInstance(slot)
    if not valid(w) or same(gun,w) or not w:HasAuthority() then return end
    local id=ids[w:GetClass():GetFName():ToString()]
    if not id or (id==1)~=(index==0) then return end
    if index==0 and not same(inv:GetPrimaryWeapon(),w) or index==1 and not same(inv:GetSecondaryWeapon(),w) then return end
    if same(w:GetOwner(),b) and same(w.MyPawn,b) or same(w:GetOwner(),c) and not valid(w.MyPawn) then return w end
end
local function reserve(w,count)
    if not w then return end
    local before,max=w:GetCurrentAmmo(false),w:GetMaxAmmo()
    local a=getReserve(w)
    if not a or a.CurrentAmmo~=before or before<0 or max<before or max>1000 or
        a.CurrentAmmoInClip~=w:GetCurrentAmmoInClip() or a.CurrentAmmoInClip>before then return end
    local room=math.floor(max-before)
    return {actor=w,attr=a,before=before,room=room,add=math.min(count,room)}
end
local function credit(r)
    if not r or r.add==0 then return 0 end
    r.attr.CurrentAmmo=r.before+r.add
    r.actor:ForceNetUpdate()
    assert(r.actor:GetCurrentAmmo(false)==r.before+r.add,"reserve update rejected")
    return r.add
end
local function host(log,choices)
    local initialGold
    local seen,copies,nextScan,serial,shown,nextHint,request={},{},0,0,0,0,0
    local function scan(pc,c,now)
        if now<nextScan then return end
        nextScan=now+0.2
        for _,o in ipairs(FindAllOf("DimensionItemDrop") or {}) do
            local key=valid(o) and o:GetFullName()
            if key and key:find((" /Game/Maps/"..(require("NativeRoutes").level or "Village").."/"),1,true) then
                local id=seen[key]
                local count,kind
                if not id or copies[id] then
                    if o:GetClass():GetFName():ToString()=="SkullDrop_C" then count,kind=Manifest.track(o)
                    else count,kind=Loot.describe(o) end
                end
                if not id and count and serial<4096 then
                    serial=serial+1
                    id=serial
                    seen[key]=id
                    copies[id]={count=count,kind=kind,expires=now+math.min(3600,o:GetRemainingTimeToLive())}
                    log(kind.." copy "..id.." units="..count)
                end
                if id and copies[id] and (o.IsCursed or o.bLocked) then copies[id]=nil end
                if id and copies[id] and count and kind==copies[id].kind then
                    if kind=="manifest" then copies[id].key,copies[id].live=key,now end
                    local p=o:K2_GetActorLocation()
                    copies[id].p={X=p.X,Y=p.Y,Z=p.Z}
                end
            end
        end
        choices.observe(pc,c,copies,now)
    end
    local function notify(c,kind,id,v)
        c:ClientMessage(string.format("%s %d %s",kind,id,v),FName(tag),0.1)
    end
    return function(pc,b,out,packet,now)
        if not b:HasAuthority() or b:IsLocallyControlled() or not valid(b:GetController()) or not same(b:GetController().Pawn,b) then return end
        local c=b:GetController()
        initialGold=initialGold or require("NativeExit").gold(c)
        scan(pc,c,now)
        local p=b:K2_GetActorLocation()
        local best,d=0,1500^2
        for id,item in pairs(copies) do
            if now>item.expires then copies[id]=nil
            elseif item.p then
                local r=distance(item.p,p)
                if (not item.defer or item.defer<now) and (r<d or (r==d and id<best)) then best,d=id,r end
            end
        end
        if not packet or out.patient>=2 or out.progress>0 then return end
        local wanted=packet.collect
        if wanted~=request then
            request=wanted
            local item=copies[wanted]
            if wanted~=0 and wanted==shown and item and item.p and distance(p,item.p)<=215^2 and b:GetHealth()>0 then
                if item.kind=="manifest" then
                    if out.patient==0 and choices.take(pc,b,item,wanted) then copies[wanted]=nil end
                elseif item.kind~="ammo" then
                    copies[wanted]=nil
                    if item.kind=="gold" and not initialGold then copies[wanted]=item return end
                    local gain,before=Loot.grant(c,item,log)
                    if before and item.kind=="gold" then before=before-initialGold end
                    if gain and gain>0 then
                        notify(c,"award",wanted,string.format("%s %d %d",item.kind,before,gain))
                    elseif gain==0 then
                        item.defer=now+2
                        copies[wanted]=item
                        notify(c,"full",wanted,0)
                    end
                else
                    local gun=held(b,packet,out)
                    if gun then
                        -- Guest conversion can return success with no change.
                        -- Cap each reserve separately and spend the copy once.
                        local a=reserve(gun,item.count)
                        local other=reserve(stored(b,gun),item.count)
                        if a and other and same(a.attr,other.attr) then other=nil end
                        if a and (a.add>0 or other and other.add>0) then
                            copies[wanted]=nil
                            local first=credit(a)
                            local extra=credit(other)
                            local gain=first+extra
                            log("ammo result "..wanted.." gain="..gain.." capacity="..a.room.." held="..first.." stowed="..extra)
                            notify(c,"got",wanted,gain)
                        elseif a then item.defer=now+2 notify(c,"full",wanted,0) end
                    end
                end
            end
        end
        if not copies[best] then best=0 end
        if best~=shown or best>0 and now>=nextHint then
            if best~=shown and best>0 then log("ammo offered "..best) end
            shown,nextHint=best,now+0.8
            if best==0 then notify(c,"hide",0,0)
            else
                local q=copies[best].p
                notify(c,"show",best,string.format("%s %.0f %.0f %.0f",copies[best].kind,q.X,q.Y,q.Z))
            end
        end
    end
end
local function guest(gs,ue,log)
    local initialGold
    local owner,id,point,seen,message,untilTime,last,held,sendUntil
    local category,claimed,receipts=nil,{},{}
    local hint=require("Prompt").new(log,true)
    local label=require("Marker").new(log,"guest")
    local key={KeyName=FName("E")}
    local function receive(ctx,text,kind)
        if not owner or kind:get():ToString()~=tag or ctx:get():GetAddress()~=owner then return end
        local value=text:get()
        local line=type(value)=="string" and value or value:ToString()
        if #line>68 then return end
        local n,k,x,y,z=line:match("^show (%d+) (%a+) (%-?%d+) (%-?%d+) (%-?%d+)$")
        if n then
            n,x,y,z=tonumber(n),tonumber(x),tonumber(y),tonumber(z)
            if Loot.name(k) and n>0 and n<=4096 and math.max(math.abs(x),math.abs(y),math.abs(z))<200000 then
                if id~=n then log("ammo received "..n) end
                category,id,point,seen=k,n,{X=x,Y=y,Z=z},last
            end
        elseif line=="hide 0 0" then id,point=nil,nil
        else
            local receipt,kind,before,gain=line:match("^award (%d+) (%a+) (%d+) (%d+)$")
            local num=tonumber(receipt)
            if num and num==id and kind==category and not claimed[num] then
                claimed[num]=true
                receipts[#receipts+1]={kind=kind,before=tonumber(before),gain=tonumber(gain)}
                return
            end
            local what,k,amount=line:match("^(%a+) (%d+) (%d+)$")
            if id==tonumber(k) and (what=="got" or what=="full") then
                message=what=="full" and (Loot.name(category).." FULL") or ("+"..amount.." AMMO")
                untilTime=last+1.5
                log("ammo feedback "..message)
            end
        end
    end
    RegisterHook("/Script/Engine.PlayerController:ClientMessage",function(...)
        local ok,err=pcall(receive,...)
        if not ok then log("ammo notice issue "..tostring(err)) end
    end)
    return function(pc,other,out,packet,now)
        owner,last=pc:GetAddress(),now
        initialGold=initialGold or require("NativeExit").gold(pc)
        for _,r in ipairs(receipts) do
            local base=r.kind=="gold" and initialGold or 0
            if Loot.receive(pc,r.kind,base+r.before,r.gain,log) then
                message="+"..r.gain.." "..Loot.name(r.kind)
                untilTime=now+1.5
                log("loot feedback "..message)
            end
        end
        receipts={}
        local p=pc.Pawn:K2_GetActorLocation()
        local show=packet and packet.patient<2 and packet.progress==0 and point and now-seen<2.2 and distance(p,point)<1600^2
        local close=show and distance(p,point)<195^2
        local down=pc:IsInputKeyDown(key)
        if close and down and not held and not pc.bShowMouseCursor and not gs:IsGamePaused(pc.Pawn)
            and not pc:IsMoveInputIgnored() and not pc:IsLookInputIgnored() then
            out.collect,sendUntil=id,now+0.4
            log("ammo requested "..id)
        elseif not close or not sendUntil or now>=sendUntil then out.collect=0 end
        held=down
        if show then
            label:show(gs,ue.GetWorld(),p,{X=point.X,Y=point.Y,Z=point.Z-153},false,Loot.name(category))
        elseif label.actor then label:show(gs,ue.GetWorld(),p,p,true,"AMMO") end
        local text=untilTime and now<untilTime and message or close and
            (category=="manifest" and "E    /    ABSORB FOR BOTH" or "E    /    PICK UP "..Loot.name(category)) or nil
        if hint:update(text) and text and valid(hint.text) then
            hint.text.Slot:SetAnchors({Minimum={X=0.5,Y=0.76},Maximum={X=0.5,Y=0.76}})
        end
    end
end
function Ammo.new(role,gs,ue,log)
    local choices=Manifest.new(role,gs,log)
    local drops=role=="host" and host(log,choices) or guest(gs,ue,log)
    return function(pc,b,out,packet,now)
        choices.update(pc,role=="host" and out or packet,now)
        drops(pc,b,out,packet,now)
    end
end
return Ammo
