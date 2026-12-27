-- Only the installed Village actors supply quest data. A cue describes
-- a new activation this visit, never a completion, reward or saved choice.
local Story={}
local function valid(o) return o and o:IsValid() end
local function same(a,b) return valid(a) and valid(b) and a:GetAddress()==b:GetAddress() end
local names={"Elias","Elias_TheVigil","Elias_PrayerBook","Elias_HealersHouse","Elias_DayTwentySeven",
    "Elias_ScourgesWork","Elias_RomesSilence","Cain_OfferedHand","Cain_Lullaby","Collector_Q1","Collector_Q1_Part2"}
local ids={}
for i,k in ipairs(names) do ids["DA_Questline_"..k]=i end
local function near(peer,entry)
    local p=peer:K2_GetActorLocation()
    for _,o in ipairs(entry.anchors) do
        if valid(o) then
            local q=o:K2_GetActorLocation()
            if (p.X-q.X)^2+(p.Y-q.Y)^2+(p.Z-q.Z)^2<2000^2 then return true end
        end
    end
    return false
end
local function identify(data)
    return valid(data) and ids[data:GetFName():ToString()]
end
local function gather(story)
    local entries={}
    for _,cl in ipairs({"BP_StoryQuestActorBase_C","BP_StoryPickup_Base_C","BP_StoryQuestInteractionActorBase_C"}) do
        for _,o in ipairs(FindAllOf(cl) or {}) do
            if valid(o) and o:GetFullName():find((" /Game/Maps/"..(require("NativeRoutes").level or "Village").."/"),1,true) then
                local d
                if cl=="BP_StoryQuestActorBase_C" then d=o.QuestlineData else d=o.AssociatedQuestline end
                local i=identify(d)
                if i then
                    local e=entries[i]
                    if not e then
                        e={data=d,anchors={},initial=story:IsQuestlineActive(d) or story:IsQuestlineCompleted(d)}
                        entries[i]=e
                    end
                    if same(d,e.data) then e.anchors[#e.anchors+1]=o end
                end
            end
        end
    end
    return entries
end
function Story.new(role,log)
    local story,entries,untilTime
    local nextPoll=0
    local hint=require("Prompt").new(log,true)
    return function(pc,peer,out,packet,now)
        if now<nextPoll or not packet then return end
        nextPoll=now+0.35
        if not entries then
            local list=FindAllOf("DimensionStorySubsystem") or {}
            local subs=FindAllOf("DimensionQuestSubsystem") or {}
            if #list~=1 or #subs~=1 or not valid(list[1]) or not valid(subs[1]) then return end
            if role=="guest" and not valid(subs[1].CachedPlayerController) and pc.Pawn:IsLocallyControlled() then
                subs[1].CachedPlayerController=pc
            end
            if not same(subs[1].CachedPlayerController,pc) then return end
            story=list[1]
            entries=gather(story)
            log("story ready")
        end
        if not valid(story) then return end
        if untilTime and now>untilTime then hint:update(nil) untilTime=nil end
        if (role=="host" and out or packet).patient~=0 then return end
        for i,e in pairs(entries) do
            local bit=1 << (i-1)
            if not e.initial and not e.done and valid(e.data) then
                local remote=(packet.story & bit)~=0
                local active=story:IsQuestlineActive(e.data)
                if active then
                    e.done=true
                    out.story=out.story | bit
                    log("story observed "..names[i])
                elseif remote and not e.checked then
                    e.checked=true
                    if (role=="guest" or near(peer,e)) and not story:IsQuestlineCompleted(e.data) then
                        story:ActivateQuestline(e.data,{})
                        if story:IsQuestlineActive(e.data) and story:GetActiveQuestID(e.data)>=0 then
                            e.done=true
                            out.story=out.story | bit
                            log("story joined "..names[i])
                            local title=names[i]:gsub("_","  "):gsub("(%l)(%u)","%1 %2")
                            hint:update("QUEST    /    "..title)
                            untilTime=now+4
                        else log("story unavailable "..names[i]) end
                    else log("story rejected "..names[i]) end
                end
            end
        end
    end
end
return Story
