-- Each confirmed loose ammo drop has one personal guest copy. Unreal
-- keeps the original host pickup. Only the authority reads item contents,
-- checks distance and ownership, and credits the guest's actual weapon.
local Ammo={}
local tag="VillageAmmo"
local function valid(o) return o and o:IsValid() end
local function same(a,b) return valid(a) and valid(b) and a:GetAddress()==b:GetAddress() end
local function distance(p,q) return (p.X-q.X)^2+(p.Y-q.Y)^2+(p.Z-q.Z)^2 end
local function measure(o)
    if not valid(o) or not o:HasAuthority() or o.bReplicates or o.bHidden or o.bLocked or o.bPicked or
        o:GetClass():GetFName():ToString()~="AmmoDrop_C" or #o.ItemsToDrop~=1 then return end
    local count
    o.ItemsToDrop:ForEach(function(_,v) count=v:get().ItemCount end)
    if count and count>0 and count<=1000 and count%1==0 then return count end
end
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
local function host(log)
    local seen,copies,nextScan,serial,shown,nextHint,request={},{},0,0,0,0,0
    local function scan(now)
        if now<nextScan then return end
        nextScan=now+0.2
        for _,o in ipairs(FindAllOf("AmmoDrop_C") or {}) do
            local key=valid(o) and o:GetFullName()
            if key and key:find(" /Game/Maps/Village/",1,true) then
                local id=seen[key]
                local count=(not id or copies[id]) and measure(o)
                if not id and count and serial<4096 then
                    serial=serial+1
                    id=serial
                    seen[key]=id
                    copies[id]={count=count,expires=now+math.min(3600,o:GetRemainingTimeToLive())}
                    log("ammo copy "..id.." units="..count)
                end
                if id and copies[id] and count then
                    local p=o:K2_GetActorLocation()
                    copies[id].p={X=p.X,Y=p.Y,Z=p.Z}
                end
            end
        end
    end
    local function notify(c,kind,id,v)
        c:ClientMessage(string.format("%s %d %s",kind,id,v),FName(tag),0.1)
    end
    return function(pc,b,out,packet,now)
        if not b:HasAuthority() or b:IsLocallyControlled() or not valid(b:GetController()) or not same(b:GetController().Pawn,b) then return end
        scan(now)
        local c=b:GetController()
        local p=b:K2_GetActorLocation()
        local best,d=0,1500^2
        for id,item in pairs(copies) do
            if now>item.expires then copies[id]=nil
            elseif item.p then
                local r=distance(item.p,p)
                if r<d then best,d=id,r end
            end
        end
        if not packet or out.patient>=2 or out.progress>0 then return end
        local wanted=packet.collect
        if wanted~=request then
            request=wanted
            local item=copies[wanted]
            if wanted~=0 and wanted==shown and item and item.p and distance(p,item.p)<=215^2 and b:GetHealth()>0 then
                local gun=b:GetWeapon()
                if valid(gun) and same(gun:GetOwner(),b) and same(gun.MyPawn,b) and gun:HasAuthority()
                    and gun:GetClass():GetFName():ToString()=="BP_HandCannon_Medium_C" and gun:IsEquipped() then
                    local before,max=gun:GetCurrentAmmo(false),gun:GetMaxAmmo()
                    local room=math.floor(max-before)
                    if room>0 then
                        -- The replicated guest gun reports a zero conversion rate.
                        -- Its native pickup and regeneration can both return
                        -- success without changing the reserve. Bound the write
                        -- to this single gun and never modify the loaded clip.
                        local a=getReserve(gun)
                        if a and a.CurrentAmmo==before and before>=0 and max<=1000 and
                            a.CurrentAmmoInClip==gun:GetCurrentAmmoInClip() then
                            local qty=math.min(room,item.count)
                            copies[wanted]=nil
                            a.CurrentAmmo=before+qty
                            gun:ForceNetUpdate()
                            local gain=gun:GetCurrentAmmo(false)-before
                            log("ammo result "..wanted.." gain="..gain.." capacity="..room)
                            if gain==qty then notify(c,"got",wanted,qty) end
                        end
                    else notify(c,"full",wanted,0) end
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
                notify(c,"show",best,string.format("%.0f %.0f %.0f",q.X,q.Y,q.Z))
            end
        end
    end
end
local function guest(gs,ue,log)
    local owner,id,point,seen,message,untilTime,last,held,sendUntil
    local hint=require("Prompt").new(log,true)
    local label=require("Marker").new(log,"guest")
    local key={KeyName=FName("E")}
    local function receive(ctx,text,kind)
        if not owner or kind:get():ToString()~=tag or ctx:get():GetAddress()~=owner then return end
        local value=text:get()
        local line=type(value)=="string" and value or value:ToString()
        if #line>68 then return end
        local n,x,y,z=line:match("^show (%d+) (%-?%d+) (%-?%d+) (%-?%d+)$")
        if n then
            n,x,y,z=tonumber(n),tonumber(x),tonumber(y),tonumber(z)
            if n>0 and n<=4096 and math.max(math.abs(x),math.abs(y),math.abs(z))<200000 then
                if id~=n then log("ammo received "..n) end
                id,point,seen=n,{X=x,Y=y,Z=z},last
            end
        elseif line=="hide 0 0" then id,point=nil,nil
        else
            local what,k,amount=line:match("^(%a+) (%d+) (%d+)$")
            if id==tonumber(k) and (what=="got" or what=="full") then
                message=what=="full" and "AMMO FULL" or ("+"..amount.." AMMO")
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
            label:show(gs,ue.GetWorld(),p,{X=point.X,Y=point.Y,Z=point.Z-153},false,"AMMO")
        elseif label.actor then label:show(gs,ue.GetWorld(),p,p,true,"AMMO") end
        local text=untilTime and now<untilTime and message or close and "E    /    PICK UP AMMO" or nil
        if hint:update(text) and text and valid(hint.text) then
            hint.text.Slot:SetAnchors({Minimum={X=0.5,Y=0.76},Maximum={X=0.5,Y=0.76}})
        end
    end
end
function Ammo.new(role,gs,ue,log)
    if role=="host" then return host(log) end
    return guest(gs,ue,log)
end
return Ammo
