local Equipment=dofile("src/NativeEquipment.lua")
local function yes() return true end
local function no() return false end
local function object()
    local o={IsValid=yes}
    function o:GetAddress() return self end
    return o
end
local pc,b,g,gi,gs=object(),object(),object(),object(),object()
local short="Medium"
local range=1000
function b:GetController() return pc end
pc.Pawn,pc.AcknowledgedPawn,b.HasAuthority=b,b,no
pc.IsMoveInputIgnored,pc.IsLookInputIgnored=no,no
function pc:SetInputEnabled(on) self.enabled=on self.calls=(self.calls or 0)+1 end
function b:GetHealth() return 80 end
function b:GetWeapon() return g end
g.MyPawn,g.IsIdle=b,yes
function g:GetOwner() return b end
function g:GetClass() return {GetFName=function() return {ToString=function() return "BP_HandCannon_"..short.."_C" end} end} end
function g:GetMaxRange() return range end
function g:GetActualTimeBetweenShots() return 0.2 end
gi.IsGlobalInputEnabled,gi.IsGameplayEnabled,gi.IsLoadingScreenShown,gs.IsGamePaused=yes,yes,no,no
function gs:GetGameInstance() return gi end
local status=Equipment.status("guest",function(n) return n=="secondary1" end,function() end,gs)
local function tick(t,ack)
    status(pc,nil,{},ack and {accepted=ack,patient=0} or nil,t)
end
tick(1,1)
assert(not pc.calls)
short="Light"
tick(2,1)
assert(pc.enabled==false and pc.calls==1)
range=0
tick(2.5,2)
assert(pc.enabled==false)
range=1000
pc.bShowMouseCursor=true
tick(2.7,2)
assert(pc.enabled==false)
pc.bShowMouseCursor=false
tick(3,2)
assert(pc.enabled and pc.calls==2)
short="Medium"
tick(4)
tick(6.0,2)
tick(43)
tick(44,2)
assert(pc.calls==3 and pc.enabled==false)
tick(44.1,1)
assert(pc.enabled and pc.calls==4)
print("PASS stale choice, late acknowledgement, missing range, menus and return to primary")
