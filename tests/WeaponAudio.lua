-- The guest may first draw the second gun minutes after loading.
package.loaded.NativeEquipment=dofile("src/NativeEquipment.lua")
local Audio=dofile("src/NativeAudio.lua")
local function yes() return true end
local function no() return false end
local function object()
    local o={IsValid=yes}
    function o:GetAddress() return self end
    return o
end
local gs,b,pc,gi,dt=object(),object(),object(),object(),object()
pc.Pawn=b
b.HasAuthority,b.IsLocallyControlled,b.IsSoundDataLoaded=no,yes,yes
function b:GetController() return pc end
function b:GetWeapon() return b.current end
function pc:GetViewTarget() return b end
function pc:ClearAudioListenerOverride() self.reset=(self.reset or 0)+1 end
pc.ClearAudioListenerAttenuationOverride=yes
gi.IsLoadingScreenShown,gi.IsGameplayEnabled,gs.IsGamePaused=no,yes,no
function gs:GetGameInstance() return gi end
function FindAllOf() return {} end
function StaticFindObject() return dt end
local names={}
local function typeName() return "TestSoundData" end
function dt:FindRow(name)
    names[#names+1]=name
    local list={{SoundCueInstance=object()}}
    function list:ForEach(f) f(1,{get=function() return self[1] end}) end
    return {SoundData=list,Sounds={},GetFullName=typeName}
end
local function weapon(kind)
    local g=object()
    g.IsIdle,g.HasAuthority,g.IsSoundDataLoaded,g.MyPawn=yes,no,no,b
    -- Weapon descriptors can replicate before any usable cue exists.
    g.WeaponSoundData={SoundData={{}},Sounds={},GetFullName=typeName}
    function g:GetOwner() return b end
    function g:GetClass() return {GetFName=function() return {ToString=function() return "BP_"..(kind:find("_") and kind or "HandCannon_"..kind).."_C" end} end} end
    function g:OnSoundDataLoadedCallback()
        local list=self.WeaponSoundData.Sounds
        function list:ForEach(f) f(1,{get=function() return self[1] end}) end
        self.IsSoundDataLoaded=yes
    end
    return g
end
local check=Audio.new("guest",gs,function() end)
local a=weapon("Medium")
b.current=a
check(pc,1)
check(pc,3)
for i,kind in ipairs({"Light","Heavy","Shotgun_Medium","AutoRifle_Heavy"}) do
    b.current=weapon(kind)
    b.current.IsIdle=no
    check(pc,10*i)
    assert(#names==i)
    b.current.IsIdle=yes
    check(pc,10*i+2)
    assert(b.current:IsSoundDataLoaded() and names[i+1]==(kind:find("_") and kind:gsub("_",".") or "HandCannon."..kind))
end
local partial=weapon("Heavy")
partial.WeaponSoundData.Sounds[1]={}
b.current=partial
check(pc,72)
assert(#names==5 and not partial:IsSoundDataLoaded())
local foreign=weapon("Light")
foreign.MyPawn=object()
b.current=foreign
check(pc,76)
assert(#names==5)
b.current=a
check(pc,80)
assert(pc.reset==1 and #names==5 and names[1]=="HandCannon.Medium")
print("PASS descriptor-only and late draw audio, existing cues, foreign owner and one listener reset")
