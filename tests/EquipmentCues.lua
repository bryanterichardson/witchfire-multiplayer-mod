-- No game, files or sockets. Verify the exact private session format.
local Cues=dofile("src/NativeCues.lua")
local latest
local stub={}
function stub:read() return latest end
function stub:write(...) latest=table.concat({...}) return true end
function stub:close() return true end
local prior=io.open
io.open=function() return stub end
local key=string.rep("c",32)
local s,receive,send=Cues.new("",key,function() end)
s.weapon=3 s.accepted=2 s.pitch=8 s.yaw=100 s.shot=7 s.p5=2
send(1)
local r=receive(1.05)
assert(r and r.weapon==3 and r.accepted==2 and r.shot==7 and r.p5==2 and r.yaw==100 and r.pitch==8)
local old=latest
s.weapon=1 s.accepted=0
send(1.12)
assert(receive(1.13).weapon==1)
latest=old
assert(not receive(1.4))
s.weapon=4 send(1.5)
assert(not receive(1.51))
s.weapon=2 send(1.6)
latest="x"..latest:sub(2)
assert(not receive(1.61))
io.open=prior
print("PASS weapon cue round trip, ordering, expiry, unknown weapon and wrong visit")
