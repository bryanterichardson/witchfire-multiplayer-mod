-- Host-side initialization of newly possessed remote players.
-- No save or inventory state is copied. Never change base speeds, controls,
-- mission state or movement restrictions already in effect during play.
local Players={}
local function valid(o) return o and o:IsValid() end
local function same(a,b) return valid(a) and valid(b) and a:GetAddress()==b:GetAddress() end

local function observe(record,body,stateId,log)
    if record.done then return end
    record.age=record.age+1
    if record.age>10 or body:GetHealth()<=0 then record.done=true return end
    local m=body.CharacterMovement
    local c=body:GetController()
    if not valid(m) or not valid(c) or not same(c.Pawn,body) then record.samples=0 return end
    if m:GetMaxSpeed()~=0 or m:GetMaxAcceleration()~=0 then record.done=true return end
    local a=body:GetDimensionAbilitySystemComponent()
    if not valid(a) or #a.SpawnedAttributes==0 or m.MovementMode~=1 or m.MaxWalkSpeed<=0 or
        c:IsMoveInputIgnored() then record.samples=0 return end
    local signature=table.concat({c:GetAddress(),a:GetAddress(),m:GetAddress(),#a.SpawnedAttributes},"/")
    if signature~=record.signature then record.samples=0 record.signature=signature end
    record.samples=record.samples+1
    if record.samples<4 then return end
    -- Run once after the real ability attributes have settled. Loading them
    -- again on every tick could duplicate listeners or clear a later slow.
    record.done=true
    log("movement loading "..stateId.." attributes="..#a.SpawnedAttributes)
    m:OnOwnerAbilitySystemLoad({{TagName=FName("Init.Player.AbilitySystem.Load")}},{a})
    local ready=m:GetMaxSpeed()>0 and m:GetMaxAcceleration()>0
    log("movement "..(ready and "refreshed " or "unavailable ")..stateId..
        " speed="..m:GetMaxSpeed().." acceleration="..m:GetMaxAcceleration())
end

function Players.new(log)
    local visit,records=nil,{}
    return function(world,mode,pc,states)
        local key=world:GetAddress()
        if visit~=key or mode~="host" then records={} visit=key end
        if mode~="host" or not valid(pc.Pawn) then return end
        for _,s in ipairs(states) do
            local b=valid(s) and s.PawnPrivate
            if valid(b) and not same(pc.Pawn,b) and b:HasAuthority() and not b:IsLocallyControlled()
              and b:GetClass():GetFName():ToString()=="BPDimensionPlayerCharacter_C" then
                local id=tostring(s.PlayerId).."/"..b:GetFullName()
                if not records[id] then records[id]={age=0,samples=0} end
                observe(records[id],b,s.PlayerId,log)
            end
        end
    end
end
return Players
