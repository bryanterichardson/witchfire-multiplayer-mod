-- Render only the other player's existing network pawn. Preserve its
-- skeleton, animation instance, collision and all local first-person meshes.
local Partner={}
local function valid(o) return o and o:IsValid() end
local function same(x,y) return valid(x) and valid(y) and x:GetAddress()==y:GetAddress() end
local function name(o) return valid(o) and o:GetFName():ToString() or "-" end
local function dress(b,log)
    local m=b.Mesh
    local legs=m.SkeletalMesh
    if name(legs)~="SK_Preyer_Legs" or not same(m:GetOwner(),b) then return false end
    local path="/Game/Characters/HERO/Preyer/SK_Preyer.SK_Preyer"
    local full=StaticFindObject(path)
    if not valid(full) then full=LoadAsset(path) end
    if not valid(full) or not same(full.Skeleton,legs.Skeleton) then return false end
    local previous=m:GetAnimInstance()
    if not valid(previous) then return false end
    local kind=previous:GetClass()
    m:SetSkeletalMesh(full,true)
    if not same(m.SkeletalMesh,full) or not valid(m:GetAnimInstance()) or
        not same(m:GetAnimInstance():GetClass(),kind) or not m:DoesSocketExist(FName("r_weapon")) then
        m:SetSkeletalMesh(legs,true)
        return false
    end
    log("partner model "..name(m.SkeletalMesh).." "..name(kind))
    return true
end
-- The remote owner's hand cannon exists on the guest even when GetWeapon
-- is empty. Match both ownership links. Do not edit the inventory or equip it.
local variants={"BP_HandCannon_Medium_C","BP_HandCannon_Light_C","BP_HandCannon_Heavy_C"}
local function findGun(b,variant)
    local gun
    for _,g in ipairs(FindAllOf(variants[variant]) or {}) do
        if valid(g) and same(g:GetOwner(),b) and same(g.MyPawn,b) and valid(g.Mesh3P) then
            if gun then return end
            gun=g
        end
    end
    return gun
end
local muzzle,grip
local function mount(b,g,log)
    local m=g.Mesh3P
    grip=grip or FName("r_weapon")
    muzzle=muzzle or FName("Muzzle")
    if not b.Mesh:DoesSocketExist(grip) or not m:DoesSocketExist(muzzle) then return end
    if not m:K2_AttachToComponent(b.Mesh,grip,2,2,2,false) then return end
    if not same(m:GetAttachParent(),b.Mesh) then return end
    m:SetOnlyOwnerSee(false)
    m:SetOwnerNoSee(false)
    m:SetHiddenInGame(false,false)
    m:SetVisibility(true,false)
    log("partner hand cannon "..m:GetAttachSocketName():ToString().." "..name(g:GetClass()).." mesh="..name(m.SkeletalMesh))
    return true
end
-- Align the trigger with the middle of the moving index finger after
-- orienting the barrel. Only translate this known third-person component.
local trigger,index2,index3
local function seatTrigger(m,b,measure)
    if name(m.SkeletalMesh)~="HandCannon2" or name(b.Mesh.SkeletalMesh)~="SK_Preyer" then return end
    trigger=trigger or FName("Trigga")
    index2=index2 or FName("r_index2")
    index3=index3 or FName("r_index3")
    if not m:DoesSocketExist(trigger) or not b.Mesh:DoesSocketExist(index2) or not b.Mesh:DoesSocketExist(index3) then return end
    local a,c=b.Mesh:GetSocketLocation(index2),b.Mesh:GetSocketLocation(index3)
    local t=m:GetSocketLocation(trigger)
    local root=m:K2_GetComponentLocation()
    local anchor=b.Mesh:GetSocketLocation(grip)
    local x,y,z=(a.X+c.X)/2,(a.Y+c.Y)/2,(a.Z+c.Z)/2
    local dest={X=root.X+x-t.X,Y=root.Y+y-t.Y,Z=root.Z+z-t.Z}
    if (dest.X-anchor.X)^2+(dest.Y-anchor.Y)^2+(dest.Z-anchor.Z)^2>18^2 then return end
    m:K2_SetWorldLocation(dest,false,{},true)
    if measure then
        local p=m:GetSocketLocation(trigger)
        return math.sqrt((x-p.X)^2+(y-p.Y)^2+(z-p.Z)^2)
    end
end
local function orient(m,b,mathLib,packet)
    local axis=m:GetSocketRotation(muzzle)
    local desired=packet and {Yaw=packet.yaw,Pitch=packet.pitch} or b:K2_GetActorRotation()
    local pitch=(desired.Pitch+180)%360-180
    local direction={Pitch=math.max(-85,math.min(85,pitch)),Yaw=desired.Yaw,Roll=0}
    -- Keep the grip on the animated hand, but use the gun's own barrel axis.
    local inverse=mathLib:NegateRotator(axis)
    local delta=mathLib:ComposeRotators(inverse,direction)
    local target=mathLib:ComposeRotators(m:K2_GetComponentRotation(),delta)
    m:K2_SetWorldRotation(target,false,{},true)
end
-- Only use sequences compatible with the installed full-body skeleton.
local function animator(log)
    local clips,pose,hidden,air={},nil,false,false
    local function play(mesh,key,rate)
        if pose==key then return end
        if clips[key]==nil then
            local path="/Game/Characters/Humans/Player/Animations/Body/preyer_"..key..".preyer_"..key
            local a=StaticFindObject(path)
            if not valid(a) then a=LoadAsset(path) end
            clips[key]=valid(a) and same(a.Skeleton,mesh.SkeletalMesh.Skeleton) and a or false
            if not clips[key] then log("pose absent "..key) end
        end
        local clip=clips[key]
        if not valid(clip) or clip.AdditiveAnimType~=0 then return end
        mesh:PlayAnimation(clip,true)
        mesh:SetPlayRate(rate)
        pose=key
        log("pose active "..key)
    end
    return function(b,m,down)
        if down~=hidden then
            hidden=down
            m:SetHiddenInGame(down,false)
        end
        if down then return play(b.Mesh,"resting_kneeling_loop",1) end
        local v=b:GetVelocity()
        local speed=math.sqrt(v.X*v.X+v.Y*v.Y)
        if b.CharacterMovement.MovementMode==3 then
            -- Keep the lead knee up through the apex. Use the actual
            -- replicated arc and resume the grounded gait on landing.
            if not air then
                pose,air=nil,true
                play(b.Mesh,"run_fwd",0.36)
                if pose=="run_fwd" then b.Mesh:SetPosition(0.16,false) end
                log("partner airborne")
            end
            return
        elseif air then
            air,pose=false,nil
            log("partner landed")
        end
        if speed<30 then return play(b.Mesh,"idle_combat",1) end
        local yaw=math.rad(b:K2_GetActorRotation().Yaw)
        local f=v.X*math.cos(yaw)+v.Y*math.sin(yaw)
        local r=v.Y*math.cos(yaw)-v.X*math.sin(yaw)
        local dir=math.abs(f)>=math.abs(r) and (f>=0 and "forward" or "backward") or (r>0 and "right" or "left")
        if speed>380 then return play(b.Mesh,"run_"..(dir=="forward" and "fwd" or dir=="backward" and "back" or dir),1) end
        play(b.Mesh,"combat_walk_"..dir,1)
    end
end
function Partner.new(log)
    local id,attempts,fitted,gun,disabled,reported,tool
    local measured,skipGrip,selected,retry
    local animate=animator(log)
    local function update(b,packet,state,now)
        if not valid(b) or b:IsLocallyControlled() or not valid(b.Mesh) or
            name(b:GetClass())~="BPDimensionPlayerCharacter_C" then return end
        if id~=b:GetAddress() then
            measured,skipGrip,selected,retry=nil,nil,1,0
            id,attempts,fitted,gun,disabled,reported=b:GetAddress(),0,false,nil,false,false
        end
        if not fitted and attempts<6 then
            attempts=attempts+1
            fitted=dress(b,log)
            return
        end
        if not fitted then return end
        local wanted=packet and packet.weapon or 0
        if variants[wanted] and wanted~=selected then
            if valid(gun) and same(gun.MyPawn,b) and same(gun:GetOwner(),b) and valid(gun.Mesh3P) then
                gun.Mesh3P:SetHiddenInGame(true,false)
            end
            gun,selected,attempts,retry=nil,wanted,0,0
            measured,skipGrip,disabled,reported=nil,nil,false,false
        end
        if not valid(gun) or not same(gun.MyPawn,b) or not same(gun:GetOwner(),b) then
            gun=nil
            -- A stowed gun can arrive later than its selected slot.
            if now<retry then return end
            retry=now+0.15
            local found=findGun(b,selected)
            if not found or not mount(b,found,log) then return end
            gun=found
        end
        local m=gun.Mesh3P
        if not valid(m) or not same(m:GetAttachParent(),b.Mesh) then gun=nil return end
        if animate and state then
            local ok,err=pcall(animate,b,m,state.patient==(b:HasAuthority() and 2 or 1))
            if not ok then animate=nil log("pose unavailable "..tostring(err)) end
        end
        if not disabled then
            tool=tool or StaticFindObject("/Script/Engine.Default__KismetMathLibrary")
            local ok,err=pcall(orient,m,b,tool,packet)
            if not ok then disabled=true log("barrel alignment unavailable "..tostring(err)) end
        end
        if not disabled and not skipGrip then
            local ok,offset=pcall(seatTrigger,m,b,not measured)
            if not ok then skipGrip=true log("trigger alignment unavailable "..tostring(offset))
            elseif offset then
                measured=true
                log(string.format("partner trigger error=%.3f",offset))
            end
        end
        if not reported then
            local z=b:K2_GetActorLocation().Z
            local head=b.Mesh:GetSocketLocation(FName("head")).Z-z
            local tip=m:GetSocketLocation(muzzle).Z-z
            if head>0 and packet then
                log(string.format("partner pose head=%.1f muzzle=%.1f yaw=%.1f facing=%.1f visible=%s",
                    head,tip,m:GetSocketRotation(muzzle).Yaw,b:GetBaseAimRotation().Yaw,tostring(m:IsVisible())))
                reported=true
            end
        end
        return gun
    end
    return update
end
return Partner
