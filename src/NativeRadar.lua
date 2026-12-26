-- A local indicator in the existing radar's player canvas. No actor is
-- registered with the enemy tracker and no gameplay location is modified.
local Radar={}
local function valid(o) return o and o:IsValid() end
local function marker(radar)
    local panel=radar.PlayersCanvas
    if not valid(panel) then return end
    local cl=StaticFindObject("/Script/UMG.Border")
    local outer=panel:GetOuter()
    if not valid(cl) or not valid(outer) then return end
    local dot=StaticConstructObject(cl,outer)
    if not valid(dot) then return end
    dot:SetVisibility(3)
    dot:SetBrushColor({R=0.08,G=0.95,B=0.9,A=1})
    dot:SetRenderTransformAngle(45)
    local slot=panel:AddChildToCanvas(dot)
    if not valid(slot) then return end
    slot:SetAlignment({X=0.5,Y=0.5})
    slot:SetPosition({X=0,Y=0})
    slot:SetSize({X=10,Y=10})
    slot:SetZOrder(90)
    -- The native self icon can be absent on a joining client. Put a
    -- high-contrast arrow at the centre, separate from the partner diamond.
    local arrow=StaticConstructObject(StaticFindObject("/Script/UMG.TextBlock"),outer)
    if not valid(arrow) then return dot end
    arrow.Font.Size=12
    arrow:SetText(FText("▲"))
    arrow:SetShadowOffset({X=1,Y=1})
    arrow:SetShadowColorAndOpacity({R=0,G=0,B=0,A=1})
    arrow:SetVisibility(3)
    local own=panel:AddChildToCanvas(arrow)
    own:SetAutoSize(true)
    own:SetAlignment({X=0.5,Y=0.5})
    own:SetAnchors({Minimum={X=0.5,Y=0.5},Maximum={X=0.5,Y=0.5}})
    own:SetPosition({X=0,Y=0})
    own:SetZOrder(91)
    return dot,arrow
end
function Radar.new(log)
    local radar,dot,arrow,attempts,nextPoll=nil,nil,nil,0,0
    return function(pc,other,now)
        if now<nextPoll then return end
        nextPoll=now+0.08
        if not valid(radar) or not valid(dot) then
            if attempts>=20 then return end
            attempts=attempts+1
            nextPoll=now+0.5
            for _,view in ipairs(FindAllOf("WBP_Radar_C") or {}) do
                if valid(view) and view:IsVisible() and valid(view.PlayersCanvas) then
                    radar=view
                    dot,arrow=marker(view)
                    if valid(dot) then
                        log("radar partner marker range="..tostring(view.Range).." self="..tostring(valid(arrow)))
                        break
                    end
                end
            end
            if not valid(dot) then return end
        end
        local p,q=pc.Pawn:K2_GetActorLocation(),other:K2_GetActorLocation()
        local dx,dy=q.X-p.X,q.Y-p.Y
        local angle=math.atan(dy,dx)-math.rad(pc:GetControlRotation().Yaw)
        local range=math.max(1,radar.Range)
        local amount=math.max(0.16,math.min(0.43,0.47*math.sqrt(dx*dx+dy*dy)/range))
        local point={X=0.5+math.sin(angle)*amount,Y=0.5-math.cos(angle)*amount}
        dot.Slot:SetAnchors({Minimum=point,Maximum=point})
    end
end
return Radar
