-- Check the local purchase record using a simulated attribute set.
local Ranks=dofile("src/NativeRanks.lua")
local function object(o)
    function o:IsValid() return true end
    function o:GetAddress() return self end
    return o
end
local stats=object({FleshLevel=0,MindLevel=0,BloodLevel=0,WitcheryLevel=0,ArsenalLevel=0,FaithLevel=0,
    LevelPoints=0,AvailableLevelPoints=0,GnosisLevel=0,GnosisLevelUpCounter=0})
function stats:GetClass() return self end
function stats:GetFName() return self end
function stats:ToString() return "DimensionPlayerAttribSet" end
local system=object({SpawnedAttributes={}})
function system.SpawnedAttributes:ForEach(fn) fn(1,{get=function() return stats end}) end
local body=object({})
local pc=object({Pawn=body})
local m=object({level=1})
function m:GetOwner() return body end
function m:GetPlayerLevel() return self.level end
function m:HasAnyAttributeUpdates() return self.pending end
function m:GetAttributeIncreaseWitchfireCost(i,n) assert(n==1) return i==1 and 1200 or 1400 end
function body:IsLocallyControlled() return true end
function body:GetController() return pc end
function body:GetDimensionAbilitySystemComponent() return system end
function body:GetPlayerAttributeComponent() return m end
local before=Ranks.atHome(pc)
assert(Ranks.purchase(pc,before,1200)=="")
stats.MindLevel=1
stats.LevelPoints=1
stats.GnosisLevelUpCounter=1
m.level=2
assert(Ranks.purchase(pc,before,1199)=="")
assert(Ranks.purchase(pc,before,1200)=="R0,1,0,0,0,0,1200,0,1")
stats.WitcheryLevel=1
stats.LevelPoints=2
stats.GnosisLevelUpCounter=2
m.level=3
assert(Ranks.purchase(pc,before,2600)=="R0,1,0,1,0,0,2600,0,2")
m.pending=true
assert(Ranks.purchase(pc,before,2600)=="")
print("PASS exact one and two rank costs, unconfirmed changes, pending choices and unchanged player")
