-- Test only. Walk toward the natural approach, track a visible target and
-- ask the external window driver for one click. Never relocate a pawn,
-- spawn a target, apply damage or alter health, inventory or mission state.
return function(role,dir,ue,log,watch)
    local function valid(o) return o and o:IsValid() end
    local function kind(o) return valid(o) and o:GetClass():GetFName():ToString() or "" end
    local function name(o) return o:GetFName():ToString() end
    local function distance(a,b) return math.sqrt((a.X-b.X)^2+(a.Y-b.Y)^2+(a.Z-b.Z)^2) end
    local function angle(a,b)
        local x,y=b.X-a.X,b.Y-a.Y
        return {Yaw=math.deg(math.atan(y,x)),Pitch=math.deg(math.atan(b.Z+8-a.Z,math.sqrt(x*x+y*y))),Roll=0}
    end
    local attempts={}
    local started,step,prior,march,focused,shots=false,0,{},0,nil,0
    local axis,stopped,last,turn,defend,began
    local heading=role=="guest" and -22 or -26
    LoopInGameThreadWithDelay(1,function()
        if watch then return true end
        if stopped or not axis then return stopped==true end
        local world=ue.GetWorld()
        if valid(world) and world:GetAddress()==axis.world then
            local c=ue.GetGameplayStatics():GetPlayerController(world,0)
            if valid(c) and valid(c.Pawn) and c.Pawn:GetAddress()==axis.pawn and c.Pawn:IsLocallyControlled() then
                c.Pawn:AddMovementInput(axis.vector,1.0,false)
            end
        end
        return false
    end)
    local function test()
        axis=nil
        if not started and watch then
            if not watch() then return false end
            defend,began,started=true,os.time(),true
            log("trial begin "..role)
        end
        if not started then
            local f=io.open(dir.."approach.local","r")
            if not f then return false end
            defend=f:read("*l")=="defend"
            began=os.time()
            f:close()
            started=true
            log("trial begin "..role)
        end
        step=step+1
        local holding=watch or defend and os.time()-began<1200
        if watch and os.time()-began>=1130 then log("trial done "..role) return true end
        local w=ue.GetWorld()
        local gs=ue.GetGameplayStatics()
        local c=gs:GetPlayerController(w,0)
        if not valid(c) or kind(c.Pawn)~="BPDimensionPlayerCharacter_C" or #ue.GetAllPlayerStates()~=2 or
           not w:GetFullName():find("/Game/Maps/Village/",1,true) or not c.Pawn:IsLocallyControlled() or
           c.Pawn:GetHealth()<=0 then log("trial ended player unavailable") return true end
        local b=c.Pawn
        local eye=c.PlayerCameraManager:GetCameraLocation()
        local me=b:K2_GetActorLocation()
        -- A visible patrol outside the old 63.5 m cutoff could hold
        -- focus while closer archers fired. Use the held gun's range
        -- for both aiming and firing, with a small preference for keeping
        -- the same opponent. Keep the walking drill's shorter ranges.
        local limit=7800
        if watch then
            local held=b:GetWeapon()
            limit=valid(held) and held:IsEquipped() and math.min(10000,held:GetMaxRange()) or 0
        end
        local selected,range,look,best=nil,limit,nil,limit
        local seen,info={},{}
        for _,o in ipairs(FindAllOf("DimensionCharacter") or {}) do
            if valid(o) and kind(o)~="BPDimensionPlayerCharacter_C" and o.bReplicates and
                o:HasAuthority()==(role=="host") and o:GetFullName():find("/Game/Maps/Village/",1,true) then
                local p=o:K2_GetActorLocation()
                local d,hp,id=distance(p,eye),o:GetHealth(),name(o)
                local los=d<limit and hp>0 and c:LineOfSightTo(o,eye,false)
                -- Conserve the test magazines if a distant patrol remains
                -- visible but no damage lands. A closer approach or a real
                -- decrease in health makes that target eligible again.
                local stalled=attempts[id]
                if stalled and (hp<stalled.hp or d<stalled.distance-1000) then
                    attempts[id],stalled=nil,nil
                end
                if d<11000 then
                    seen[id]=hp
                    if prior[id] and prior[id]~=hp then log("trial health "..id.." "..prior[id].." -> "..hp) end
                    info[#info+1]=string.format("%s/%d/%.0f/%.0f/%.0f/%s",id,math.floor(hp),p.X,p.Y,p.Z,tostring(los))
                end
                local priority=d
                if id==focused then priority=watch and d-400 or -1 end
                if los and (not stalled or stalled.count<4) and priority<best then
                    selected,range,look,best=id,d,angle(eye,p),priority
                end
            end
        end
        prior=seen
        if step%(selected and 8 or 40)==1 then
            log(string.format("trial sample %d at=%.0f/%.0f/%.0f hp=%.1f foes=%s",step,me.X,me.Y,me.Z,b:GetHealth(),table.concat(info,",")))
        end
        if (not defend and (step>1040 or shots>=10)) or (defend and os.time()-began>1265) then log("trial done "..role) return true end
        focused=selected
        if look then c:SetControlRotation(look) end
        if not holding and (not selected or range>2700) and march<650 then
            -- Follow the bank. When terrain blocks a straight walk, sidestep
            -- toward the opening. Keep a clear shot in the camera while moving.
            if march%18==0 then
                if last and distance(me,last)<70 then
                    turn=march+50
                    heading=heading-55
                    if heading < -140 then heading=30 end
                end
                last={X=me.X,Y=me.Y,Z=me.Z}
            end
            if not turn or march>turn then
                heading=(me.X < -13800 and -23 or (me.Y>1350 and -60 or 0))+(role=="guest" and 3 or -3)
            end
            local yaw=(not turn or march>turn) and look and look.Yaw or heading
            if not look then c:SetControlRotation({Yaw=yaw,Pitch=0,Roll=0}) end
            axis={world=w:GetAddress(),pawn=b:GetAddress(),vector={X=math.cos(math.rad(yaw)),Y=math.sin(math.rad(yaw)),Z=0}}
            march=march+1
        end
        local interval=watch and 10 or 18
        if selected and range<(watch and limit or 4800) and step%interval==(role=="guest" and 3 or (watch and 8 or 12)) then
            local gun=b:GetWeapon()
            if valid(gun) and gun:IsEquipped() and gun:IsIdle() and gun:GetCurrentAmmoInClip()>0 then
                if watch and range>=4500 then
                    local progress=attempts[selected] or {hp=seen[selected],distance=range,count=0}
                    progress.count=progress.count+1
                    attempts[selected]=progress
                end
                shots=shots+1
                log("trial trigger "..shots.." "..selected.." distance="..math.floor(range))
            elseif watch and valid(gun) and gun:IsEquipped() and gun:IsIdle() and gun:GetAmmoToReload()>0 then
                log("trial reload "..step)
            end
        elseif not selected and step%100==0 then
            local gun=b:GetWeapon()
            if valid(gun) and gun:IsEquipped() and gun:IsIdle() and gun:GetAmmoToReload()>0 then
                log("trial reload "..step)
            end
        end
        return false
    end
    LoopInGameThreadWithDelay(45,function()
        if stopped then return true end
        local ok,done=pcall(test)
        stopped=not ok or done==true
        if not ok then log("trial error "..tostring(done)) return true end
        return done
    end)
end
