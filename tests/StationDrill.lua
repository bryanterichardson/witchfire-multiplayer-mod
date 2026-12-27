-- Disposable profiles only. The parent drill must confirm a completed
-- prologue and a restored link at home before either local file can exist.
local Station={}
local function valid(v) return v and v:IsValid() end
local function target(chart)
    local class=chart and "BP_NavigationChart_Tower_C" or "BP_LevelSelectStation_C"
    local station,action
    for _,part in ipairs(FindAllOf("DimensionInteractionComponent") or {}) do
        local actor=valid(part) and part:GetOwner()
        if valid(actor) and actor:GetFullName():match("^"..class.." /Game/Maps/Base/") then
            if station then return end
            station,action=actor,part
        end
    end
    return station,action
end
-- Read menu permissions through the game's own travel checks. A menu
-- index is useful only in this test, never as a destination for a peer.
local function menu(self,view,log)
    local current={}
    view:GetCurrentLevel(current)
    if type(current.Output)~="number" then return end
    if current.Output~=self.page then
        self.page=current.Output
        self.stable,self.repeatAt=nil,nil
    elseif not self.stable or (self.repeatAt and self.tick>=self.repeatAt) then
        local check={}
        view:CanTravelToLevel(current.Output,check)
        log("station current "..current.Output.." permitted="..tostring(check.CanTravelTo))
        -- The station can ask for separate Start and Continue holds. Confirm the
        -- selection again before the second hold and never repeat it.
        if not self.stable and (current.Output==4 or current.Output==6) then self.repeatAt=self.tick+120
        else self.repeatAt=nil end
        self.stable=true
    end
    if self.inspected then return end
    self.inspected=true
    log("station panel WBP_LevelSelect_C")
    local order=view.CachedLevelsOrder
    if not order or #order<1 or #order>16 then return end
    order:ForEach(function(_,ref)
        local id=ref:get()
        if type(id)~="number" or id<0 or id>63 then return end
        local travel={}
        view:CanTravelToLevel(id,travel)
        log(string.format("station choice %d permitted=%s selected=%s",id,
            tostring(travel.CanTravelTo),tostring(current.Output==id)))
    end)
end
local function widgets(self,log)
    local panel
    for _,view in ipairs(FindAllOf("WBP_LevelSelect_C") or {}) do
        if valid(view) and view:IsVisible() and view:GetIsEnabled() then
            if panel then return end
            panel=view
        end
    end
    if self.chart then return end
    if not panel then
        if self.inspected and not self.closed then self.closed=true log("station closed") end
        return
    end
    menu(self,panel,log)
end
local function pickup(self,t,log)
    if self.closeTried or not self.chart or not self.binding or t-self.binding<45 then return end
    local panel
    for _,view in ipairs(FindAllOf("WBP_Popup_Findable_C") or {}) do
        if valid(view) and view:IsVisible() and view:GetIsEnabled() and
            view:GetFullName():match("^WBP_Popup_Findable_C /Engine/Transient") then
            if panel then return end
            panel=view
        end
    end
    if panel then
        self.closeTried=true
        log("chart pickup panel")
        panel:RequestClose()
    end
end
function Station:observe(pc,pawn,log,keys)
    local gs=require("UEHelpers").GetGameplayStatics()
    self.tick=(self.tick or 0)+1
    local t=self.tick
    if t>480 or t%5~=0 or not valid(pc) or not valid(pc.Pawn) or
        pc.Pawn:GetAddress()~=pawn:GetAddress() or pawn:GetHealth()<=0 then return end
    local action=self.chart and "chart" or "station"
    local paused=gs:IsGamePaused(pawn)
    if self.paused~=paused then
        self.paused=paused
        log("station pause "..tostring(paused))
    end
    if paused or (self.binding and t-self.binding>=10) then
        if not self.observed or t-self.observed>=10 then
            self.observed=t
            widgets(self,log)
        end
        if self.chart then pickup(self,t,log) end
        if paused then return end
    end
    local actor,c=target(self.chart)
    if self.chart and self.binding and t-self.binding>=95 and
        (not actor or not c.bInteractionEnabled or not c.bInteractionVisible) then
        log("chart collected")
        self.chart,self.binding,self.last,self.approach,self.step,self.observed=nil,nil,nil,nil,nil,nil
        return
    end
    if not actor or self.chart and self.binding then return end
    local p=actor:K2_GetActorLocation()
    local mode=pawn.CharacterMovement.MovementMode
    if not self.approach or (not self.binding and t-self.approach>=30 and not c:IsAnyInteractionInProgress()) then
        if mode~=1 then return end
        local angles={0,180,90,-90,45,-45,135,-135}
        repeat
            self.step=(self.step or 0)+1
            local offset=angles[self.step]
            if not offset then self.tick=481 return end
            local yaw=actor:K2_GetActorRotation().Yaw+offset
            local r={Roll=0,Pitch=self.chart and -48 or -8,Yaw=yaw-180}
            for _,d in ipairs({{120,110},{170,165},{210,250},{140,310}}) do
                local dx,dy=d[1]*math.cos(math.rad(yaw)),d[1]*math.sin(math.rad(yaw))
                if pawn:K2_TeleportTo({X=p.X+dx,Y=p.Y+dy,Z=p.Z+d[2]},r) then
                    pc:SetControlRotation(r)
                    self.approach=t
                    log(action.." approach "..self.step)
                    return
                end
            end
        until false
    end
    local inRange=valid(c.CollidingController) and c.CollidingController:GetAddress()==pc:GetAddress()
    local input=c:GetCurrentActiveInput()
    local enabled=c.bInteractionInputEnabled and c.bInteractionVisible and c.bInteractionEnabled
    local busy=c:IsAnyInteractionInProgress()
    local allowed=mode==1 and inRange and enabled and not busy and type(input)=="number" and
        input>=0 and input<=2 and c:CanStartAnyInteractionForController(pc,input)
    local state=string.format("mode=%d here=%s enabled=%s busy=%s permitted=%s",mode,tostring(inRange),
        tostring(enabled),tostring(busy),tostring(allowed))
    if self.last~=state then self.last=state log(action.." status "..state) end
    if allowed and t-self.approach>=10 and not self.binding then
        self.binding=t
        log(action.." binding "..table.concat(keys(c,input,log),","))
    end
end
-- Only the server places a remote pawn. The guest still supplies the
-- actual interaction key and faces the pickup through its own controller.
function Station.placeGuest(self,pc,other,host,log)
    local actor
    local kind=self.note and "note" or "chart"
    if self.note then
        for _,a in ipairs(FindAllOf("BP_Note_Child_Page_New_C") or {}) do
            if valid(a) and a:GetFullName():match(" /Game/Maps/Base/") and
                a.PickupItemHandle.RowName:ToString()=="Hermitory.ShootingRangeNote" then
                if actor then return false end
                actor=a
            end
        end
    else actor=target(true) end
    if not valid(actor) or not valid(other) or not valid(pc.Pawn) then return false end
    local p=actor:K2_GetActorLocation()
    local b=host and other or pc.Pawn
    local r={Roll=0,Pitch=-48,Yaw=actor:K2_GetActorRotation().Yaw-180}
    if host and not self.placed and b:HasAuthority() and not b:IsLocallyControlled() and b.CharacterMovement.MovementMode==1 then
        local dx,dy=math.cos(math.rad(r.Yaw)),math.sin(math.rad(r.Yaw))
        for _,d in ipairs({{120,110},{170,165},{210,250},{140,310}}) do
            if b:K2_TeleportTo({X=p.X-d[1]*dx,Y=p.Y-d[1]*dy,Z=p.Z+d[2]},r) then
                self.placed=true
                log(kind.." guest placed")
                break
            end
        end
    end
    local q=b:K2_GetActorLocation()
    if (p.X-q.X)^2+(p.Y-q.Y)^2+(p.Z-q.Z)^2>380^2 then return false end
    if not host and not self.facing then
        pc:SetControlRotation(r)
        self.approach,self.facing=1,true
        log(kind.." guest facing")
    end
    return true
end
return Station
