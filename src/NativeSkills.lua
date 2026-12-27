-- The travel guest keeps the correct row handles but can lose both
-- runtime montage lists. Rehydrate only empty sets from that pawn's own
-- installed table. The data table stays read-only. Keep no asset references.
local Skills={}
local function valid(o) return o and o:IsValid() end
local function same(a,b) return valid(a) and valid(b) and a:GetAddress()==b:GetAddress() end
local function restore(b,key,log)
    local current=b[key]
    if #current.Montages>0 then return true end
    local handle=b[key.."Handle"]
    local table=handle.DataTable
    if not valid(table) or table:GetFullName()~="DataTable /Game/Gameplay/Weapons/Data/SkillsMontageSets.SkillsMontageSets" then return end
    local name=handle.RowName:ToString()
    if name=="None" then return end
    local row=table:FindRow(name)
    if not row or row:GetFullName()~="ScriptStruct /Script/Astro2.DimensionWeaponMontageSet" or
        row:GetFullName()~=current:GetFullName() or #row.Montages==0 or #current.PersistentObjectPointers~=0 then return end
    b[key]=row
    local count=#b[key].Montages
    log("actions restored "..key.." "..name.." count="..count)
    return count==#row.Montages
end
function Skills.new(role,log)
    if role~="guest" then return end
    local settled,attempts
    return function(pc)
        local b=pc.Pawn
        if not valid(b) or not b:IsLocallyControlled() or b:HasAuthority() or not same(b:GetController(),pc) or
            not same(b,pc.AcknowledgedPawn) or b:GetHealth()<=0 then return end
        if settled~=b:GetAddress() then settled,attempts=b:GetAddress(),0 end
        if attempts>=20 then return end
        local g=b:GetWeapon()
        if not valid(g) or not same(g.MyPawn,b) or not same(g:GetOwner(),b) or not g:IsEquipped() or not g:IsIdle() then return end
        attempts=attempts+1
        local skills=restore(b,"SkillsMontageSet",log)
        local hands=restore(b,"UnarmedMontageSet",log)
        if skills and hands then attempts=20
        elseif attempts>=20 then log("actions missing guest montage data") end
    end
end
return Skills
