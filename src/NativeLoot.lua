-- Only exact, ordinary, non-cursed single-package drops are eligible.
-- No item names, quantities or inventory choices come from the guest.
local Loot={}
local common="/Game/Gameplay/Inventory/Data/CommonItemsData.CommonItemsData"
local currency="/Game/Gameplay/Inventory/Data/CurrencyItemsData.CurrencyItemsData"
local kinds={
    ammo={"AmmoDrop_C",common,"Ammo.Standard","AMMO",1000},
    gold={"GoldLootDrop_C",currency,"Currency.Gold","GOLD",100},
    token={"BoosterToken_LootDrop_C",currency,"Currency.BoosterToken","ARCANA TOKEN",10},
}
local function valid(o) return o and o:IsValid() end
local function same(a,b) return valid(a) and valid(b) and a:GetAddress()==b:GetAddress() end
local function handle(kind)
    local def=kinds[kind]
    local dt=def and StaticFindObject(def[2])
    if valid(dt) and dt:GetClass():GetFName():ToString()=="DataTable" then
        return {DataTable=dt,RowName=FName(def[3])}
    end
end
function Loot.name(kind)
    if kind=="manifest" then return "MANIFESTATION" end
    local def=kinds[kind]
    return def and def[4]
end
function Loot.describe(o)
    if not valid(o) or not o:HasAuthority() or o.bReplicates or o.bHidden or o.bLocked or o.bPicked or o.IsCursed
        or #o.ItemsToDrop~=1 then return end
    local cl=o:GetClass():GetFName():ToString()
    local count,category
    for kind,def in pairs(kinds) do
        if cl==def[1] then
            o.ItemsToDrop:ForEach(function(_,v)
                local item=v:get()
                local h=item.ItemDataHandle
                if valid(h.DataTable) and h.DataTable:GetFullName()=="DataTable "..def[2] and
                    h.RowName:ToString()==def[3] and (kind=="ammo" or (item.bScaledByRandomComponent and o.AddReason==3)) and
                    item.ItemCount>0 and item.ItemCount<=def[5] and item.ItemCount%1==0 then
                    count,category=item.ItemCount,kind
                end
            end)
            break
        end
    end
    return count,category
end
local function owner(pc)
    local b=valid(pc) and pc.Pawn
    local bag=valid(pc) and pc.ItemStorage
    local inv=valid(b) and b:GetInventoryComponent()
    if valid(inv) and same(b:GetController(),pc) and same(bag,inv:GetItemStorage()) and same(bag:GetOuter(),pc) then
        return bag
    end
end
local function stacks(bag,h)
    local count={}
    bag:HasItem(h,count,0)
    return count.OutItemCount or count[1]
end
local function add(bag,h,qty)
    -- The observed currencies are already scaled world drops. Mark them
    -- as such to prevent the inventory from applying another random roll.
    local items={}
    bag:AddItemToStorage({ItemDataHandle=h,ItemCount=qty,bShowNotification=true,bScaledByRandomComponent=true},3,items,0)
end
function Loot.grant(pc,item,log)
    local bag=owner(pc)
    local h=handle(item.kind)
    if not bag or not h or not pc.Pawn:HasAuthority() or pc.Pawn:IsLocallyControlled() then return end
    local before=stacks(bag,h)
    if not before or before<0 or before>999999 then return end
    -- Only credit the verified guest's active bag. No entitlement is
    -- acknowledged until the change is confirmed in that same bag.
    add(bag,h,item.count)
    local after=stacks(bag,h)
    if not after then return end
    local gain=after-before
    log("loot grant "..item.kind.." before="..before.." after="..after)
    if gain>=0 and gain<=item.count then return gain,before end
end
function Loot.receive(pc,kind,before,qty,log)
    local spec=kinds[kind]
    if not spec or kind=="ammo" or qty<1 or qty>spec[5] or before<0 or before>999999 then return end
    local bag=owner(pc)
    local h=handle(kind)
    if not bag or not h or not pc.Pawn:IsLocallyControlled() or pc.Pawn:HasAuthority() then return end
    local count=stacks(bag,h)
    if count==before then
        add(bag,h,qty)
        count=stacks(bag,h)
    end
    log("loot confirmed "..kind.." expected="..(before+qty).." current="..tostring(count))
    return count==before+qty
end
return Loot
