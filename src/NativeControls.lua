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
-- Both child panels report IsVisible even when the whole overlay is
-- collapsed. Only consider the selected child on this controller's screen.
function Controls.panel(pc,name,button)
    local found
    for _,p in ipairs(FindAllOf("WBP_OVM_MenuPanel_"..name.."_C") or {}) do
        if valid(p) and same(p:GetOwningPlayer(),pc) and p:IsVisible() and p:GetIsEnabled() then
            local screen=p["Main Screen"]
            local pages=p:GetParent()
            local btn=p[button]
            if valid(screen) and screen:IsVisible() and screen:GetIsEnabled() and screen:GetRenderOpacity()>=0.98
                and valid(pages) and pages:IsA("/Script/UMG.WidgetSwitcher") and same(pages:GetActiveWidget(),p)
                and valid(btn) and btn:IsVisible() and btn:GetIsEnabled() then
                if found then return end
                found=p
            end
        end
    end
    return found
end

-- The guest loads Base twice. A second title screen can replace gameplay
-- after ClientRestart even though the new pawn already has a weapon.
function Controls.arrival(gs,log)
    local attempt,locked,clear,age,hidden=0,nil,0,0,false
    return function(w,pc,launching)
        if not launching and not locked then return false end
        if locked and (locked.pc~=pc:GetAddress() or locked.world~=w:GetAddress()
            or not valid(pc.Pawn) or locked.body~=pc.Pawn:GetAddress()) then
            locked=nil
            clear=0
        end
        local gi=gs:GetGameInstance(w)
        local menu=Controls.panel(pc,"MainMenu","ContinueButton")
        if not menu and not locked then age=0 return false end
        age=age+1
        if age>120 then error("title screen did not clear during guest arrival") end
        if not valid(gi) or not valid(pc.PlayerInput) or not valid(pc.Pawn) or not same(pc.AcknowledgedPawn,pc.Pawn)
            or not pc.Pawn:IsLocallyControlled() or pc.Pawn:HasAuthority() or not same(pc.Pawn:GetController(),pc) then return true end
        if menu then
            clear=0
            if not locked then
                locked={pc=pc:GetAddress(),world=w:GetAddress(),body=pc.Pawn:GetAddress(),panel=menu:GetAddress(),frames=0}
                pc:SetInputEnabled(false)
                log("guest title screen active")
            end
            if locked.panel~=menu:GetAddress() or gi:IsLoadingScreenShown() or gs:IsGamePaused(w) then return true end
            locked.frames=locked.frames+1
            if locked.frames==4 and attempt==0 and launching then
                attempt=1
                log("guest continuing joined character")
                menu:BndEvt__WBP_OVM_MenuPanel_MainMenu_PlayButton_K2Node_ComponentBoundEvent_0_ButtonClicked__DelegateSignature()
            elseif attempt==1 and not hidden and locked.frames>=10 and not pc.bShowMouseCursor
                and gi:IsGameplayEnabled() and gi:IsGlobalInputEnabled() then
                -- Continue already returned to gameplay, but the same title
                -- overlay can be painted again without a menu cursor. Hide
                -- only this selected title screen, never the pause stack.
                hidden=true
                menu["Main Screen"]:SetVisibility(1)
                log("guest duplicate title screen dismissed")
            end
            return true
        end
        if gs:IsGamePaused(w) or not gi:IsGameplayEnabled() or gi:IsLoadingScreenShown() or not gi:IsGlobalInputEnabled()
            or pc.bShowMouseCursor then clear=0 return true end
        clear=clear+1
        if clear<3 then return true end
        pc:SetInputEnabled(true)
        locked=nil
        age=0
        log("guest title screen cleared")
        return false
    end
end

-- Capture only the host's normal gameplay -> incoming controller ->
-- global disable sequence. Never refresh a menu, death, travel or pause.
function Controls.new(role,ue,log)
    local gs=ue.GetGameplayStatics()
    local ready,arriving,join,guest,waiting
    local escape={KeyName=FName("Escape")}
    local menu={KeyName=FName("Gamepad_Special_Right")}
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
            if not ready or not ready.playable or not r or not r.enabled or value:get() then return end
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
        -- A menu may be opened after the host advertised readiness. The
        -- guest still needs its own PlayerInput during the login callback.
        -- Retain only a verified same-world host identity while waiting.
        local paused=gs:IsGamePaused(world)
        if role=="host" then
            if waiting and (mode~=role or waiting.world~=world:GetAddress() or not valid(pc.Pawn) or
                waiting.pc~=pc:GetAddress() or waiting.body~=pc.Pawn:GetAddress() or
                not same(pc.Pawn:GetController(),pc) or not pc.Pawn:IsLocallyControlled() or
                not valid(pc.PlayerInput) or #states~=1) then waiting=nil end
            ready=waiting
            if ready then ready.playable=false end
        end
        if mode~=role then ready,arriving,join=nil,nil,nil return end
        if paused or not active(pc) then return end
        local gi=gs:GetGameInstance(world)
        if not valid(gi) or not gi:IsGameplayEnabled() then return end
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
                -- In the Hermitorium the game keeps a visible pause widget
                -- even with no menu, no cursor and gameplay input enabled.
                -- Only tolerate the same instance seen during normal play.
                ready.playable=true
                ready.panels={}
                for _,panel in ipairs(FindAllOf("WBP_OVM_MenuPanel_GamePaused_C") or {}) do
                    if valid(panel) and panel:IsVisible() then ready.panels[panel:GetAddress()]=true end
                end
                waiting=ready
            end
            return
        end
        -- Do not take focus from an intentional pause, including a
        -- settings subpage. Resume input recovery after the menu closes.
        local r=join
        if pc.bShowMouseCursor then
            if pc:IsInputKeyDown(escape) or pc:IsInputKeyDown(menu) then return end
            for _,panel in ipairs(FindAllOf("WBP_OVM_MenuPanel_GamePaused_C") or {}) do
                if valid(panel) and panel:IsVisible() and not r.panels[panel:GetAddress()] then return end
            end
        end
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
