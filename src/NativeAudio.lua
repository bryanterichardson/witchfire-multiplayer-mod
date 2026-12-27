-- Recover only the guest's travel audio state after the actual loading
-- screen has closed. Leave all volume preferences and gameplay mixes alone.
local Audio={}
local function valid(o) return o and o:IsValid() end
local function same(a,b) return valid(a) and valid(b) and a:GetAddress()==b:GetAddress() end
-- A replicated character can retain its row handle while both arrays
-- are empty. Fill only that actor's runtime copy and resolve the entries
-- with the game's own sound loader. Never edit a shared table entry.
local function populate(o,key,table,rowName,log,label)
    if not valid(table) or o:IsSoundDataLoaded() or #o[key].Sounds~=0 or rowName=="None" then return end
    local row=table:FindRow(rowName)
    if not row or row:GetFullName()~=o[key]:GetFullName() or #row.SoundData<1
        or #row.SoundData>512 or #row.Sounds~=0 then return end
    o[key]=row
    local entries={}
    o[key].SoundData:ForEach(function(_,v) entries[#entries+1]=v:get() end)
    o[key].Sounds=entries
    if #o[key].Sounds~=#entries or #entries~=#row.SoundData then return end
    o:OnSoundDataLoadedCallback(0,{})
    local loaded=0
    o[key].Sounds:ForEach(function(_,v)
        if valid(v:get().SoundCueInstance) then loaded=loaded+1 end
    end)
    log("audio resolved "..label.." "..rowName.." "..loaded.."/"..#entries.." ready="..tostring(o:IsSoundDataLoaded()))
end
local function character(b,log,label)
    if not valid(b) or b:HasAuthority() or b:IsSoundDataLoaded() or #b.CharacterSoundData.SoundData>0 then return end
    local h=b.CharacterSoundDataHandle
    if not valid(h.DataTable) or not h.DataTable:GetFullName():find("DataTable /Game/Audio/",1,true) then return end
    populate(b,"CharacterSoundData",h.DataTable,h.RowName:ToString(),log,label)
end
local weapons={BP_HandCannon_Medium_C="Medium",BP_HandCannon_Light_C="Light",BP_HandCannon_Heavy_C="Heavy"}
local function weapon(b,log)
    local g=b:GetWeapon()
    if not valid(g) or not same(g.MyPawn,b) or not same(g:GetOwner(),b) or g:HasAuthority()
        or g:IsSoundDataLoaded() then return end
    -- Replication can supply the descriptors without their playable cues.
    -- populate checks the runtime Sounds array before touching the copy.
    local kind=weapons[g:GetClass():GetFName():ToString()]
    if not kind then return end
    local dt=StaticFindObject("/Game/Gameplay/Weapons/Data/WeaponSoundData.WeaponSoundData")
    populate(g,"WeaponSoundData",dt,"HandCannon."..kind,log,"weapon")
end
function Audio.new(role,gs,log)
    if role~="guest" then return end
    local owner,since,ready,heard,retry
    return function(pc,now)
        local b=pc.Pawn
        if not valid(b) or b:HasAuthority() or not b:IsLocallyControlled() or not same(b:GetController(),pc) then return end
        if owner~=b:GetAddress() then owner,since,ready,heard,retry=b:GetAddress(),nil,nil,nil,0 end
        if ready then
            local g=b:GetWeapon()
            if not valid(g) or g:GetAddress()==heard or now<retry or not g:IsIdle() then return end
            retry=now+0.5
            if not gs:IsGamePaused(pc) and same(pc:GetViewTarget(),b) then
                weapon(b,log)
                if g:IsSoundDataLoaded() then heard=g:GetAddress() end
            end
            return
        end
        local gi=gs:GetGameInstance(pc)
        if not valid(gi) or gi.LoadingScreenShown or gi:IsLoadingScreenShown() or gs:IsGamePaused(pc)
            or pc.bShowMouseCursor or not gi:IsGameplayEnabled() or not same(pc:GetViewTarget(),b) then since=nil return end
        since=since or now
        if now-since<1.2 then return end
        -- These four transient mixes attenuate whole groups of sounds.
        -- Pop once, after the guest's menu-to-Village transition only.
        for _,mix in ipairs(FindAllOf("SoundMix") or {}) do
            local k=valid(mix) and mix:GetFName():ToString()
            if (k=="SCM_LoadingScreenMix" and same(mix,gi.LoadingScreenMix)) or
                (k=="SCM_FadeAllInMix" and same(mix,gi.FadeAllInMix)) or
                k=="SCM_MainMenu" or k=="SCM_Menu" then
                gs:PopSoundMixModifier(pc,mix)
                log("audio travel mix released "..k)
            end
        end
        pc:ClearAudioListenerOverride()
        pc:ClearAudioListenerAttenuationOverride()
        character(b,log,"player")
        weapon(b,log)
        local g=b:GetWeapon()
        log("audio guest gameplay listener body="..tostring(b:IsSoundDataLoaded()).." weapon="..tostring(valid(g) and g:IsSoundDataLoaded()))
        if valid(g) and g:IsSoundDataLoaded() then heard=g:GetAddress() end
        ready=true
    end
end
-- Reuse the native visit's existing list. Limit the work per update
-- when a new group comes into replication range.
function Audio.actors(log)
    local finished,reported={},{}
    return function(enemies)
        local left=2
        for _,o in ipairs(enemies) do
            if left==0 then return end
            if valid(o) and not o:IsLocallyControlled() and not o:HasAuthority() and o.bReplicates and o:GetHealth()>0 then
                local id=o:GetFullName()
                if not finished[id] and id:find((" /Game/Maps/"..(require("NativeRoutes").level or "Village").."/"),1,true) then
                    finished[id]=true
                    left=left-1
                    local ok,err=pcall(character,o,log,"actor")
                    if not ok and not reported.error then
                        reported.error=true
                        log("audio actor unavailable "..tostring(err))
                    end
                end
            end
        end
    end
end
function Audio.hit(gs,b,log)
    if not b:IsLocallyControlled() or b:HasAuthority() then return end
    local sound=b.OnHitSound
    if not valid(sound) or not sound:IsA("/Script/Engine.SoundBase") then return end
    local empty=CreateInvalidObject()
    gs:PlaySound2D(b,sound,1,1,0,empty,empty,false)
    log("audio guest damage "..sound:GetFName():ToString())
end
return Audio
