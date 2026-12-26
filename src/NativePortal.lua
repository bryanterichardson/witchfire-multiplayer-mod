-- The Village return arch is a placed, non-replicating effect. Its guest
-- timer can expire minutes before the host's. Mirror the visible phase only.
-- No interaction, vote, portal overlap or travel method is called.
local Portal={}
local function valid(o) return o and o:IsValid() end
local function find()
    local found
    for _,s in ipairs(FindAllOf("ExtractionSite_C") or {}) do
        if valid(s) and s.ExtractionZoneType==0 and valid(s.ExtractionPortal)
            and s:GetFullName():find(" /Game/Maps/Village/",1,true)
            and s.ExtractionPortal:GetFName():ToString()=="BP_ExtractionSitePortal_FishermenVillage" then
            if found then return end
            found=s
        end
    end
    return found
end
function Portal.new(role,log)
    local site,last,since,changed,checked,nextPoll
    local function hide()
        if valid(changed) then
            changed:Deactivate()
            changed:SetVisibility(false,false)
        end
        changed=nil
    end
    return function(now,out,packet)
        if nextPoll and now<nextPoll then return end
        nextPoll=now+0.25
        if not valid(site) then site=find() end
        local portal=valid(site) and site.ExtractionPortal
        if not valid(portal) then
            out.portal=false
            hide()
            return
        end
        local effect=portal.PortalP3
        if not valid(effect) then out.portal=false return end
        if role=="host" then
            out.portal=site.IsActive==true and portal.IsActive==true and not portal.bHidden
                and effect:IsVisible() and effect:IsActive() and not effect.bHiddenInGame
            if out.portal~=last then log("entry portal host "..tostring(out.portal)) last=out.portal end
            return
        end
        if packet then since=now last=packet.portal end
        if not last or not since or now-since>1 then
            if changed then hide() log("entry portal effect off") end
            return
        end
        if not effect:IsActive() or not effect:IsVisible() then
            changed=effect
            effect:SetVisibility(true,false)
            if not effect:IsActive() then effect:Activate(true) end
        end
        if not checked then
            checked=now
            log("entry portal effect "..tostring(effect:IsVisible() and effect:IsActive()).." local="..tostring(portal.IsOpen))
        elseif now-checked>=25 then
            log("entry portal sustained "..tostring(effect:IsVisible() and effect:IsActive() and not portal.bHidden
                and not effect.bHiddenInGame).." local="..tostring(portal.IsOpen).." time="..math.floor(site.TimeToClose))
            checked=now
        end
    end
end
return Portal
