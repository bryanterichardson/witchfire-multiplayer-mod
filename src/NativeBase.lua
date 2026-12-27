-- A single player's co-op character in the Hermitorium. Never enter the
-- multiplayer controller, relay or expedition logic from this session.
local Base={}
local function valid(o) return o and o:IsValid() end
local function same(a,b) return valid(a) and valid(b) and a:GetAddress()==b:GetAddress() end
function Base.start(ue,gs,resume,dir,token,log)
    local base="/Game/Maps/Base/Persistent_Base"
    local hint=require("Prompt").new(log,true)
    local money=require("NativeExit")
    local sys=ue.GetKismetSystemLibrary()
    local save,discard={KeyName=FName("F7")},{KeyName=FName("F8")}
    local ticks,stable,closed=0,0,false
    local continued,world,ready,request,held,back,discarding
    local function write(name,value)
        local f=assert(io.open(dir.."base."..name,"wb"))
        assert(f:write(token," ",value,"!"))
        assert(f:close())
    end
    local function finish(result)
        closed=true
        write("result",result)
        log("base "..result)
    end
    local function tick()
        ticks=ticks+1
        local w=ue.GetWorld()
        if not valid(w) then return end
        local scene=w:GetFullName():match("^World (/Game/[%w_/]+)%.[%w_]+$")
        if scene~=base then
            if continued then finish("cancel") end
            return
        end
        if not continued then
            if ticks>=20 then continued=resume() end
            return
        end
        local pc=gs:GetPlayerController(w,0)
        local m=(FindAllOf("DimensionGameLoopSubsystem") or {})[1]
        if not sys:IsStandalone(w) or (world and w:GetAddress()~=world) or
            (valid(m) and (m:IsLevelTagUpdatePending() or m:IsCurrentlyInRun())) then
            finish("cancel")
            return
        end
        local gi=gs:GetGameInstance(w)
        local file=valid(gi) and gi:GetSaveLoadSystem()
        local b=valid(pc) and pc.Pawn
        if not valid(file) or not valid(b) or not valid(m) or not m:IsCurrentlyInBase() or
            m.CurrentLevelTag.TagName:ToString()~="Level.Base" or not gi:IsGameplayEnabled() or
            gi:IsLoadingScreenShown() or not b:HasAuthority() or not b:IsLocallyControlled() or
            not same(b:GetController(),pc) or #ue.GetAllPlayerStates()~=1 then
            stable=0
            return
        end
        world=w:GetAddress()
        local y,n=pc:IsInputKeyDown(save),pc:IsInputKeyDown(discard)
        local accept=y and held==false
        held=y
        if not request and ready and n and back==false then discarding=true end
        back=n
        if discarding then
            if not n then finish("cancel") end
            return
        end
        if gs:IsGamePaused(w) or pc.bShowMouseCursor or pc:IsMoveInputIgnored() or
            pc:IsLookInputIgnored() or not gi:IsGlobalInputEnabled() then
            if ready and not request then hint:update(nil) end
            stable=0
            return
        end
        if not file:IsFileSaveTaskIdle() then stable=0 return end
        local gold,fire=money.gold(pc),money.fire(pc)
        if not gold or not fire then stable=0 return end
        stable=stable+1
        local balances=gold..","..fire
        local loadout=require("NativeHome").loadout(pc)
        if request then
            if balances~=request.balances or loadout~=request.loadout then finish("cancel")
            elseif stable>=15 then finish("save,"..balances..","..loadout) end
            return
        end
        if not ready then
            if stable<12 then return end
            ready=true
            log("base opened "..balances)
            write("ready",balances)
        end
        if loadout==nil then
            local gun=b:GetWeapon()
            if not valid(gun) or not gun:IsIdle() then hint:update(nil) return end
            hint:update("STARTER IN SLOT 1    /    LIGHT OR HEAVY IN SLOT 2    /    F8 DISCARD")
            return
        end
        hint:update("HERMITORIUM    /    F7 SAVE AND CLOSE    /    F8 DISCARD")
        if accept and stable>=2 then
            log("base selection "..loadout.." held="..b:GetWeapon():GetClass():GetFName():ToString())
            request={balances=balances,loadout=loadout}
            stable=0
            hint:update("SAVING    /    PLEASE WAIT")
            file:ForceResaveBeforeLevelTransition()
        end
    end
    LoopInGameThreadWithDelay(100,function()
        if closed then return true end
        local ok,err=pcall(tick)
        if not ok then log("native error "..tostring(err)) finish("error") end
        return closed
    end)
end
return Base
