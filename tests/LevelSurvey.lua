-- Disposable map tests. Only the explicit course exercise moves a pawn
-- toward local interactions. Travel and progression use the game's own
-- checks and hold inputs. The general survey never sets a seed or flag.
local Survey={}
local wanted={CanBeDamaged=true,IsTargetDamageableFrom=true,ApplyDamage=true,GoToLevel=true,SetNewSeed=true,SetNewSeedByString=true,GetAllRunLevelTags=true,
    GetSeedForLevelAsInt=true,GetCurrentSeedAsInt=true,IsCurrentlyInRun=true,
    IsCurrentSeedValid=true,GetCurrentLevelTag=true,GetAllLevelTags=true}
local function valid(v) return v and v:IsValid() end
local function kind(prop)
    local ok,s=pcall(function() return prop:GetClass():GetFName():ToString() end)
    return ok and s or "?"
end
local function signature(fn,log)
    local fields={}
    local key=fn:GetFName():ToString()
    if not wanted[key] then return end
    fn:ForEachProperty(function(prop)
        fields[#fields+1]=prop:GetFName():ToString().."/"..kind(prop)
    end)
    log("level method "..key.." "..table.concat(fields,","))
end
local function resolve(log)
    for _,name in ipairs({"DimensionGameLoopSubsystem","GameLoopSubsystem","AstroGameLoopSubsystem"}) do
        local ok,items=pcall(FindAllOf,name)
        if ok and items and #items==1 and valid(items[1]) then return items[1] end
    end
    -- Check only the names of loaded classes if the short name differs.
    for _,class in ipairs(FindAllOf("Class") or {}) do
        if valid(class) then
            local name=class:GetFName():ToString()
            if name:find("GameLoopSubsystem",1,true) or name:find("ItemDropManager",1,true) then
                log("level class "..name)
                if name:find("GameLoopSubsystem",1,true) then
                    local items=FindAllOf(name) or {}
                    if #items==1 then return items[1] end
                end
            end
        end
    end
end
local function inspect(log)
    local lib=StaticFindObject("/Script/Astro2.Default__DimensionDamageLibrary")
    if valid(lib) then lib:GetClass():ForEachFunction(function(fn) signature(fn,log) end) end
    local sys=resolve(log)
    if not valid(sys) then log("level provider absent") return end
    local class=sys:GetClass()
    log("level provider "..class:GetFName():ToString())
    while valid(class) do
        class:ForEachFunction(function(fn) signature(fn,log) end)
        class=class:GetSuperStruct()
    end
    local function value(name,getter)
        local ok,n=pcall(getter)
        log("level value "..name.." "..(ok and tostring(n) or ("unreadable "..tostring(n))))
    end
    -- Only query names present in both disposable characters. Compare
    -- each response to the corresponding saved seed outside the game.
    -- A saved seed alone does not imply that a level can be entered.
    value("saved expeditions",function()
        local list={}
        for _,level in ipairs({"Castle","Marshland","Tower","Town","Village","WitchMountain"}) do
            local key="Level."..level
            local out={}
            sys:GetSeedForLevelAsInt({TagName=FName(key)},out)
            if type(out.OutInitialSeed)=="number" then
                log("level seed "..key.." "..out.OutInitialSeed)
                list[#list+1]=key
            end
        end
        return table.concat(list,",")
    end)
    value("run",function() return sys:IsCurrentlyInRun() end)
    value("prologue",function() return sys:IsCurrentlyInPrologue() end)
    value("current",function()
        local out={}
        local seed=sys:GetCurrentSeedAsInt(out)
        return tostring(seed).." initial="..tostring(out.OutInitialSeed)
    end)
    value("valid",function()
        local out={}
        local ok=sys:IsCurrentSeedValid(out)
        return tostring(ok).." loaded="..tostring(out.bOutSeedsLoaded)
    end)
    value("village",function()
        local out={}
        local seed=sys:GetSeedForLevelAsInt({TagName=FName("Level.Village")},out)
        return tostring(seed).." initial="..tostring(out.OutInitialSeed)
    end)
end
-- After the local combat drill, compare native objectives and interactions
-- visible in each player's own prologue. CourseWalk tests the local
-- shortcut's approach. CourseLeave tests the gear and actual passage.
local course=os.getenv("WITCHFIRE_VOLLEY")=="Apart"
local function observeCourse(w,log)
    local prefix=w.map:match("^(.+/)")
    local seen,items,types={}, {},{}
    local platform,found=nil,0
    local function record(b,source)
        if not valid(b) then return end
        local full=b:GetFullName()
        local class,name=full:match("^([%w_]+) (/Game/Maps/Prologue/.+)$")
        if not class or not name or name:sub(1,#prefix)~=prefix or seen[full] then return end
        seen[full]=true
        local id=name:match(":PersistentLevel%.([%w_]+)$")
        if not id then return end
        if class=="StaticMeshActor" and id=="End_Portal_ExitPlatform" then
            local a=b:K2_GetActorLocation()
            platform={X=a.X,Y=a.Y,Z=a.Z}
            found=found+1
        end
        if class=="StaticMeshActor" or class=="AmbientSound" or class=="LightmassPortal" then return end
        types[class]=(types[class] or 0)+1
        local key=(class.." "..id):lower()
        local wanted=source=="interaction" or class=="DimensionGameplayAreaVolume" or
            class=="DimensionArenaVolume" or class=="PlayerStart" or class=="TextRenderActor"
        for _,word in ipairs({"portal","trigger","interact","quest","tutorial","checkpoint","passage","gate","objective",
            "journey","prologue","door","exit","extraction","boss","spawnpoint","teleport","waypoint","pickup","altar","event"}) do
            if key:find(word,1,true) then wanted=true break end
        end
        if not wanted or #items>=165 then return end
        local a=b:K2_GetActorLocation()
        items[#items+1]=string.format("%s %s %s %.0f %.0f %.0f",source,class,id,a.X,a.Y,a.Z)
    end
    for _,c in ipairs(FindAllOf("DimensionInteractionComponent") or {}) do
        if valid(c) then record(c:GetOwner(),"interaction") end
    end
    for _,b in ipairs(FindAllOf("Actor") or {}) do
        if valid(b) then record(b,"world") end
    end
    table.sort(items)
    local classes={}
    for k,v in pairs(types) do if v<60 then classes[#classes+1]=k.."="..v end end
    table.sort(classes)
    for i=1,#classes,10 do log("course classes "..table.concat(classes,",",i,math.min(i+9,#classes))) end
    for _,entry in ipairs(items) do log("course point "..entry) end
    log("course observed "..#items)
    if found==1 then return platform end
end
function Survey.keys(c,input,log)
    local found={}
    local mappings=c:GetKeyMappingsForInput(input)
    local function keyName(v)
        local ok,k=pcall(function() return v.Key.KeyName:ToString() end)
        if not ok then ok,k=pcall(function() return v.KeyName:ToString() end) end
        if not ok then ok,k=pcall(function() return v:ToString() end) end
        if not ok and type(v)=="table" then
            for _,value in pairs(v) do
                local ok,key=pcall(function() return value.KeyName:ToString() end)
                if ok then return key end
            end
        end
        return ok and k or (type(v)=="string" and v or type(v))
    end
    local function record(_,item)
        local ok,x=pcall(function() return item:get() end)
        local k=keyName(ok and x or item)
        log("exit action "..type(mappings).." "..k)
        if (k=="E" or k=="F") and found[#found]~=k then found[#found+1]=k end
    end
    if type(mappings)=="table" then
        for i,v in pairs(mappings) do record(i,v) end
    elseif mappings then
        mappings:ForEach(record)
    end
    return found
end
-- A level transition and a local shortcut are separate interactions.
-- Use the unique native level prompt in this local scene and only publish
-- the normal input after the game permits this player to hold it.
local function approach(self,w,pc,log,elapsed)
    local paused=require("UEHelpers").GetGameplayStatics():IsGamePaused(w.pawn)
    if paused then
        if not self.waitingUI then
            self.waitingUI=elapsed
            log("course panel paused "..self.transition)
            local seen={}
            for _,widget in ipairs(FindAllOf("UserWidget") or {}) do
                if valid(widget) and widget:IsVisible() and widget:GetIsEnabled() then
                    local k=widget:GetClass():GetFName():ToString()
                    if not seen[k] and k:lower():match("popup") then
                        seen[k]=true
                        log("course panel widget "..k)
                    end
                end
            end
        end
        -- Only this scripted pickup can request its own information panel
        -- to close. Leave manual menus and any other modal dialog alone.
        if self.transition=="gear" and self.binding and not self.closeTried and elapsed-self.waitingUI>=112 then
            local panel
            for _,widget in ipairs(FindAllOf("WBP_Popup_Findable_C") or {}) do
                if valid(widget) and widget:IsVisible() and widget:GetIsEnabled() and
                    widget:GetFullName():match("^WBP_Popup_Findable_C /Engine/Transient") then
                    if panel then return end
                    panel=widget
                end
            end
            if panel then
                self.closeTried=true
                local ok=pcall(function() panel:RequestClose() end)
                log("course panel close requested "..tostring(ok))
            end
        end
        return
    elseif self.waitingUI then
        log("course panel resumed "..self.transition)
        self.waitingUI=nil
    end
    if self.transition=="gear" and self.binding then
        local f=io.open(w.root.."\\course-exit.local","rb")
        if f then
            local mark=f:read(25)
            f:close()
            if mark=="after-gear" then
                self.transition="passage"
                self.spot,self.approach,self.binding,self.lastState=nil,nil,nil,nil
                self.walk=w.ticks
                log("course result checking passage")
                return
            end
        end
    end
    local gear=self.transition=="gear"
    local class=gear and "BP_Prologue_ClimbingGearPickup_C" or "BP_LevelChangeInteraction_C"
    local target,c
    for _,part in ipairs(FindAllOf("DimensionInteractionComponent") or {}) do
        local b=valid(part) and part:GetOwner()
        if valid(b) and b:GetFullName():match("^"..class.." /Game/Maps/Prologue/") then
            if target then self.walk=nil log("course unavailable multiple transitions") return end
            target,c=b,part
        end
    end
    if not target then return end
    local p=target:K2_GetActorLocation()
    local q=w.pawn:K2_GetActorLocation()
    if not self.approach or (elapsed-self.approach>=28 and not self.binding and not c:IsAnyInteractionInProgress()) then
        if w.pawn.CharacterMovement.MovementMode~=1 or not w.contactReady or not w.remote or w.ticks-w.updated>3 then return end
        -- Choose an unobstructed side using the game's collision checks.
        local angles={180,0,90,-90,135,45,-45,-135}
        repeat
            self.spot=(self.spot or 0)+1
            if not angles[self.spot] then self.walk=nil return end
            local yaw=target:K2_GetActorRotation().Yaw+angles[self.spot]
            local r={Roll=0,Pitch=gear and -42 or -12,Yaw=yaw-180}
            local ok=false
            for _,offset in ipairs({{125,115},{165,180},{200,260},{130,335},{240,115}}) do
                local dx,dy=offset[1]*math.cos(math.rad(yaw)),offset[1]*math.sin(math.rad(yaw))
                ok=w.pawn:K2_TeleportTo({X=p.X+dx,Y=p.Y+dy,Z=p.Z+offset[2]},r)
                if ok then break end
            end
            log(string.format("course approach %s yaw=%.1f",tostring(ok),yaw))
            if ok then
                pc:SetControlRotation(r)
                self.approach=elapsed
                return
            end
        until false
    end
    if not self.binding and elapsed-self.approach==7 then
        local dx,dy=p.X-q.X,p.Y-q.Y
        local pitch=math.deg(math.atan(p.Z-q.Z-65,math.sqrt(dx*dx+dy*dy)))
        pc:SetControlRotation({Roll=0,Pitch=math.max(-78,pitch),Yaw=math.deg(math.atan(dy,dx))})
    end
    local input=c:GetCurrentActiveInput()
    local here=valid(c.CollidingController) and c.CollidingController:GetAddress()==pc:GetAddress()
    local busy=c:IsAnyInteractionInProgress()
    local permitted=here and c.bInteractionEnabled and c.bInteractionInputEnabled and c.bInteractionVisible and
        type(input)=="number" and input>=0 and input<=2 and not busy and c:CanStartAnyInteractionForController(pc,input)
    local state=string.format("%.0f %.0f %.0f mode=%d here=%s enabled=%s input=%s visible=%s action=%s busy=%s permitted=%s",
        q.X,q.Y,q.Z,w.pawn.CharacterMovement.MovementMode,tostring(here),tostring(c.bInteractionEnabled),
        tostring(c.bInteractionInputEnabled),tostring(c.bInteractionVisible),tostring(input),tostring(busy),tostring(permitted))
    if self.lastState~=state then self.lastState=state log("course status "..self.transition.." "..state) end
    if permitted and elapsed-self.approach>=21 and w.pawn.CharacterMovement.MovementMode==1 and
        w.contactReady and w.remote and w.ticks-w.updated<=3 and not self.binding then
        self.binding=true
        log("course binding "..self.transition.." "..table.concat(Survey.keys(c,input,log),","))
    end
end
local function walk(self,w,log)
    local elapsed=w.ticks-self.walk
    if elapsed>(self.transition and 950 or 310) or not valid(w.pawn) or w.pawn:GetHealth()<=0 or
        not valid(w.pawn.CharacterMovement) then self.walk=nil return end
    if elapsed<76 then return end
    local p=self.platform
    local pc=w.pawn:GetController()
    if not valid(pc) or not valid(pc.Pawn) or pc.Pawn:GetAddress()~=w.pawn:GetAddress() then return end
    if self.transition then return approach(self,w,pc,log,elapsed) end
    if not self.walked and w.pawn.CharacterMovement.MovementMode==1 and w.contactReady and w.remote and w.ticks-w.updated<=3 then
        self.walked=true
        local ok=w.pawn:K2_TeleportTo({X=p.X,Y=p.Y,Z=p.Z+115},{Yaw=0,Pitch=0,Roll=0})
        log("course platform "..tostring(ok))
        if not ok then self.walk=nil return end
    end
    if self.walked and elapsed%21==0 then
        local q=w.pawn:K2_GetActorLocation()
        log(string.format("course position %.0f %.0f %.0f mode=%d",q.X,q.Y,q.Z,w.pawn.CharacterMovement.MovementMode))
        for _,c in ipairs(FindAllOf("DimensionInteractionComponent") or {}) do
            local actor=valid(c) and c:GetOwner()
            if valid(actor) then
                local v=actor:K2_GetActorLocation()
                local d=math.sqrt((v.X-q.X)^2+(v.Y-q.Y)^2+(v.Z-q.Z)^2)
                if d<3500 then log("course local "..actor:GetClass():GetFName():ToString().." cm="..
                    math.floor(d).." enabled="..tostring(c.bInteractionInputEnabled).." visible="..tostring(c.bInteractionVisible)) end
            end
        end
        if elapsed>175 and not self.resampled then self.resampled=true observeCourse(w,log) end
    end
end
local function requestSurvey(self,w,log)
    if not course or not w.tutorial or w.run~=1 or w.ticks%7~=0 then return end
    if self.walk then
        local ok,why=pcall(walk,self,w,log)
        if not ok then self.walk=nil log("course unavailable "..tostring(why)) end
    end
    if self.readCourse then return end
    local f=io.open(w.root.."\\course.local","rb")
    if not f then return end
    local mark=f:read(25)
    f:close()
    if mark~="cliff-cleared" and mark~="cliff-platform" and mark~="cliff-leave" then return end
    self.readCourse=true
    local ok,point=pcall(observeCourse,w,log)
    if not ok then log("course unavailable "..tostring(point)) return end
    if mark=="cliff-leave" then self.transition,self.walk="gear",w.ticks end
    if mark=="cliff-platform" and point then self.platform,self.walk=point,w.ticks end
end
-- Read the local hub only after Continue has produced a living character.
-- The title screen also uses Base. Neither a menu nor a peer chooses a trip.
function Survey:hub(pc,pawn,log)
    if not valid(pc) or not valid(pawn) or pawn:GetMaxHealth()<=0 or pawn:GetHealth()<=0 then return end
    if self.hubDone then
        if self.station then return self.station:observe(pc,pawn,log,Survey.keys) end
        self.hubTicks=self.hubTicks+1
        if self.hubTicks%8==0 then
            local f=io.open(os.getenv("LOCALAPPDATA").."\\hub-select.local","rb")
            if f then
                local mark=f:read(32)
                f:close()
                if mark=="open-station" or mark=="collect-chart" then
                    self.station=require("StationDrill")
                    self.station.chart=mark=="collect-chart"
                end
            end
        end
        return
    end
    self.hubTicks=(self.hubTicks or 0)+1
    if self.hubTicks<110 then return end
    self.hubDone=true
    local list={}
    for _,part in ipairs(FindAllOf("DimensionInteractionComponent") or {}) do
        local actor=valid(part) and part:GetOwner()
        if valid(actor) and actor:GetFullName():match(" /Game/Maps/Base/") then
            local point=actor:K2_GetActorLocation()
            list[#list+1]=string.format("%s %.0f %.0f %.0f enabled=%s visible=%s",actor:GetClass():GetFName():ToString(),
                point.X,point.Y,point.Z,tostring(part.bInteractionEnabled),tostring(part.bInteractionVisible))
        end
    end
    table.sort(list)
    for i=1,math.min(#list,80) do log("hub point "..list[i]) end
    log("hub observed "..#list)
end
function Survey:sample(world,log)
    requestSurvey(self,world,log)
    if (self.map==world.map and self.visit==world.run) or world.ticks<35 then return end
    self.map,self.visit=world.map,world.run
    local ok,why=pcall(inspect,log)
    if not ok then log("level survey failed "..tostring(why)) end
end
return Survey
