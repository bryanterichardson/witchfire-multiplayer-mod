-- Only in disposable rehearsals. Spend either fixture funds or the actual
-- proceeds of a completed expedition selected by the same launcher.
do
local source=os.getenv("WITCHFIRE_TRIAL_LEVEL")
local pair=source=="paired" and hub==true
if pair or source=="1" or source=="earned" then
    local done
    local function run()
        local pc=gs:GetPlayerController(ue.GetWorld(),0)
        local b=pc.Pawn
        local m=b:GetPlayerAttributeComponent()
        local a=b:GetDimensionAbilitySystemComponent()
        local function show(label)
            log("xp "..label.." level="..m:GetPlayerLevel().." hp="..b:GetMaxHealth().." fire="..b:GetWitchfireStacks()..
                " available="..m:GetAvailableWitchfire().." pending="..tostring(m:HasAnyAttributeUpdates()))
        end
        show("before")
        local cost=m:GetAttributeIncreaseWitchfireCost(m:GetPlayerLevel(),1)
        log("xp offer cost="..cost.." allowed="..m:GetAvailableAttributeIncreases(false))
        if m:GetPlayerLevel()~=1 or m:HasAnyAttributeUpdates() or cost<=0 or b:GetWitchfireStacks()<cost then return end
        if (pair or source=="1") and b:GetWitchfireStacks()~=20000 then return end
        local attrs=m:GetAllPlayerAttributes()
        local applied=false
        for _,entry in ipairs(attrs) do
            assert(entry:type()=="LocalUnrealParam","unexpected entry")
            local attr=entry:get()
            assert(attr:type()=="UScriptStruct","unexpected attribute")
            local n=a:ToStringAttribute(attr):ToString()
            log("xp attr "..n)
            if not applied and n:find(pair and role=="guest" and "MindLevel" or "FleshLevel",1,true) and m:CanUpdateAttribute(attr,1,true) then
                applied=true
                m:UpdateAttribute(attr,1,{},true)
                show("preview")
                if m:HasAnyAttributeUpdates() and m:GetUpdatedPlayerLevel()==2 then
                    m:ApplyAttributeUpdates()
                    show("purchase")
                end
            end
        end
    end
    LoopInGameThreadWithDelay(100,function()
        if done then return true end
        if pair then
            if not playing or os.time()-playing<3 then return false end
        else
            local f=io.open(dir.."base.ready","rb")
            if not f then return false end
            f:close()
        end
        done=true
        local ok,err=pcall(run)
        if not ok then log("xp error "..tostring(err)) end
        return true
    end)
end
end
