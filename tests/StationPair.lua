-- Compiled into the private two-window exercise only. Reuse the game's
-- own interaction, binding and selector checks from the station exercise.
do
    if hub then
        local observed,active,ticks=false,nil,0
        local function examine()
            for _,c in ipairs(FindAllOf("DimensionInteractionComponent") or {}) do
                local a=valid(c) and c:GetOwner()
                if valid(a) and (class(a)=="BP_BaseClassSelection_C" or class(a)=="BP_LevelSelectStation_C" or
                    class(a)=="BP_LevelChangeInteraction_C" or class(a)=="BP_StatsStation_C") then
                    log("station "..class(a).." visible="..tostring(c.bInteractionVisible).." enabled="..tostring(c.bInteractionEnabled))
                end
            end
            if marked("guestnote") then active={note=true}
            elseif marked("guestchart") then active={chart=role=="guest",guestChart=true}
            elseif role=="host" then active={chart=marked("chart")} end
        end
        local function survey()
            if playing and os.getenv("WITCHFIRE_TRIAL_LEVEL")=="paired" and os.time()-playing<8 then return end
            if not playing or observed and not active then return end
            ticks=ticks+1
            if not observed then
                if ticks>160 then return true end
                if not marked("station") and not marked("journey") and not marked("chart") and not marked("guestchart") and not marked("guestnote") then return end
            end
            local w=ue.GetWorld()
            local pc=valid(w) and gs:GetPlayerController(w,0)
            if not valid(pc) or not valid(pc.Pawn) or not pc.Pawn:IsLocallyControlled() or
                not marked("play") or marked("closing") then return true end
            if not observed then
                observed=true
                examine()
                if not active then return true end
            end
            if active.note then
                station.placeGuest(active,pc,peer,role=="host",log)
                return
            end
            if active.guestChart then
                if role=="host" and outgoing.story%4~=1 then
                    station.placeGuest(active,pc,peer,true,log)
                    return
                elseif role=="guest" then
                    if not active.chart then return true end
                    if not active.binding and not station.placeGuest(active,pc,peer,false,log) then return end
                    if not active.binding then
                        local packet=poll(gs:GetRealTimeSeconds(w))
                        if packet and packet.story%4==2 then
                            active.binding=active.tick or 0
                            log("chart binding E")
                        else return end
                    end
                end
            end
            if active.chart and active.binding then
                local key=pc:IsInputKeyDown({KeyName=FName("E")}) or pc:IsInputKeyDown({KeyName=FName("F")})
                if key~=active.pressed then
                    active.pressed=key
                    log("chart input "..tostring(key).." cursor="..tostring(pc.bShowMouseCursor)..
                        " enabled="..tostring(gs:GetGameInstance(w):IsGlobalInputEnabled()))
                end
                -- Leave the interaction alone after placement. Polling the
                -- activation check again here can interrupt a held key.
                if os.time()-playing<34 then return end
            end
            station.observe(active,pc,pc.Pawn,log,bindings)
            if active.closed and active.tick%16==0 then
                local gun=pc.Pawn:GetWeapon()
                local gi=gs:GetGameInstance(w)
                local state="station closed input="..tostring(gi:IsGlobalInputEnabled()).." cursor="..tostring(pc.bShowMouseCursor)..
                    " move="..tostring(not pc:IsMoveInputIgnored()).." look="..tostring(not pc:IsLookInputIgnored())..
                    " idle="..tostring(valid(gun) and gun:IsIdle()).." equipped="..tostring(valid(gun) and gun:IsEquipped())
                if state~=active.held then active.held=state log(state) end
            end
            return active.tick>480
        end
        LoopInGameThreadWithDelay(60,function()
            local ok,finished=pcall(survey)
            if not ok then log("station failed "..tostring(finished)) return true end
            return finished==true
        end)
    end
end
