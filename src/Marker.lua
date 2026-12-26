-- World-space marker on the cosmetic teammate. No cross-map handles or UI assets.
local Marker={}
Marker.__index=Marker
function Marker.new(log,role)
    return setmetatable({log=log,peer=role=="host" and "Guest" or "Host"},Marker)
end

function Marker:clear(leaving)
    if not leaving and self.actor and self.actor:IsValid() then self.actor:K2_DestroyActor() end
    self.actor,self.label=nil,nil
end

local function draw(self,gs,world,from,to,hidden,prompt)
    local dx,dy=from.X-to.X,from.Y-to.Y
    local distance=math.sqrt(dx*dx+dy*dy+(from.Z-to.Z)^2)
    if hidden or (not prompt and distance<200) or distance>6000 then
        if self.actor and self.actor:IsValid() then self.actor:SetActorHiddenInGame(true) end
        return
    end
    local at={X=to.X,Y=to.Y,Z=to.Z+(prompt and 190 or 214)}
    if not self.actor or not self.actor:IsValid() then
        local class=StaticFindObject("/Script/Engine.TextRenderActor")
        local t={Translation=at, Rotation={X=0,Y=0,Z=0,W=1},Scale3D={X=1,Y=1,Z=1}}
        local actor=gs:BeginDeferredActorSpawnFromClass(world,class,t,1,CreateInvalidObject())
        if not actor:IsValid() then error("marker unavailable") end
        self.actor=actor
        actor:SetActorEnableCollision(false)
        local text=actor.TextRender
        text:SetMobility(2)
        text:SetCollisionEnabled(0)
        text:SetHorizontalAlignment(1)
        text:SetTextRenderColor({R=238,G=211,B=146,A=255})
        gs:FinishSpawningActor(actor,t)
        self.label=nil
    end
    local actor=self.actor
    local label=prompt or self.peer
    if self.label~=label then
        actor.TextRender:K2_SetText(FText(label))
        self.log("marker "..label)
        self.label=label
    end
    actor.TextRender:SetWorldSize(math.max(prompt and 6 or 14,math.min(80,distance*(prompt and 0.043 or 0.026))))
    actor:K2_SetActorLocationAndRotation(at,{Pitch=0,Yaw=math.deg(math.atan(dy,dx)),Roll=0},false,{},true)
    actor:SetActorHiddenInGame(false)
end

function Marker:show(...)
    if self.off then return end
    local ok,err=pcall(draw,self,...)
    if not ok then
        self.off=true
        self.log("marker unavailable "..tostring(err))
        self:clear()
    end
end
return Marker
