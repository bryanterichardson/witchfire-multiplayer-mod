-- In the local outage tests Unreal closed the guest connection after
-- about 256 unanswered outgoing packets. During a sustained interruption
-- reduce the guest's frame-bound send rate. Leave both sockets, the world
-- and the player intact. Never write an ini or call ApplySettings.
local Recovery={}
function Recovery.new(ue,log)
    local sys=ue.GetKismetSystemLibrary()
    local limit=3
    local previous,controller,applied,failed
    local function value() return sys:GetConsoleVariableFloatValue("t.MaxFPS") end
    local function set(pc,n)
        sys:ExecuteConsoleCommand(ue.GetWorld(),"t.MaxFPS "..tostring(n),pc)
    end
    local function reset()
        if not applied then return end
        if value()==limit and controller:IsValid() then
            set(controller,previous)
            if math.abs(value()-previous)>0.01 then error("frame limit did not restore") end
        elseif value()==limit then
            error("previous guest controller unavailable")
        end
        applied,previous,controller=nil,nil,nil
        log("connection pace restored "..tostring(value()))
    end
    local function update(pc,seconds)
        if seconds<0.3 then reset() return end
        if seconds<0.6 or applied or failed or not pc.Pawn:IsLocallyControlled() or pc.Pawn:HasAuthority() then return end
        local old=value()
        if type(old)~="number" or old~=old or old<0 or old>10000 or old>0 and old<=limit then return end
        previous,controller,applied=old,pc,true
        set(pc,limit)
        if value()~=limit then error("temporary frame limit unavailable") end
        log("connection pace held "..old)
    end
    return function(pc,seconds)
        local ok,why=pcall(update,pc,seconds)
        if not ok then
            pcall(reset)
            if not failed then log("connection pace unavailable "..tostring(why)) end
            failed=true
        end
    end
end
return Recovery
