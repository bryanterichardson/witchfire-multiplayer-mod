-- This visit only. Arm one native second chance on the server for each
-- verified owner. A fall requires the actual consumption of that life.
local Revive={}
local function valid(o) return o and o:IsValid() end
local function same(x,y) return valid(x) and valid(y) and x:GetAddress()==y:GetAddress() end
local function vitals(b)
    local a=b:GetDimensionAbilitySystemComponent()
    if not valid(a) then return end
    local hp,n=nil,0
    a.SpawnedAttributes:ForEach(function(_,entry)
        local h=entry:get()
        if valid(h) and h:GetClass():GetFName():ToString()=="DimensionHealthAttribSet" then hp,n=h,n+1 end
    end)
    if n==1 then return hp end
end
local function owner(b)
    local c=b:GetController()
    local h=vitals(b)
    if not valid(c) or not same(c.Pawn,b) or not b:HasAuthority() or not valid(h) or
        not valid(c.PlayerState) or not same(c.PlayerState.PawnPrivate,b) or b:GetHealth()<=0 or
        h.Lives~=1 or h.ReviveHealthPercentage~=0.5 or b:CanRevive() then return end
    return {body=b,hp=h,pc=c,original=h.ReviveHealthPercentage}
end
local function reserve(r)
    r.hp.ReviveHealthPercentage=0.35
    r.factor=r.hp.ReviveHealthPercentage
    r.hp.Lives=2
    assert(math.abs(r.factor-0.35)<0.0001 and r.body:CanRevive(),"reserve rejected")
end
local function free(r)
    local b,h=r.body,r.hp
    if not valid(b) then return end
    if valid(h) and same(vitals(b),h) and h.ReviveHealthPercentage==r.factor then
        if h.Lives==2 then h.Lives=1 end
        h.ReviveHealthPercentage=r.original
    end
    if r.down then
        b.bCanBeDamaged=r.damage
        if r.collision then b:SetActorEnableCollision(true) end
        if same(b.CharacterMovement,r.m) and r.m.MovementMode==0 then
            r.m:SetMovementMode(r.mode,r.custom)
        end
        r.down=nil
    end
end
local function secure(r,index,log)
    local b,h=r.body,r.hp
    local m=b.CharacterMovement
    local goal=b:GetMaxHealth()*0.35
    local actual=b:GetHealth()
    assert(actual>0 and goal>0 and not b:CanRevive() and valid(m),"invalid reserve")
    if not r.down then
        assert(actual<=goal+0.02 and b:GetActorEnableCollision() and m.MovementMode~=0,"unexpected reserve state")
        r.m,r.mode,r.custom=m,m.MovementMode,m.CustomMovementMode
        r.damage,r.collision=b.bCanBeDamaged,b:GetActorEnableCollision()
        r.down=true
        log("rescue down seat="..index)
    end
    assert(same(m,r.m),"movement replaced")
    -- A native revival can re-enable collision or movement on a later
    -- frame. Reassert just the flags that changed while this life is held.
    if b.bCanBeDamaged then b.bCanBeDamaged=false end
    if m.MovementMode~=0 then m:DisableMovement() end
    if b:GetActorEnableCollision() then b:SetActorEnableCollision(false) end
    if math.abs(goal-actual)>0.02 then
        assert(math.abs(actual-h.Health)<0.02,"unconfirmed health")
        h.Health=goal
    end
    assert(math.abs(goal-b:GetHealth())<=0.02 and not b.bCanBeDamaged and
        not b:GetActorEnableCollision() and m.MovementMode==0,"downed state unavailable")
end

-- One continuous hold. A release counter also covers a missed key-up
-- sample. A stale client or a lost tick can never finish a rescue.
local function progress(pending,now,health,distance,held,counter)
    if not held or distance>200 or health<=0 then return nil,0 end
    if not pending or now<pending.last or now-pending.last>0.25 or health<pending.health
        or counter~=pending.counter then
        pending={start=now,counter=counter}
    end
    pending.last,pending.health=now,health
    if now>=pending.start+4 then return pending,100 end
    return pending,math.min(99,math.floor((now-pending.start)*25))
end
local function distance(a,b)
    local x,y=a:K2_GetActorLocation(),b:K2_GetActorLocation()
    return math.sqrt((x.X-y.X)^2+(x.Y-y.Y)^2+(x.Z-y.Z)^2)
end
function Revive.new(role,gs,log)
    local seat=role=="host" and 1 or 2
    local armed,watch,hold,last,seen,blocked,exited,previous,issued
    local retarget=role=="host" and require("NativeThreat").new(log)
    local hint=require("Prompt").new(log)
    local key={KeyName=FName("H")}
    local function release()
        if not watch then return end
        local r=watch
        watch=nil
        local pc=r.pc
        if valid(pc) then
            if same(pc.Pawn,r.own) then
                if valid(r.camera) and same(pc:GetViewTarget(),r.camera) then pc:SetViewTargetWithBlend(r.own,0,0,0,false) end
                if r.locked then pc:SetInputEnabled(true) end
                r.own:EnableInput(pc)
                log("rescue camera released "..tostring(same(pc:GetViewTarget(),r.own)).." extra="..(r.between or 0))
            end
            pc:SetIgnoreMoveInput(false)
            pc:SetIgnoreLookInput(false)
        end
        if valid(r.camera) then r.camera:K2_DestroyActor() end
    end
    local pace=role=="guest" and require("NativeRecovery").new(require("UEHelpers"),log)
    local function stop()
        if pace then pace(nil,0) end
        if armed then
            for _,r in ipairs(armed) do pcall(free,r) end
            armed=nil
        end
        release()
        hint:update(nil)
    end
    -- Follow the native replicated position between relay updates. Smooth
    -- only the step in aim, choosing the short arc across north.
    local function transform(r,now)
        local dt=r.at and now-r.at or 1
        local blend=dt>=0 and dt<0.25 and 1-math.exp(-31*dt) or 1
        r.at=now
        r.yaw=r.yaw and r.yaw+((r.targetYaw-r.yaw+180)%360-180)*blend or r.targetYaw
        r.pitch=r.pitch and r.pitch+(r.targetPitch-r.pitch)*blend or r.targetPitch
        local p=r.peer:K2_GetActorLocation()
        local yaw=r.yaw
        local pitch=r.pitch
        local c,s=math.cos(math.rad(yaw)),math.sin(math.rad(yaw))
        local arm=175*math.cos(math.rad(pitch))
        local pos={X=p.X-arm*c-44*s,Y=p.Y-arm*s+44*c,Z=p.Z+99-175*math.sin(math.rad(pitch))}
        local rot={Yaw=yaw,Pitch=pitch-9,Roll=0}
        return pos,rot
    end
    local function sample(r)
        if watch~=r or not valid(r.pc) or not same(r.pc.Pawn,r.own) or not valid(r.peer)
            or not valid(r.camera) or not same(r.pc:GetViewTarget(),r.camera) then return true end
        local now=gs:GetRealTimeSeconds(r.pc)
        if now-r.sample>0.25 then return true end
        if now-r.at>0.005 then
            local pos,rot=transform(r,now)
            r.camera:K2_SetActorLocationAndRotation(pos,rot,false,{},true)
            r.between=(r.between or 0)+1
        end
        return false
    end
    local streaming
    local function endFire(g)
        local m=g:GetStateMachineComponent()
        if not valid(m) then return end
        local function held()
            for name,state in pairs(m:GetAllInputActionStates()) do
                if name:get():ToString()=="Fire" then return state:get()==0 end
            end
        end
        if not held() then return end
        -- Use the complete native definition, including its input type.
        -- An action name alone leaves the automatic trigger latched.
        local cache=m:GetInputActionCache()
        local states=cache.InputStates
        local changed
        local function releaseKey(_,row)
            local ok,v=pcall(function() return row:get() end)
            local entry=ok and v or row
            if entry.ActionName:ToString()=="Fire" and entry.KeyEvent==0 then
                entry.KeyEvent=1 -- IE_Released on this build
                m:ProcessInputAction(entry)
                changed=true
            end
        end
        if type(states)=="table" then
            for i,v in pairs(states) do releaseKey(i,v) end
        else states:ForEach(releaseKey) end
        if changed and not held() then log("rescue released fire "..g:GetClass():GetFName():ToString()) end
    end
    local function lock(pc,other,now)
        local b=pc.Pawn
        if not watch then watch={pc=pc,own=b,peer=other} end
        assert(same(watch.own,b) and same(watch.pc,pc) and b:IsLocallyControlled() and
            same(b:GetController(),pc),"downed controller changed")
        -- Disabling input while Fire is held can swallow the release.
        -- Send the native release before locking, including on the final
        -- fall. A late equip or an automatic restart needs its own release.
        local g=b:GetWeapon()
        if valid(g) and same(g.MyPawn,b) and same(g:GetOwner(),b) and
            (watch.gun~=g:GetAddress() or now>=watch.retry) then
            watch.gun,watch.retry=g:GetAddress(),now+0.25
            endFire(g)
        end
        if not watch.locked then
            pc:SetIgnoreMoveInput(true)
            pc:SetIgnoreLookInput(true)
            pc.Pawn:DisableInput(pc)
            pc:SetInputEnabled(false)
            watch.locked=true
        end
    end
    local function follow(pc,other,packet,now)
        lock(pc,other,now)
        watch.targetYaw=packet.yaw
        watch.targetPitch=math.max(-44,math.min(32,packet.pitch))
        watch.sample=now
        local pos,rot=transform(watch,now)
        if not valid(watch.camera) then
            local cl=StaticFindObject("/Script/Engine.CameraActor")
            local tr={Translation=pos,Rotation={X=0,Y=0,Z=0,W=1},Scale3D={X=1,Y=1,Z=1}}
            local cam=gs:BeginDeferredActorSpawnFromClass(pc,cl,tr,1,CreateInvalidObject())
            assert(valid(cam),"spectator camera unavailable")
            watch.camera=cam
            cam:SetActorEnableCollision(false)
            gs:FinishSpawningActor(cam,tr)
            watch.start=now
            if not streaming then
                streaming=true
                -- Use one callback for the whole visit. Some game builds
                -- continue dispatching a loop after it returns true.
                LoopInGameThreadWithDelay(10,function()
                    local r=watch
                    if r and not r.skip then
                        local ok=pcall(sample,r)
                        if not ok then r.skip=true log("rescue camera interpolation stopped") end
                    end
                    return false
                end)
            end
        end
        watch.camera:K2_SetActorLocationAndRotation(pos,rot,false,{},true)
        if not same(pc:GetViewTarget(),watch.camera) then pc:SetViewTargetWithBlend(watch.camera,0,0,0,false) end
        if not watch.seen and now-watch.start>0.3 and same(pc:GetViewTarget(),watch.camera) then
            local cam=pc.PlayerCameraManager
            local angle=(cam:GetCameraRotation().Pitch+180)%360-180
            if math.abs(angle-rot.Pitch)<3 then
                watch.seen=true
                log(string.format("rescue camera following pitch=%.1f target=%.1f",angle,rot.Pitch))
            end
        end
    end
    local function keydown(pc,a,b)
        return not pc.bShowMouseCursor and not gs:IsGamePaused(a) and not pc:IsMoveInputIgnored()
            and not pc:IsLookInputIgnored() and distance(a,b)<=200 and pc:IsInputKeyDown(key)
    end
    local function authority(pc,other,out,packet,now)
        if not armed then
            if not packet or blocked then return end
            local a,b=owner(pc.Pawn),owner(other)
            if not a or not b then
                blocked=true
                log("rescue unavailable, keeping normal death")
                return
            end
            armed={a,b}
            reserve(a)
            reserve(b)
            log("rescue armed for both")
        end
        local patient=0
        for i,r in ipairs(armed) do
            local b,h=r.body,r.hp
            assert(same(b,i==1 and pc.Pawn or other) and same(b:GetController(),r.pc) and
                same(r.pc.Pawn,b) and same(vitals(b),h) and h.ReviveHealthPercentage==r.factor and
                (h.Lives==1 or h.Lives==2 and not r.down),"rescue ownership changed")
            if h.Lives==1 then
                secure(r,i,log)
                patient=patient+i
            end
        end
        if patient~=out.patient then
            out.fall=out.fall+1
            out.patient,out.progress,hold=patient,0,nil
        end
        if patient==0 or patient==3 then return end
        local r,user=armed[patient],armed[3-patient]
        if retarget then
            local ok,err=pcall(retarget,now,r.body,user.body)
            if not ok then retarget=nil log("retarget unavailable "..tostring(err)) end
        end
        local held,counter=false,0
        if patient==2 then
            held=packet~=nil and keydown(pc,pc.Pawn,other)
        elseif packet and packet.fall==out.fall then
            held,counter=packet.held,packet.release
        end
        local before=out.progress
        local range=distance(pc.Pawn,other)
        hold,out.progress=progress(hold,now,user.body:GetHealth(),range,held and not gs:IsGamePaused(pc.Pawn),counter)
        if before>0 and out.progress==0 then log("rescue interrupted") end
        if out.progress==100 then
            local goal=r.body:GetMaxHealth()*0.35
            assert(math.abs(goal-r.body:GetHealth())<0.02,"health changed")
            free(r)
            assert(r.body:GetActorEnableCollision() and r.body.CharacterMovement.MovementMode~=0 and
                r.hp.Lives==1 and r.hp.ReviveHealthPercentage==r.original,"patient not released")
            reserve(r)
            log(string.format("rescue complete seat=%d fall=%d hold=%.2f range=%.1f health=35%%",patient,out.fall,now-hold.start,range))
            out.patient,out.progress,hold=0,0,nil
        end
    end
    local waiting
    local function update(pc,other,out,packet,now)
        if exited then return end
        if packet then
            if waiting then
                log(string.format("contact restored after %.1fs",now-seen))
                waiting=nil
                hint:update(nil)
            end
            last,seen=packet,now
        end
        if not seen then return end
        if pace then pace(pc,now-seen) end
        if now-seen>=60 then error("missing teammate state") end
        if seat==1 then authority(pc,other,out,packet,now) end
        local state=seat==1 and out or last
        local i=state.patient
        if seat==2 then
            out.fall=state.fall
            local on=i==1 and packet~=nil and keydown(pc,pc.Pawn,other)
            if out.held and not on then out.release=out.release+1 end
            out.held=on
        end
        if i==3 then
            lock(pc,other,now)
            hint:update("BOTH DOWN    /    EXPEDITION ENDED")
            if not issued then issued=now log("rescue wipe") end
            if now-issued>=2 then log("team defeated") log("visit ended") exited=true end
            return
        end
        if now-seen>=1.5 then
            if not waiting then log("waiting for teammate connection") waiting=true end
            if i==seat then follow(pc,other,last,now) else release() end
            hint:update("CONNECTION INTERRUPTED    /    WAITING FOR TEAMMATE")
            previous=i
            return
        end
        if i==seat then
            follow(pc,other,last,now)
            hint:update(state.progress>0 and ("REVIVING    "..state.progress.."%") or "DOWNED    /    WATCHING TEAMMATE")
        else
            release()
            if i==0 then
                if previous and previous~=0 then hint:update(nil) log("rescue clear") end
            else
                local range=distance(pc.Pawn,other)
                hint:update(range>200 and ("TEAMMATE DOWN    /    "..math.ceil(range/100).." m")
                    or state.progress>0 and ("HOLD H    /    REVIVING    "..state.progress.."%")
                    or "HOLD H TO REVIVE")
            end
        end
        previous=i
    end
    return function(...)
        if exited then return end
        local ok,err=pcall(update,...)
        if not ok then
            exited=true
            local active=watch or armed
            pcall(stop)
            log("rescue stopped "..tostring(err))
            if active then log("visit ended") end
        end
    end,stop
end
return Revive
