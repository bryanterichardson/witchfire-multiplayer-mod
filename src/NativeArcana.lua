-- Each game owns one native picker. Only confirmed, revealed choices
-- from paid ordinary rows are reported. The host resolves every effect
-- locally against the other pawn and the number of confirmed drops.
local Arcana={}
local path="/Game/Gameplay/Inventory/Data/VariaBoosterItemsData.VariaBoosterItemsData"
local definitions="/Game/Gameplay/Events/Boosters/BoosterDataDetails.BoosterDataDetails"
local names={"HEALTH_01","STAMINA_02"}
local function valid(v) return v and v:IsValid() end
local function same(a,b) return valid(a) and valid(b) and a:GetAddress()==b:GetAddress() end
local function lookup(handle)
    if valid(handle.DataTable) and handle.DataTable:GetFullName()=="DataTable "..path then
        local key=handle.RowName:ToString()
        for i,name in ipairs(names) do
            if key=="Booster.Varia."..name then return i end
        end
    end
    -- Reserve the paid row even for a different type of ability. It
    -- cannot be reused later to apply a second effect on the server.
    return 15
end
local function read(m,row,log)
    local id=m:GetBoosterSetIDByBoosterPickerSetIndex(row-1)
    if id<0 or not m:IsValidBoosterSetID(id) or m:IsBoosterSetPendingLoad(id) or m:IsBoosterSetCorrupted(id) then return end
    local code,count=nil,0
    m.BoosterSetsMap:ForEach(function(ref,val)
        if ref:get()~=id then return end
        local set=val:get()
        if set.bPendingLoad or not set.bBoosterPickerSet then return end
        set.Boosters:ForEach(function(i,v)
            local index=i-1
            if not m:IsBoosterActivated(id,index) then return end
            count=count+1
            if not m:IsBoosterEnabled(id,index) or not m:IsBoosterRevealed(id,index) then return end
            local h=v:get()
            code=lookup(h)
            log("arcana active row="..row.." option="..index.." name="..h.RowName:ToString().." code="..code)
        end)
    end)
    if count==1 then return code end
end

-- Each digit is immutable for a visit. A full snapshot survives packet
-- loss. Consume a choice before invoking native code, even if it throws.
function Arcana.accept(receipt,packed,earned,apply)
    if type(packed)~="number" or packed%1~=0 or packed<1 or packed>0x0fffffff then return end
    for row=1,math.min(earned,7) do
        local shift=4*(row-1)
        local code=(packed>>shift)&15
        if not receipt[row] and code>0 and (names[code] or code==15) then
            receipt[row]=code
            if names[code] and not receipt.used[code] then
                receipt.used[code]=true
                if apply(code,row) then receipt.confirmed=receipt.confirmed | (code<<shift) end
            end
        end
    end
end

local function effect(code,sys)
    local name=names[code]
    local dt=StaticFindObject(path)
    if not valid(dt) then return end
    local item=dt:FindRow("Booster.Varia."..name)
    if not item then return end
    local h=item.ItemDetailsHandle
    if not valid(h.DataTable) or h.DataTable:GetFullName()~="DataTable "..definitions or
        h.RowName:ToString()~="Varia."..name then return end
    local d=h.DataTable:FindRow(h.RowName:ToString())
    if not d or d.bCustomTrigger or d.bApplyOnEveryWeapon or d.Uses~=0 or d.Duration~=0 or #d.BoosterEffects~=1 then return end
    local asset="BoosterEffect_"..name
    local target="/Game/Gameplay/Events/Boosters/Effects/Varia/"..asset.."."..asset.."_C"
    local cls
    d.BoosterEffects:ForEach(function(_,ref)
        local e=ref:get()
        local function text(soft)
            local value=sys:Conv_SoftClassReferenceToString(soft)
            return type(value)=="string" and value or value:ToString()
        end
        if e.ApplyPolicy==1 and text(e.Modifier)=="" and text(e.Ability)=="" and text(e.Effect)==target then
            cls=sys:LoadClassAsset_Blocking(e.Effect)
        end
    end)
    if valid(cls) and cls:GetFullName()=="BlueprintGeneratedClass "..target then return cls end
end
local function remote(pc,b)
    if not valid(pc) or not valid(pc.Pawn) or not valid(b) or same(b,pc.Pawn) or
        not pc.Pawn:IsLocallyControlled() or not pc.Pawn:HasAuthority() or not b:HasAuthority() or
        b:IsLocallyControlled() or b:GetHealth()<=0 then return end
    local c=b:GetController()
    if not valid(c) or same(c,pc) or not same(c.Pawn,b) then return end
    local a=b:GetDimensionAbilitySystemComponent()
    if valid(a) and not same(a,pc.Pawn:GetDimensionAbilitySystemComponent()) then return a end
end
-- Confirm the specific change on the server. Extra stamina from kills
-- and current HP are independent of these two maximum attributes.
local function maximum(b,a,code)
    if code==1 then return b:GetMaxHealth() end
    local value
    a.SpawnedAttributes:ForEach(function(_,entry)
        local o=entry:get()
        if valid(o) then
            o:GetClass():ForEachProperty(function(p)
                if p:GetFName():ToString()=="MaxBaseStamina" then value=o.MaxBaseStamina end
            end)
        end
    end)
    return value
end
function Arcana.new(role,log)
    local receipt={used={},confirmed=0}
    local last,who,reported,settled=0,nil,0,0
    return function(pc,peer,out,packet,earned,now,m)
        if not packet or earned==0 or now<last then return end
        last=now+0.25
        if role=="guest" then
            if not valid(m) or not same(pc,m.PlayerController) or not same(pc.Pawn,m.CachedPlayer) or pc.Pawn:HasAuthority() then return end
            local count=m:GetBoosterPickerRowCountWithActiveBoosters()
            if count>settled then
                local confirmed=0
                for row=1,math.min(earned,m:GetBoosterPickerSetsCount(),7) do
                    local shift=4*(row-1)
                    if ((reported>>shift)&15)==0 then
                        local code=read(m,row,log)
                        if code then reported=reported | (code<<shift) end
                    end
                    if ((reported>>shift)&15)~=0 then confirmed=confirmed+1 end
                end
                settled=confirmed
            end
            out.arcana=reported
            if receipt.confirmed~=packet.arcana then
                receipt.confirmed=packet.arcana
                log("arcana server receipt "..receipt.confirmed)
            end
            return
        end
        if packet.arcana==0 or packet.arcana==receipt.confirmed or out.patient~=0 or out.progress~=0 then return end
        if receipt.last==packet.arcana and receipt.earned==earned then return end
        local a=remote(pc,peer)
        if not a or who and who~=peer:GetAddress() then return end
        who=peer:GetAddress()
        receipt.last,receipt.earned=packet.arcana,earned
        Arcana.accept(receipt,packet.arcana,earned,function(code,row)
            local cls=effect(code,require("UEHelpers").GetKismetSystemLibrary())
            if not cls or not same(a,remote(pc,peer)) then log("arcana unavailable "..code) return end
            local before=maximum(peer,a,code)
            if not before or before<=0 then return end
            a:BP_ApplyGameplayEffectToSelf(cls,1.0,{})
            peer:ForceNetUpdate()
            local after=maximum(peer,a,code)
            log("arcana guest effect "..names[code].." row="..row.." from="..before.." to="..tostring(after))
            return after and after>before
        end)
        out.arcana=receipt.confirmed
    end
end
return Arcana
