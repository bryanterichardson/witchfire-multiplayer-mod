-- A local fallback for the guest. Read their own replicated health so
-- damage from any source can give feedback without sharing private HP.
local Impact={}
local function valid(o) return o and o:IsValid() end
function Impact.new(role,gs,log)
    if role~="guest" then return end
    local hint=require("Prompt").new(log,true)
    local body,prior,untilTime,flash
    return function(pc,now)
        local b=pc.Pawn
        local hp=b:GetHealth()
        if body~=b:GetAddress() then body,prior=b:GetAddress(),hp end
        if hp>0 and hp<prior-0.01 then
            local loss=prior-hp
            if not flash or now-flash>0.18 then
                flash=now
                local cam=pc.PlayerCameraManager
                if valid(cam) then
                    cam:StartCameraFade(math.min(0.32,0.13+loss/150),0,0.45,{R=0.75,G=0.015,B=0.01,A=1},false,false)
                end
                log("impact guest feedback")
                local ok,err=pcall(require("NativeAudio").hit,gs,b,log)
                if not ok then log("audio damage unavailable "..tostring(err)) end
            end
            untilTime=now+1.3
            if hint:update("HEALTH    "..math.ceil(hp).." / "..math.ceil(b:GetMaxHealth())) and valid(hint.text) then
                hint.text.Slot:SetAnchors({Minimum={X=0.23,Y=0.84},Maximum={X=0.23,Y=0.84}})
            end
        elseif untilTime and now>=untilTime then hint:update(nil) untilTime=nil end
        prior=hp
    end
end
return Impact
