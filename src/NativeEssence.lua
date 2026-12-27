-- Optional host rule. A death pickup and the matching native balance
-- increase are both required. The client receives a cumulative amount
-- so a repeated or older receipt cannot award the same currency twice.
local Essence={}
local function valid(o) return o and o:IsValid() end
function Essence.new(role,log)
    local server=role=="host"
    local wallet=require("NativeExit").fire
    local selfId,otherId,baseline,last,expected,stopped
    local total,received=0,0
    local seen,pending={},{}
    local frame=0
    local function seat(pc,localPlayer)
        if not valid(pc) or not valid(pc.Pawn) or not valid(pc.PlayerState)
            or pc.Pawn:IsLocallyControlled()~=localPlayer or pc.Pawn:HasAuthority()~=server then return end
        local amount=wallet(pc)
        if amount then
            return {controller=pc:GetAddress(),id=pc.PlayerState.PlayerId,body=pc.Pawn:GetAddress(),
                bag=pc.ItemStorage:GetAddress()},amount
        end
    end
    local function verify(a,b)
        return a and b and a.id==b.id and a.body==b.body and a.controller==b.controller and a.bag==b.bag
    end
    local function add(pc,before,amount)
        assert(amount>0 and amount%1==0 and before+amount<=99999999 and wallet(pc)==before,"unexpected balance")
        local t=StaticFindObject("/Game/Gameplay/Inventory/Data/CurrencyItemsData.CurrencyItemsData")
        local item={DataTable=t,RowName=FName("Currency.Witchfire.Volatile")}
        pc.ItemStorage:AddItemToStorage({ItemDataHandle=item,ItemCount=amount,
            bScaledByRandomComponent=true,bShowNotification=true},3,{},0)
        assert(wallet(pc)==before+amount,"unverified credit")
    end
    if not server then
        RegisterHook("/Script/Engine.PlayerController:ClientMessage",function(ctx,message,tag)
            if stopped or not selfId then return end
            local ok,err=pcall(function()
                if tag:get():ToString()~="WitchfirePartyEssence" or ctx:get():GetAddress()~=selfId.controller then return end
                local value=message:get()
                local raw=type(value)=="string" and value or value:ToString()
                local n=#raw<22 and tonumber(raw:match("^WF (%d+)$"))
                if n and n>received and n<=99999999 then received=n log("essence received "..n) end
            end)
            if not ok then stopped=true log("essence error "..tostring(err)) end
        end)
    end
    local function observe(e)
        if not e.bOnDeathEssence or e.bDelayed or e.ItemsToGrant:GetArrayNum()~=1 then return end
        local src,target=e.SourceActor,e.TargetPlayer
        if not valid(src) or not src:HasAuthority() or not src.bReplicates or
            not src:IsA("/Script/Astro2.DimensionCharacter") or src:IsA("/Script/Astro2.DimensionPlayerCharacter")
            or src:GetHealth()>0 or not valid(target) then return end
        local key=src:GetFullName()
        if seen[key] then return end
        local to=target:GetAddress()
        if to~=selfId.body and to~=otherId.body then return end
        local n
        e.ItemsToGrant:ForEach(function(_,slot) n=slot:get().ItemCount end)
        if not n or n<1 or n>10000 or n%1~=0 or e.ItemAddReason~=2 then return end
        local record=pending[key]
        if not record then
            record={amount=n,to=to,first=frame}
            pending[key]=record
        end
        if n~=record.amount or to~=record.to then pending[key]=nil seen[key]=true return end
        if e.bTriggered and not record.trigger then
            record.trigger=frame
            log("essence collected "..n)
        end
    end
    local function update(pc,other)
        if stopped then return end
        frame=frame+1
        local me,own=seat(pc,true)
        if not me then return end
        if not server then
            if not selfId then selfId,baseline=me,own end
            assert(verify(me,selfId),"owner changed")
            if received<=total then
                -- A personal pickup can change the starting point for the next grant.
                baseline=own-total
                return
            end
            if own==baseline+total then add(pc,own,received-total)
            elseif own~=baseline+received then error("guest balance changed") end
            total=received
            log("essence guest total="..total.." balance="..wallet(pc))
            return
        end
        local remote=other:GetController()
        local partner,balance=seat(remote,false)
        if not partner then return end
        if not selfId then
            assert(me.bag~=partner.bag and me.id~=partner.id,"shared owner")
            selfId,otherId,last,expected=me,partner,own,balance
        end
        assert(verify(me,selfId) and verify(partner,otherId),"pair changed")
        if balance~=expected then
            -- Do not grant on top of an unrelated or native credit.
            expected,last=balance,own
            for key in pairs(pending) do seen[key]=true end
            pending={}
            return
        end
        local all=FindAllOf("DimensionItemDropManager") or {}
        if #all~=1 or not valid(all[1]) then last=own return end
        all[1].ActiveWitchfireEssences:ForEach(function(_,v) observe(v:get()) end)
        local amount=0
        for key,d in pairs(pending) do
            if frame-d.first>80 or (d.trigger and frame-d.trigger>3) then
                pending[key]=nil seen[key]=true
            elseif d.trigger then amount=amount+d.amount end
        end
        if own>last and own-last==amount and balance==expected then
            for key,d in pairs(pending) do
                if d.trigger then pending[key]=nil seen[key]=true end
            end
            add(remote,balance,amount)
            total=total+amount
            expected=expected+amount
            remote:ClientMessage("WF "..total,FName("WitchfirePartyEssence"),0.0)
            log("essence host total="..total.." remote="..expected)
        end
        last=own
    end
    return function(pc,other)
        if not pc then stopped=true return end
        local ok,err=pcall(update,pc,other)
        if not ok then stopped=true log("essence error "..tostring(err)) end
    end
end
return Essence
