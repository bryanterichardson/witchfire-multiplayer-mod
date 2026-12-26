-- Only the local controller has a player input object in Unreal. The
-- game's item listeners also expect one on the server for remote owners.
local Controls={}
local function valid(o) return o and o:IsValid() end
local function same(o,p) return valid(o) and valid(p) and o:GetAddress()==p:GetAddress() end
local function active(pc)
    return valid(pc) and valid(pc.PlayerInput) and valid(pc.Pawn) and
        pc.Pawn:IsA("/Script/Astro2.DimensionPlayerCharacter") and pc.Pawn:IsLocallyControlled()
        and same(pc.Pawn:GetController(),pc) and pc.Pawn:GetHealth()>0 and
        not pc:IsMoveInputIgnored() and not pc:IsLookInputIgnored()
end
local function verified(pc,input,cl)
    return valid(input) and same(input:GetClass(),cl) and same(input:GetOuter(),pc) and same(pc:GetPlayerInput(),input)
end
local function prepare(host,remote,log)
    if not valid(remote) or same(remote,host) or valid(remote.PlayerInput) then return false end
    local model=host.PlayerInput
    local cl=model:GetClass()
    if cl:GetFullName()~="Class /Script/Astro2.DimensionPlayerInput" or not verified(host,model,cl) then return false end
    local fresh=StaticConstructObject(cl,remote)
    if not valid(fresh) or same(fresh,model) or not same(fresh:GetOuter(),remote) or valid(remote.PlayerInput) then return false end
    remote.PlayerInput=fresh
    if not verified(remote,remote.PlayerInput,cl) or not verified(host,model,cl) then return false end
    log("control new isolated input "..fresh:GetFullName())
    return true
end
-- Capture only the host's normal gameplay -> incoming controller ->
-- global disable sequence. Never refresh a menu, death, travel or pause.
function Controls.new(role,ue,log)
    local gs=ue.GetGameplayStatics()
    local ready,arriving,join,guest
    if role=="host" then
        RegisterHook("/Script/Astro2.DimensionPlayerControllerBase:SetInputEnabled",function(ctx,value)
            local c=ctx:get()
            if not valid(c) then return end
            log("control event local="..tostring(ready and c:GetAddress()==ready.pc).." enabled="..
                tostring(value:get()).." input="..tostring(valid(c.PlayerInput)).." ready="..tostring(ready~=nil))
            if not ready or c:GetAddress()==ready.pc then return end
            if not value:get() and not valid(c.PlayerInput) then
                arriving={id=c:GetAddress()}
                -- Player creation can use input before possession. Build
                -- the remote's own object while the incoming controller
                -- is disabling input. Let the game finish both calls.
                local world=ue.GetWorld()
                if not valid(world) or world:GetAddress()~=ready.world then return end
                local host=gs:GetPlayerController(world,0)
                if valid(host) and host:GetAddress()==ready.pc and valid(host.Pawn) and
                    host.Pawn:GetAddress()==ready.body and valid(host.PlayerInput) and
                    c:HasAuthority() and same(c:GetClass(),host:GetClass()) and prepare(host,c,log) then
                    arriving.input=c.PlayerInput:GetAddress()
                end
            elseif arriving and arriving.id==c:GetAddress() and value:get() then
                arriving.enabled=true
            end
        end)
        RegisterHook("/Script/Astro2.DimensionGameInstance:SetGlobalInputEnabled",function(ctx,value)
            local r=arriving
            log("control global enabled="..tostring(value:get()).." arriving="..tostring(r~=nil))
            arriving=nil
            if not ready or not r or not r.enabled or value:get() then return end
            local gi=ctx:get()
            if not valid(gi) or gi:GetAddress()~=ready.gi or not gi:IsGlobalInputEnabled() then return end
            join=ready
            join.input=r.input
            log("control incoming ready="..tostring(r.input~=nil))
            join.remote=r.id
            join.age,join.samples=0,0
            ready=nil
        end)
    end
    return function(world,mode,pc,states)
        ready,arriving=nil,nil
        if mode~=role or not active(pc) or gs:IsGamePaused(world) then join=nil return end
        local gi=gs:GetGameInstance(world)
        if not valid(gi) or not gi:IsGameplayEnabled() then join=nil return end
        if role=="guest" then
            if pc.Pawn:HasAuthority() or #states<2 then return end
            if not guest or guest.pc~=pc:GetAddress() or guest.world~=world:GetAddress() then
                guest={pc=pc:GetAddress(),world=world:GetAddress(),samples=0,age=0}
            end
            if guest.age>=40 or guest.samples>=4 then return end
            guest.age=guest.age+1
            if not gi:IsGlobalInputEnabled() or pc.bShowMouseCursor or not same(pc.Pawn,pc.AcknowledgedPawn) then
                guest.samples=0
                return
            end
            guest.samples=guest.samples+1
            if guest.samples==4 then
                pc:SetInputEnabled(true)
                log("control enabled guest")
            end
            return
        end
        if not join then
            if #states==1 and gi:IsGlobalInputEnabled() and not pc.bShowMouseCursor then
                ready={pc=pc:GetAddress(),body=pc.Pawn:GetAddress(),world=world:GetAddress(),gi=gi:GetAddress()}
            end
            return
        end
        local r=join
        r.age=r.age+1
        if r.age>20 or r.pc~=pc:GetAddress() or r.body~=pc.Pawn:GetAddress() or r.world~=world:GetAddress()
            or r.gi~=gi:GetAddress() or gi:IsGlobalInputEnabled() or not pc.bShowMouseCursor then join=nil return end
        if #states~=2 then return end
        local body
        for _,s in ipairs(states) do
            if valid(s.PawnPrivate) and not same(s.PawnPrivate,pc.Pawn) then body=s.PawnPrivate end
        end
        if not valid(body) or not body:HasAuthority() or body:IsLocallyControlled() or not valid(body:GetWeapon()) then return end
        local c=body:GetController()
        if not valid(c) or not same(c.Pawn,body) or c:GetAddress()~=r.remote or same(c,pc) then return end
        if r.samples==0 then
            if r.input then
                if not valid(c.PlayerInput) or c.PlayerInput:GetAddress()~=r.input or
                    not verified(c,c.PlayerInput,pc.PlayerInput:GetClass()) then
                    log("control changed remote input")
                    join=nil
                    return
                end
            elseif not prepare(pc,c,log) then log("control refused") join=nil return end
        end
        r.samples=r.samples+1
        if r.samples<6 then return end
        join=nil
        local cl=pc.PlayerInput:GetClass()
        if not verified(c,c.PlayerInput,cl) or not verified(pc,pc.PlayerInput,cl) or
            same(pc.PlayerInput,c.PlayerInput) then log("control rejected input") return end
        for _,p in ipairs(FindAllOf("DimensionPlayerController_C") or {}) do
            if valid(p) and p:GetFullName():find(" /Game/Maps/",1,true) and not same(p,c) and not same(p,pc) then return end
        end
        pc:SetInputModeGameOnly(false)
        pc.bShowMouseCursor=false
        gi:SetGlobalInputEnabled(true)
        log("control restored host")
    end
end
return Controls
