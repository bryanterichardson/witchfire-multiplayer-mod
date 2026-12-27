-- The listen server keeps a subset of Village's placed extraction sites.
-- A guest can retain all twenty. Key presentation by the stable arch name.
-- Never call OpenPortal, overlap, extraction, vote or travel from a cue.
local Portal={}
local keys={"FishermenVillage","Cliff","Mill","MillBottom","Village","HangmansBeach","Cape",
    "Witchhill","Witchhouse","Quarry","Lighthouse","DevilHole","SunnyGrove","VillageCliff",
    "FishwifesThroat","Mill_6","MillForest","CarpentersVillage","SunkenVillage","OverhangCliff"}
local ids={}
if require("NativeRoutes").level=="Tower" then
    -- Two numbered arches differ by an underscore.
    local island={"_2","2","3","4","5","_RandomExit","_RandomExit2","_RandomExit3","_RandomExit4"}
    for i,k in ipairs(island) do ids["BP_ExtractionSitePortal"..k]=1<<(i-1) end
else
    for i,k in ipairs(keys) do ids["BP_ExtractionSitePortal_"..k]=1<<(i-1) end
end
local fields={"portal","radar","map","p1","p2","p3","p4","p5"}
local function valid(o) return o and o:IsValid() end
local function discover()
    local found={}
    for _,s in ipairs(FindAllOf("ExtractionSite_C") or {}) do
        if valid(s) and s:GetFullName():find((" /Game/Maps/"..(require("NativeRoutes").level or "Village").."/"),1,true) and valid(s.ExtractionPortal) then
            local id=ids[s.ExtractionPortal:GetFName():ToString()]
            if id then
                if found[id] then return end
                found[id]=s
            end
        end
    end
    return found
end
local function has(value,id) return value & id ~= 0 end
local function lit(f)
    return valid(f) and f:IsVisible() and f:IsActive() and not f.bHiddenInGame
end
local function snapshot(sites,out)
    for _,field in ipairs(fields) do out[field]=0 end
    for id,s in pairs(sites) do
        local a=valid(s) and s.ExtractionPortal
        if valid(a) and s.IsActive and a.IsActive and not a.bHidden then
            out.portal=out.portal | id
            if s["Visible on Radar"] then out.radar=out.radar | id end
            if a.ShouldBeVisibleOnMap then out.map=out.map | id end
            for j=1,5 do
                local k="p"..j
                if lit(a["PortalP"..j]) then out[k]=out[k] | id end
            end
        end
    end
    local state={}
    for _,field in ipairs(fields) do state[#state+1]=out[field] end
    return table.concat(state,"/")
end
local function sync(sites,packet,hidden)
    for id,s in pairs(sites) do
        local a=valid(s) and s.ExtractionPortal
        if valid(a) then
            local present=has(packet.portal,id)
            if not present then
                -- Retain the placed actors so a later host activation can
                -- be shown. Only suspend interaction on extra local copies.
                if not hidden[id] then
                    hidden[id]={arch=a:GetAddress(),touch=a:GetActorEnableCollision(),zone=s:GetActorEnableCollision()}
                end
                if a:GetActorEnableCollision() then a:SetActorEnableCollision(false) end
                if s:GetActorEnableCollision() then s:SetActorEnableCollision(false) end
                if not a.bHidden then a:SetActorHiddenInGame(true) end
                s.IsActive=false
                a.IsActive=false
            else
                local prior=hidden[id]
                if prior and prior.arch==a:GetAddress() then
                    if prior.touch then a:SetActorEnableCollision(true) end
                    if prior.zone then s:SetActorEnableCollision(true) end
                end
                hidden[id]=nil
                if a.bHidden then a:SetActorHiddenInGame(false) end
                s.IsActive=true
                a.IsActive=true
            end
            s["Visible on Radar"]=has(packet.radar,id)
            a.ShouldBeVisibleOnMap=has(packet.map,id)
            for j=1,5 do
                local f=a["PortalP"..j]
                if valid(f) then
                    if present and has(packet["p"..j],id) then
                        if f.bHiddenInGame then f:SetHiddenInGame(false,false) end
                        if not f:IsVisible() then f:SetVisibility(true,false) end
                        if not f:IsActive() then f:Activate(true) end
                    elseif f:IsActive() then
                        f:Deactivate()
                        f:SetVisibility(false,false)
                    end
                end
            end
        end
    end
end
function Portal.new(role,log)
    local sites,last,entry,checked
    local hidden,nextPoll,nextScan={},0,0
    return function(now,out,packet)
        if now<nextPoll then return end
        nextPoll=now+0.20
        if now>=nextScan then
            sites=discover()
            nextScan=now+2
        end
        if not sites or not valid(sites[1]) then return end
        local key,visible
        if role=="host" then
            key=snapshot(sites,out)
            visible=has(out.p3,1)
            if visible~=entry then log("entry portal host "..tostring(visible)) entry=visible end
        else
            if not packet or packet.portal==0 then return end
            sync(sites,packet,hidden)
            local actual={}
            key=snapshot(sites,actual)
            visible=has(actual.p3,1)
            if visible~=entry then
                log("entry portal effect "..tostring(visible))
                entry=visible
            end
        end
        if key~=last or not checked or now-checked>=25 then
            log("portal display "..key)
            if role=="guest" and checked and now-checked>=25 then log("entry portal sustained "..tostring(visible)) end
            checked,last=now,key
        end
    end
end
Portal.discover=discover
return Portal
