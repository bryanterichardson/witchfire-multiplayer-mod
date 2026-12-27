-- Disposable native pair only. Position both pawns at the real exit.
do
    local step,last,placed=0,nil,false
    local function approach()
        if levelName~="Prologue" or not playing or not marked("home") or not valid(peer) then return end
        if marked("closing") or departure then return true end
        local w=ue.GetWorld()
        local pc=valid(w) and gs:GetPlayerController(w,0)
        if not valid(pc) or not valid(pc.Pawn) or not pc.Pawn:IsLocallyControlled() then return end
        step=step+1
        if step>95 then return true end
        local part
        for _,c in ipairs(FindAllOf("DimensionInteractionComponent") or {}) do
            local a=valid(c) and c:GetOwner()
            if valid(a) and a:GetFullName():match("^BP_LevelChangeInteraction_C /Game/Maps/Prologue/") then
                if part then error("multiple passages") end
                part=c
            end
        end
        if not valid(part) then return end
        local door=part:GetOwner()
        local p=door:K2_GetActorLocation()
        local function position(b)
            local q=b:K2_GetActorLocation()
            return math.floor(math.sqrt((q.X-p.X)^2+(q.Y-p.Y)^2+(q.Z-p.Z)^2))
        end
        if step==1 then log("passage start "..door:GetFullName().." at "..p.X.."/"..p.Y.."/"..p.Z) end
        if role=="host" and step>4 and step%12==5 and not placed and same(pc,pc.Pawn:GetController()) then
            local function move(b,offset,dist)
                local yaw=door:K2_GetActorRotation().Yaw+offset
                local r={Roll=0,Pitch=-12,Yaw=yaw-180}
                for _,z in ipairs({110,170,275}) do
                    local dest={X=p.X+dist*math.cos(math.rad(yaw)),Y=p.Y+dist*math.sin(math.rad(yaw)),Z=p.Z+z}
                    if b:HasAuthority() and b:K2_TeleportTo(dest,r) then
                        if same(b,pc.Pawn) then pc:SetControlRotation(r) end
                        return true
                    end
                end
            end
            local angles={180,0,90,-90,135,45,-45,-135}
            local offset=angles[math.floor(step/12)+1]
            if offset then move(peer,offset+50,275) move(pc.Pawn,offset,125) end
        end
        local input=part:GetCurrentActiveInput()
        local here=same(part.CollidingController,pc)
        local allowed=here and part.bInteractionEnabled and part.bInteractionVisible and part.bInteractionInputEnabled and
            type(input)=="number" and input>=0 and input<=2 and part:CanStartAnyInteractionForController(pc,input)
        if allowed and position(peer)<400 then placed=true end
        local state="passage check "..position(pc.Pawn).."/"..position(peer).." here="..tostring(here)..
            " enabled="..tostring(part.bInteractionEnabled).." input="..tostring(part.bInteractionInputEnabled)..
            " allowed="..tostring(allowed)
        if state~=last then log(state) last=state end
    end
    LoopInGameThreadWithDelay(160,function()
        local ok,done=pcall(approach)
        if not ok then log("passage failed "..tostring(done)) return true end
        return done==true
    end)
end
