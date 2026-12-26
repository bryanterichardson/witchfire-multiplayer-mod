-- Guest-only. Let the host instantiate enemy characters, then use the
-- normal Unreal replicas. Keep the level node itself for mission references.
-- No changes to saves, templates, existing actors, counts or kill events.
local Spawns={}
local function valid(o) return o and o:IsValid() end
function Spawns.observe(role,connecting,ue,log)
    if role~="guest" then return end
    local function before(node)
        if not connecting() or not valid(node) or node.bReplicates or not node.bNetStartup then return end
        if not node:GetFullName():find(" /Game/Maps/",1,true) then return end
        local sys=ue.GetKismetSystemLibrary()
        if sys:IsStandalone(node) or sys:IsServer(node) then return end
        -- Only direct character requests have been identified. A preset
        -- could include other objects, so do not silently consume it.
        local entries=node.CharactersSpawnedOnActivate
        local n=#entries
        if n==0 then return end
        entries:Empty()
        assert(#node.CharactersSpawnedOnActivate==0,"character requests remained")
        log("node host only "..node:GetFName():ToString().." characters="..n)
    end
    RegisterHook("/Script/Astro2.DimensionSpawnNode:ActivateSpawnNode",function(c)
        local ok,err=pcall(before,c:get())
        if not ok then log("node error "..tostring(err)) end
    end)
end
-- A simulated character may reset near the origin or fall below its last
-- received position when distant terrain is not loaded. Reuse only its
-- own received movement. Only the host controls the actual patrol.
local function observePosition(o,r,log)
    local m=o.ReplicatedMovement
    local a,p,v=m.Location,o:K2_GetActorLocation(),m.LinearVelocity
    local still=v.X==0 and v.Y==0 and v.Z==0
    local xy=(p.X-a.X)^2+(p.Y-a.Y)^2
    local distance=xy+(p.Z-a.Z)^2
    local changed=r.x~=a.X or r.y~=a.Y or r.z~=a.Z
    local wasStill=r.still and not changed
    -- A patrol can reset mid-stride. Require a previous close sample
    -- and continuity of network updates before trusting the new position.
    local nearby=r.x and (a.X-r.x)^2+(a.Y-r.y)^2+(a.Z-r.z)^2<500^2
    local origin=r.aligned and nearby and (still or changed) and distance>500^2 and
        p.X^2+p.Y^2<25^2 and a.X^2+a.Y^2>500^2
    r.x,r.y,r.z,r.still=a.X,a.Y,a.Z,still
    r.aligned=distance<50^2
    if changed or r.aligned then r.failed=false end
    if r.aligned and o.CharacterMovement.MovementMode~=3 then r.dropZ=nil return end
    local mode=o.CharacterMovement.MovementMode
    -- A newly received replica can already be under the floor. Require
    -- matching horizontal positions, repeated nonzero network location
    -- and a downward error. Never correct an upward hop or lateral motion.
    -- On unloaded terrain the guest can slide sideways once, then fall
    -- straight down while the last received point remains stationary.
    -- Require consecutive downward samples at the same horizontal point.
    local falling=mode==3 and still and wasStill and xy<50^2 and a.Z-p.Z>8 and not valid(o:GetAttachParentActor())
    local dropping=falling and r.dropZ and r.dropZ-p.Z>60 and
        (r.dropX-p.X)^2+(r.dropY-p.Y)^2<2^2
    r.dropX,r.dropY,r.dropZ=p.X,p.Y,falling and p.Z or nil
    local below=still and wasStill and (xy<8^2 or dropping) and a.Z-p.Z>80 and a.X^2+a.Y^2>500^2
    if not (origin or below) or r.failed or (mode~=1 and mode~=3) then return end
    r.dropZ=nil
    if valid(o:GetAttachParentActor()) then return end
    o:OnRep_ReplicatedMovement()
    local q=o:K2_GetActorLocation()
    local err=math.sqrt((q.X-a.X)^2+(q.Y-a.Y)^2+(q.Z-a.Z)^2)
    r.failed=err>=50
    log("native correction "..o:GetFName():ToString().." offset="..math.floor(math.sqrt(distance))..
        " residual="..math.floor(err).." reason="..(origin and "origin" or (dropping and "slide" or "below")))
end

function Spawns.recovery(log)
    local visit,records=nil,{}
    return function(world,mode,enemies)
        local key=world:GetAddress()
        if mode~="guest" or visit~=key then records={} visit=key end
        if mode~="guest" then return end
        local current={}
        for _,o in ipairs(enemies) do
            if valid(o) and o:GetFullName():find(" /Game/Maps/",1,true) and
                o:GetClass():GetFName():ToString()~="BPDimensionPlayerCharacter_C" and
                not o:HasAuthority() and o.bReplicates and o.bReplicateMovement and
                valid(o.CharacterMovement) and not valid(o:GetController()) and o:GetHealth()>0 then
                local id=o:GetFullName()
                local r=records[id] or {}
                current[id]=r
                observePosition(o,r,log)
            end
        end
        records=current
    end
end
return Spawns
