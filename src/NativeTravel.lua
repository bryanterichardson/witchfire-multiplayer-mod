-- One outbound trip. Keep Witchfire responsible for preparing the visit
-- and saving. Only add listen once the same local trip is ready to load.
local Travel={}
local function valid(o) return o and o:IsValid() end
local function tag(t) return t.TagName:ToString() end
local function loop()
    local all=FindAllOf("DimensionGameLoopSubsystem") or {}
    if #all==1 and valid(all[1]) then return all[1] end
end
local function seed(game,level)
    local out={}
    game:GetSeedForLevelAsInt({TagName=FName("Level."..level)},out)
    return tostring(out.OutInitialSeed)
end
local function member(game,address)
    local found
    game.ObjectsNotReadyForLevelChange:ForEach(function(_,e)
        local obj=e:get()
        if valid(obj) and obj:GetAddress()==address then found=obj end
    end)
    return found
end
function Travel.new(log)
    local held,started
    local function report(stage,game,gi)
        log("trip "..stage.." current="..tag(game.CurrentLevelTag).." pending="..tag(game.PendingLevelTag)..
            " waiting="..#game.ObjectsNotReadyForLevelChange.." loading="..tostring(gi.LoadingScreenShown)..
            " update="..tostring(game:IsLevelTagUpdatePending()).." input="..tostring(gi:IsGlobalInputEnabled()))
    end
    local function ready(t,game,gi,w,gs)
        report("ready",game,gi)
        if #game.ObjectsNotReadyForLevelChange~=0 or not gi.LoadingScreenShown or
            tag(game.PendingLevelTag)~=t.dest or tag(game.CurrentLevelTag)~=t.source or
            not game:IsLevelTagUpdatePending() then
            log("trip cancelled before loading")
            return
        end
        log("trip queued "..t.scene)
        gs:OpenLevel(w,FName(t.scene),true,"listen")
    end
    local function start(level,scene,w,pc,gs)
        if started or not valid(pc.Pawn) or not pc.Pawn:IsLocallyControlled() or pc.Pawn:GetHealth()<=0 then return end
        assert(scene and scene==require("NativeRoutes")[level],"unexpected level")
        local game,gi=loop(),gs:GetGameInstance(w)
        if not game or not valid(gi) or not gi:IsGameplayEnabled() or not gi:IsGlobalInputEnabled() or
            gs:IsGamePaused(w) or pc.bShowMouseCursor or gi.LoadingScreenShown or
            tag(game.PendingLevelTag)~="None" or game:IsLevelTagUpdatePending() then return end
        local t={source=tag(game.CurrentLevelTag),dest="Level."..level,scene=scene,frames=0,
            game=game:GetAddress(),instance=gi:GetAddress(),world=w:GetAddress(),requester=pc:GetAddress()}
        if t.source==t.dest or member(game,t.requester) then return end
        started=true
        log("trip requested "..level.." seed="..seed(game,level))
        report("begin",game,gi)
        game:GoToLevel({TagName=FName(t.dest)})
        report("returned",game,gi)
        if tag(game.PendingLevelTag)~=t.dest or tag(game.CurrentLevelTag)~=t.source then return true end
        local count=#game.ObjectsNotReadyForLevelChange
        if count==0 then
            ready(t,game,gi,w,gs)
        elseif not member(game,t.requester) then
            game:NotifyWaitWithLevelTransition(pc)
            if member(game,t.requester) then held=t end
            report("held",game,gi)
        end
        return true
    end
    -- Reacquire the session and the wait list. Do not keep UE objects across ticks.
    local function tick(w,pc,gs,eligible)
        local t=held
        if not t then return end
        local game,gi=loop(),gs:GetGameInstance(w)
        if not game or game:GetAddress()~=t.game or not valid(gi) or gi:GetAddress()~=t.instance or
            w:GetAddress()~=t.world or tag(game.PendingLevelTag)~=t.dest or tag(game.CurrentLevelTag)~=t.source then
            held=nil
            log("trip cancelled changed session")
            return
        end
        local requester=member(game,t.requester)
        if not requester then held=nil log("trip cancelled missing wait") return end
        t.frames=t.frames+1
        local alone=#game.ObjectsNotReadyForLevelChange==1
        local active=eligible and valid(pc) and pc:GetAddress()==t.requester
        if active and not alone and t.frames<20 then return end
        held=nil
        report("release",game,gi)
        game:NotifyReadyForLevelTransition(requester)
        if active and alone then ready(t,game,gi,w,gs) else log("trip cancelled host request") end
    end
    return start,tick
end
function Travel.audit(level,w,pc,gs,mode,log)
    local game,gi=loop(),gs:GetGameInstance(w)
    if not game or not valid(gi) then return end
    log("trip field "..mode.." current="..tag(game.CurrentLevelTag).." pending="..tag(game.PendingLevelTag)..
        " seed="..seed(game,level).." loading="..tostring(gi.LoadingScreenShown).." input="..
        tostring(gi:IsGlobalInputEnabled()).." move="..tostring(not pc:IsMoveInputIgnored()).." hp="..
        (valid(pc.Pawn) and pc.Pawn:IsA("/Script/Astro2.DimensionPlayerCharacter") and pc.Pawn:GetHealth() or -1))
end
-- The guest has no Outskirts seed after OpenLevel. Only fill that
-- missing value, once, from the local launcher's verified host message.
function Travel.outskirts(game,actual,role,dir,token,expected)
    if expected==nil then
        if role=="guest" then
            local f=assert(io.open(dir.."outskirts.seed","rb"))
            local proof=f:read(64)
            f:close()
            expected=tonumber(proof and proof:match("^"..token.." (%d+)!$"))
            assert(expected and expected>0 and expected<=2147483647,"invalid Outskirts visit")
            if actual==0 then
                assert(game:SetNewSeed(expected,{TagName=FName("Level.Prologue")}),"cannot initialize Outskirts")
                actual=tonumber(seed(game,"Prologue"))
            end
        else expected=actual end
    end
    local current={}
    game:GetCurrentSeedAsInt(current)
    assert(expected>0 and actual==expected and current.OutInitialSeed==expected,"Outskirts seed mismatch")
    return actual
end
return Travel
