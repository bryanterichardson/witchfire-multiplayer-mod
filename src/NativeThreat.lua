-- Only the server may release an enemy's current target. Preserve all of
-- its other perception, patrol, leash and combat state. Never reveal a
-- hidden rescuer or select a target merely because the other player fell.
local Threat={}
local function valid(o) return o and o:IsValid() end
local function same(a,b) return valid(a) and valid(b) and a:GetAddress()==b:GetAddress() end
function Threat.new(log)
    local nextCheck,reported=0,{}
    return function(now,down,helper)
        if now<nextCheck or not down:HasAuthority() then return end
        nextCheck=now+0.12
        for _,c in ipairs(FindAllOf("DimensionAIControllerBase") or {}) do
            if valid(c) and c:HasAuthority() and valid(c.Pawn) and c.Pawn:HasAuthority() and
                c.Pawn:GetFullName():find((" /Game/Maps/"..(require("NativeRoutes").level or "Village").."/"),1,true) and same(c:GetEnemy(),down) then
                local solo=false
                local ok,err=pcall(function()
                    local info=c.EnemiesInfo
                    info:ForEach(function(_,entry)
                        local e=entry:get()
                        local target=e.Enemy
                        if not target.IsValid then target=target:get() end
                        if same(target,down) then
                            solo=#info==1
                            e.Aggro=0
                            e.bSpotted=false
                            e.bDetected=false
                        end
                    end)
                end)
                if not ok and not reported.err then reported.err=true log("target memory unavailable "..tostring(err)) end
                if solo then c:ClearEnemyInfos()
                else
                    c:MarkEnemySpotted(down,false)
                    c:MarkEnemyDetected(down,false)
                end
                local visible=valid(helper) and helper:GetHealth()>0 and c:CanSeeActor(helper)
                c:SetEnemy(CreateInvalidObject())
                if visible and not valid(c:GetEnemy()) then c:SetEnemy(helper) end
                local current=c:GetEnemy()
                local key=c:GetAddress().."/"..down:GetAddress()
                reported[key]=(reported[key] or 0)+1
                if reported[key]<=2 or reported[key]%40==0 then log("target released="..tostring(not same(current,down)).." helper="..tostring(same(current,helper)).." seen="..tostring(visible).." solo="..tostring(solo).." count="..reported[key]) end
            end
        end
    end
end
return Threat
