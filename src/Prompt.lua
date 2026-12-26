-- Render on the player's existing main HUD, outside the 3D depth buffer.
local Prompt={}
Prompt.__index=Prompt
local function valid(o) return o and o:IsValid() end
local function createHint(small,view)
    local panel
    local parent=view and valid(view) and view:GetFullName():match(" (.+)$")
    if view and not parent then return end
    for _,candidate in ipairs(FindAllOf("CanvasPanel") or {}) do
        if valid(candidate) and candidate:IsVisible() and
            ((parent and candidate:GetFullName()=="CanvasPanel "..parent..".WidgetTree.MainCanvas") or
             (not parent and candidate:GetFullName():match("%.MainHUDWidget_C_%d+%.WidgetTree%.MainCanvasPanel$"))) then
            panel=candidate
            break
        end
    end
    if not valid(panel) then return end
    local class=StaticFindObject("/Script/UMG.TextBlock")
    local text=StaticConstructObject(class,panel:GetOuter())
    if not valid(text) then return end
    text.Font.Size=small and 21 or 31
    text:SetVisibility(3)
    text:SetJustification(1)
    text:SetShadowOffset({X=2,Y=2})
    text:SetShadowColorAndOpacity({R=0,G=0,B=0,A=1})
    text:SetText(FText(""))
    local slot=panel:AddChildToCanvas(text)
    if not valid(slot) then return end
    slot:SetAutoSize(true)
    local y=small and 0.18 or 0.68
    slot:SetAnchors({Minimum={X=0.5,Y=y},Maximum={X=0.5,Y=y}})
    slot:SetAlignment({X=0.5,Y=0.5})
    slot:SetPosition({X=0,Y=0})
    slot:SetZOrder(200)
    return text
end

function Prompt.new(log,small)
    return setmetatable({log=log,small=small},Prompt)
end
function Prompt:reset(leaving)
    self:disconnect()
    if not leaving and valid(self.text) then self.text:RemoveFromParent() end
    self.text,self.label,self.off=nil,nil,nil
end
local function show(self,value)
    if not value then
        if self.label and valid(self.text) then self.text:SetVisibility(1) end
        if self.label then self.log("hud cleared") end
        self.label=nil
        return true
    end
    if not valid(self.text) then
        self.text=createHint(self.small,self.view)
        self.label=nil
        if not valid(self.text) then return false end
    end
    if self.label~=value then
        self.text:SetText(FText(value))
        self.text:SetVisibility(3)
        self.label=value
        self.log("hud "..value)
    end
    return true
end
function Prompt:menu(view,value)
    if (not view and self.view) or (view and (not valid(self.view) or view:GetAddress()~=self.view:GetAddress())) then
        self:reset(false)
        self.view=view
    end
    if self.view then self:update(value) end
end
function Prompt:update(value)
    if self.off then return false end
    local ok,result=pcall(show,self,value)
    if ok then return result end
    self.off=true
    self.log("hud unavailable "..tostring(result))
    return false
end
-- Keep short connection notices separate from the revive prompt. The
-- guest only treats a full clear as final once the host confirms it.
function Prompt:party(host,ready,peer,cleared)
    if not ready then return "WAIT FOR BOTH PLAYERS    /    HOLD FIRE" end
    if peer then
        local now=os.time()
        local done=cleared and (host or peer=="G1,0,0,0,0,0")
        if done and not self.done then
            self.done=true
            self.notice="SHARED FIGHT COMPLETE    /    END OF PREVIEW"
            self.untilTime=now+6
        elseif not self.linked and not self.done then
            self.notice="TARGETS LINKED"
            self.untilTime=now+3
        end
        self.linked=true
    end
    if not self.linked then return "WAIT FOR BOTH PLAYERS    /    HOLD FIRE" end
    if self.untilTime and os.time()<self.untilTime then return self.notice end
end
function Prompt.bearing(pos,floorZ,target,yaw)
    local x,y,z=target.X-pos.X,target.Y-pos.Y,target.Z-floorZ
    if z*z>x*x+y*y then return z>0 and "ABOVE" or "BELOW" end
    local delta=(math.deg(math.atan(y,x))-yaw+180)%360-180
    if math.abs(delta)>140 then return "BEHIND" end
    if math.abs(delta)<25 then return "AHEAD" end
    return delta<0 and "LEFT" or "RIGHT"
end
-- The world label ends at 60 metres. Leave a small margin before
-- dismissing the compass so it does not flash at the boundary.
function Prompt:locate(pos,floorZ,target,yaw,host,blocked,portal)
    if blocked or not target then
        self.far=nil
        return self:update(nil)
    end
    local d=math.sqrt((pos.X-target.X)^2+(pos.Y-target.Y)^2+(floorZ-target.Z)^2)
    if d>(self.far and 5500 or 6000) then
        self.far=true
        local metres=math.floor(d/100+0.5)
        local bearing=(host and "GUEST" or "HOST").."    "..metres.." m    "..Prompt.bearing(pos,floorZ,target,yaw)
        return self:update(portal and bearing.."    /    "..portal or bearing)
    end
    self.far=nil
    if portal then return self:update((host and "GUEST" or "HOST").."    /    "..portal) end
    return self:update(nil)
end
function Prompt:disconnect()
    self.far=nil
    self.linked,self.done,self.notice,self.untilTime=nil,nil,nil,nil
end
return Prompt
