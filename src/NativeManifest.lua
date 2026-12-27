-- Normal red manifestations use one WitchTotem. The actor can replicate
-- its effects, but the guest receives neither items nor a working pickup.
-- A claim is tied to the live server actor. Only the host spends it.
local Manifest={}
local path="/Game/Gameplay/Inventory/Data/CurrencyItemsData.CurrencyItemsData"
local row="Currency.WitchTotem"
local function valid(o) return o and o:IsValid() end
local function same(a,b) return valid(a) and valid(b) and a:GetAddress()==b:GetAddress() end
local function normal(h)
    return valid(h.DataTable) and h.DataTable:GetFullName()=="DataTable "..path and h.RowName:ToString()==row
end
local function matching(o)
    if not valid(o) or not o:HasAuthority() or o.bLocked or o.bPicked or o.bHidden or o.IsCursed
        or o.AddReason~=3 or #o.ItemsToDrop~=1 or o:GetRemainingTimeToLive()<=0 then return false end
    local ok=false
    o.ItemsToDrop:ForEach(function(_,v)
        local item=v:get()
        ok=item.ItemCount==1 and item.bScaledByRandomComponent and normal(item.ItemDataHandle)
    end)
    return ok
end
local function manager(pc)
    local list=FindAllOf("DimensionBoosterManager") or {}
    local m=list[1]
    if #list==1 and valid(m) and m:GetClass():GetFName():ToString()=="BP_BoosterManager_C"
        and same(m.CachedPlayer,pc.Pawn) and same(m.PlayerController,pc)
        and same(pc.Pawn:GetController(),pc) and pc.Pawn:IsLocallyControlled() and normal(m.AddRowItemDataHandle) then
        return m
    end
end
local function distance(a,b)
    return (a.X-b.X)^2+(a.Y-b.Y)^2+(a.Z-b.Z)^2
end
local function onMap(o)
    if valid(o) and o:GetClass():GetFName():ToString()=="SkullDrop_C" then
        local key=o:GetFullName()
        if key:find((" /Game/Maps/"..(require("NativeRoutes").level or "Village").."/"),1,true) then return key end
    end
end

-- The slot name is internal and can differ from the translated tab.
local function screen(pc)
    local w=pc:GetHUD().MenuMasterWidget
    if not valid(w) or not same(w:GetOwningPlayer(),pc) then return end
    local sel=w.SubscreenSelector
    local arc=w.BoosterPickerScreenWidget
    if not valid(arc) or not same(arc.MenuMasterScreen,w) or not same(arc:GetOwningPlayer(),pc)
        or not valid(sel) or #sel.Labels~=#sel.Subscreens then return end
    local slot,label
    sel.Subscreens:ForEach(function(i,v)
        if same(v:get(),arc) then slot=i end
    end)
    sel.Labels:ForEach(function(i,v)
        if slot==i then
            local name=v:get()
            label=type(name)=="string" and name or name:ToString()
        end
    end)
    if label and #label>0 then return label,arc end
end

local function credit(pc,m,log)
    local inv=pc.Pawn:GetInventoryComponent()
    local bag=pc.ItemStorage
    if pc.Pawn:HasAuthority() or not valid(inv) or not same(bag,inv:GetItemStorage()) or not same(bag:GetOuter(),pc) then return end
    local before=m:GetAddRowItemCount()
    local handle={DataTable=m.AddRowItemDataHandle.DataTable,RowName=FName(row)}
    bag:AddItemToStorage({ItemDataHandle=handle,ItemCount=1,bScaledByRandomComponent=true,bShowNotification=true},3,{},0)
    local after=m:GetAddRowItemCount()
    log("manifest guest before="..before.." after="..after)
    return after==before+1
end
-- Each game has a single local Arcana screen. Let the player choose when
-- to open it. Do not steal controls from a rescue, a menu or a fight.
function Manifest.new(role,gs,log)
    local hint=require("Prompt").new(log,true)
    local key={KeyName=FName("F6")}
    local issued,delivered,untilTime,nextCheck,held=0,0,0,0,false
    local owner,picker
    local paid=0
    local function receive(ctx,text,kind)
        if not owner or kind:get():ToString()~="VillageArcana" or ctx:get():GetAddress()~=owner then return end
        local v=text:get()
        local line=type(v)=="string" and v or v:ToString()
        local count=tonumber(line:match("^earned (%d%d?%d?)$"))
        if count and count>issued and count<=128 then issued=count end
    end
    if role=="guest" then
        RegisterHook("/Script/Engine.PlayerController:ClientMessage",function(...)
            local ok,err=pcall(receive,...)
            if not ok then log("manifest notice issue "..tostring(err)) end
        end)
        -- The client adds a valid row but leaves its totem in the bag,
        -- then repeatedly buys rows until all seven slots are filled. Charge
        -- one only after a new normal row and an unchanged nonzero balance.
        local pending
        local function before(ctx)
            pending=nil
            if delivered==0 then return end
            local m=ctx:get()
            local pc=m.PlayerController
            if valid(pc) and owner==pc:GetAddress() and valid(pc.Pawn) and not pc.Pawn:HasAuthority()
                and same(pc.Pawn,m.CachedPlayer) and same(m,manager(pc)) and m:GetAddRowItemCount()>0 then
                pending={manager=m:GetAddress(),rows=m:GetBoosterPickerSetsCount(),stock=m:GetAddRowItemCount()}
            end
        end
        local function after(ctx)
            local prev=pending
            pending=nil
            if not prev then return end
            local m=ctx:get()
            local pc=m.PlayerController
            local current=m:GetBoosterPickerSetsCount()
            if m:GetAddress()~=prev.manager or current~=prev.rows+1 or current>delivered
                or not valid(pc) or pc:GetAddress()~=owner or not same(m.CachedPlayer,pc.Pawn) then return end
            local bag=pc.ItemStorage
            if m:GetAddRowItemCount()==prev.stock and same(bag:GetOuter(),pc)
                and same(pc.Pawn:GetInventoryComponent():GetItemStorage(),bag) then
                bag:RemoveItemFromStorage({DataTable=m.AddRowItemDataHandle.DataTable,RowName=FName(row)},1,3,0)
            end
            if m:GetAddRowItemCount()==prev.stock-1 and current==paid+1 then picker,paid=m,current end
            log("manifest row "..current.." stock="..m:GetAddRowItemCount())
        end
        local function protect(fn)
            return function(ctx)
                local ok,err=pcall(fn,ctx)
                if not ok then pending=nil log("manifest row issue "..tostring(err)) end
            end
        end
        RegisterHook("/Script/Astro2.DimensionBoosterManager:AddBoosterPickerSet",protect(before),protect(after))
    end
    local sync=require("NativeArcana").new(role,log)
    local function update(pc,state,now,peer,out,packet)
        owner=pc:GetAddress()
        if sync and issued>0 and packet then
            local ok,err=pcall(sync,pc,peer,out,packet,role=="guest" and paid or issued,now,picker)
            if not ok then sync=nil log("arcana sync error "..tostring(err)) end
        end
        local press=pc:IsInputKeyDown(key)
        local rising=press and not held
        held=press
        if now>=nextCheck then
            nextCheck=now+0.35
            if role=="guest" then
                for _,o in ipairs(FindAllOf("SkullDrop_C") or {}) do
                    if onMap(o) and not o:HasAuthority() and o:GetActorEnableCollision() then
                        o:SetActorEnableCollision(false)
                        log("manifest replicated fx="..tostring(valid(o.ItemParticleSystem)))
                    end
                end
            end
        end
        local free=state and state.patient==0 and state.progress==0 and not gs:IsGamePaused(pc)
            and not pc.bShowMouseCursor and not pc:IsMoveInputIgnored() and not pc:IsLookInputIgnored() and pc.Pawn:GetHealth()>0
        if (rising or delivered<issued) and free then
            local m=manager(pc)
            if m then
                if delivered<issued then
                    delivered=delivered+1
                    if role=="host" or credit(pc,m,log) then
                        untilTime=now+8
                    else log("manifest credit failed "..delivered) end
                end
                if rising and issued>0 and (m:GetAddRowItemCount()>0 and m:CanRequestBoosterPickerSet()
                    or m:GetBoosterPickerRowCountWithActiveBoosters()<m:GetBoosterPickerSetsCount()) then
                    local label,w=screen(pc)
                    if label and not w.ScreenVisibile then
                        log("manifest open "..label.." available="..m:GetAddRowItemCount())
                        untilTime=0
                        pc:OpenMenuSubscreen(label,true,false)
                    end
                end
            end
        end
        local text=free and now<untilTime and "F6    /    CHOOSE ARCANA" or nil
        if hint:update(text) and text and valid(hint.text) then
            hint.text.Slot:SetAnchors({Minimum={X=0.5,Y=0.66},Maximum={X=0.5,Y=0.66}})
        end
    end
    local function award(c,id,who)
        if issued>=128 then return end
        issued=issued+1
        c:ClientMessage("earned "..issued,FName("VillageArcana"),0.1)
        log("manifest confirmed "..id.." collector="..who.." total="..issued)
    end
    local inventory
    local function balance(m)
        return m:GetAddRowItemCount()+m:GetBoosterPickerSetsCount()
    end
    local function observe(pc,c,copies,now)
        -- In the normal host interaction the game may consume the totem
        -- immediately for a picker. Count both unused items and spent rows.
        local missing,active={},false
        for id,item in pairs(copies) do
            if item.kind=="manifest" then
                if item.live~=now then
                    copies[id]=nil
                    missing[#missing+1]=id
                else active=true end
            end
        end
        if active or #missing>0 then
            local m=manager(pc)
            local total=m and balance(m)
            if total and inventory and total>inventory then
                for i=1,math.min(#missing,total-inventory) do award(c,missing[i],"host") end
            end
            inventory=total
        else inventory=nil end
    end
    local function take(pc,b,item,id)
        -- Re-resolve a requested actor by its server identity. Never use a
        -- retained UObject or a position, amount or item type from the peer.
        local m=manager(pc)
        if not m or not m:CanRequestBoosterPickerSet() or pc.bShowMouseCursor or gs:IsGamePaused(pc)
            or pc.Pawn:GetHealth()<=0 or b:GetHealth()<=0 then return end
        for _,o in ipairs(FindAllOf("SkullDrop_C") or {}) do
            if onMap(o)==item.key and o.bReplicates and matching(o)
                and distance(o:K2_GetActorLocation(),b:K2_GetActorLocation())<=215^2 then
                local before=balance(m)
                if o:PickupDrop(pc.Pawn,{}) and balance(m)==before+1 then
                    inventory=(inventory or before)+1
                    award(b:GetController(),id,"guest")
                    return true
                end
                log("manifest refused "..id)
                return
            end
        end
    end
    return {update=update,observe=observe,take=take}
end
function Manifest.track(o)
    local key=onMap(o)
    if key and matching(o) then
        if not o.bReplicates then
            o.bAlwaysRelevant=true
            o:SetReplicates(true)
            o:SetReplicateMovement(true)
            o:ForceNetUpdate()
        end
        if o.bReplicates then return 1,"manifest" end
    end
end
return Manifest
