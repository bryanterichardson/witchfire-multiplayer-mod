-- Use the installed hand cannon's own cues if the guest did not load its
-- sound table. These local effects cannot create hits, fire a gun or spend ammo.
local Feedback={}
local function valid(o) return o and o:IsValid() end
local ids=require("NativeEquipment").ids
local variants={BP_HandCannon_Medium_C="Medium",BP_HandCannon_Light_C="Light",BP_HandCannon_Heavy_C="Heavy"}
local function play(gs,body,event,log,gun)
    local kind=variants[gun:GetClass():GetFName():ToString()]
    if not kind then return end
    local asset="A_HC_"..kind.."_"..event.."_Cue"
    local path="/Game/Characters/Weapons/HandCannon_"..kind.."/SFX/"..asset.."."..asset
    local clip=StaticFindObject(path)
    if not valid(clip) then return end
    local empty=CreateInvalidObject()
    if body:IsLocallyControlled() then
        gs:PlaySound2D(body,clip,1,1,0,empty,empty,false)
    else
        gs:PlaySoundAtLocation(body,clip,body:K2_GetActorLocation(),body:K2_GetActorRotation(),1,1,0,empty,empty,empty)
    end
    log("shot audio "..event)
end
local function flash(gs,b,g,packet,log)
    local m=g.Mesh3P
    if not valid(m) or not m:IsVisible() then return end
    local point=m:GetSocketLocation(FName("Muzzle"))
    local yaw,pitch=math.rad(packet.yaw),math.rad(packet.pitch)
    local x,y,z=math.cos(pitch)*math.cos(yaw),math.cos(pitch)*math.sin(yaw),math.sin(pitch)
    local length=math.min(g:GetMaxRange()>0 and g:GetMaxRange() or 12000,12000)
    local finish={X=point.X+x*length,Y=point.Y+y*length,Z=point.Z+z*length}
    local source=g:GetTrailLocation()
    if (source.X-point.X)^2+(source.Y-point.Y)^2+(source.Z-point.Z)^2>100^2 then
        log("partner trail origin unavailable")
        return
    end
    g:SpawnTrailEffect(finish)
    local fx=g:GetMuzzleFX()
    if valid(fx) then
        local a={Pitch=packet.pitch,Yaw=packet.yaw,Roll=0}
        local emitter=gs:SpawnEmitterAtLocation(b,fx,point,a,{X=1,Y=1,Z=1},true,0,true)
        log("partner flash "..tostring(valid(emitter)))
    end
    log("partner trail z="..math.floor(source.Z-b:K2_GetActorLocation().Z))
end
function Feedback.new(role,gs,log)
    local old,oldCount,oldTotal,reload,received,lastTime,reported
    local function update(pc,other,gun,out,packet,now)
        local b=pc.Pawn
        local g=b:GetWeapon()
        if valid(g) and ids[g:GetClass():GetFName():ToString()] then
            local interval=ids[g:GetClass():GetFName():ToString()]==5 and 0.08 or 0.18
            local count=g:GetCurrentAmmoInClip()
            local busy=g:IsReloading()
            local total=g:GetCurrentAmmo(false)
            if old==g:GetAddress() then
                -- Prediction can consume two rounds for one frame before
                -- the authoritative count arrives. Play feedback only once.
                if (count<oldCount or total<oldTotal) and count>=0 and total>=0 and not busy
                    and (not reported or now-reported>interval) then
                    reported=now
                    local aim=pc:GetControlRotation()
                    out.shot=out.shot+1
                    out.yaw,out.pitch=aim.Yaw,(aim.Pitch+180)%360-180
                    if not g:IsSoundDataLoaded() then play(gs,b,"FireNormal",log,g)
                    elseif role=="guest" then log("shot native sound table "..#g.WeaponSoundData.Sounds) end
                end
                if busy~=reload and not g:IsSoundDataLoaded() then
                    play(gs,b,busy and "Reload_Open" or "Reload_Close",log,g)
                end
            end
            if role=="guest" and old==g:GetAddress() and reload and not busy and g:IsSoundDataLoaded() then
                log("reload native sound table "..#g.WeaponSoundData.Sounds)
            end
            old,oldCount,oldTotal,reload=g:GetAddress(),count,total,busy
        end
        if not packet or not valid(other) then return end
        local fire=received and packet.shot>received and now-lastTime<0.5
        received,lastTime=packet.shot,now
        -- Native host effects already fire for guest shots.
        if role=="guest" and fire and valid(gun) then
            if not gun:IsSoundDataLoaded() then play(gs,other,"FireNormal",log,gun) end
            flash(gs,other,gun,packet,log)
        end
    end
    return update
end
return Feedback
