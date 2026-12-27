-- No Unreal objects. Check lost packets, reordering and double spends.
local a=dofile("src/NativeArcana.lua")
local receipt={used={},confirmed=0}
local calls={}
local function accept(packed,paid)
    a.accept(receipt,packed,paid,function(id,row)
        calls[#calls+1]=id..":"..row
        return true
    end)
end
for _,bad in ipairs({0,1.25,-1,"1",0x10000001,4,14}) do accept(bad,7) end
accept(1,0)
assert(#calls==0)
accept(0x21f,1)
assert(#calls==0 and receipt[1]==15 and receipt.confirmed==0)
accept(0x211,2)
accept(0x222,2)
accept(0x210,3)
assert(table.concat(calls,",")=="1:2,2:3" and receipt.confirmed==0x210)
accept(0x123f000,7)
assert(#calls==2 and receipt[4]==15)
local second={used={},confirmed=0}
a.accept(second,0xf,1,error)
a.accept(second,0x1,1,error)
local ok=pcall(a.accept,second,0x1000000,7,error)
assert(not ok)
a.accept(second,0x1000000,7,error)
assert(second[7]==1 and second.confirmed==0)
print("PASS confirmed paid rows only, bounded choices, retry and replay protection")
