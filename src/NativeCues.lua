-- Transport only. Keep inputs and local effects out of the replicated
-- damage, travel and inventory paths. Each new visit gets a new folder.
local Cues={}
local function read(path,token)
    local f=io.open(path,"rb")
    if not f then return end
    local text=f:read(194)
    f:close()
    if not text or text:sub(1,33)~=token.." " then return end
    local seq,shot,yaw,pitch,portal,fall,patient,progress,held,release,story,collect,radar,map,p1,p2,p3,p4,p5,weapon,accepted,arcana=
        text:sub(34):match("^(%d+),(%d+),(%d+),(%d+),(%d+),(%d+),(%d+),(%d+),(%d+),(%d+),(%d+),(%d+),(%d+),(%d+),(%d+),(%d+),(%d+),(%d+),(%d+),([0-5]),([0-5]),(%d+)!$")
    if not seq or tonumber(arcana)>0x0fffffff then return end
    return {seq=tonumber(seq),shot=tonumber(shot),yaw=tonumber(yaw)/10,pitch=tonumber(pitch)/10-90,
        portal=tonumber(portal),fall=tonumber(fall),patient=tonumber(patient),progress=tonumber(progress),
        held=held=="1",release=tonumber(release),story=tonumber(story),collect=tonumber(collect),
        radar=tonumber(radar),map=tonumber(map),p1=tonumber(p1),p2=tonumber(p2),p3=tonumber(p3),p4=tonumber(p4),p5=tonumber(p5),
        weapon=tonumber(weapon),accepted=tonumber(accepted),arcana=tonumber(arcana)}
end
function Cues.new(dir,token,log)
    local seq,latest,at,prior,untilTime=0,nil,nil,nil,0
    local outgoing={shot=0,yaw=0,pitch=0,portal=0,fall=0,patient=0,progress=0,held=false,release=0,story=0,collect=0,
        radar=0,map=0,p1=0,p2=0,p3=0,p4=0,p5=0,weapon=0,accepted=0,arcana=0}
    local function poll(now)
        local other=read(dir.."peer.cue",token)
        if other and (not latest or other.seq>latest.seq) then
            if not latest then log("teammate cues ready") end
            latest,at=other,now
        end
        if latest and now>=at and now-at<0.25 then return latest end
    end
    local function send(now)
        local s=outgoing
        local values=table.concat({s.shot,math.floor(s.yaw*10+0.5)%3600,
            math.max(0,math.min(1800,math.floor((s.pitch+90)*10+0.5))),s.portal,
            s.fall,s.patient,s.progress,s.held and 1 or 0,s.release,s.story,s.collect,
            s.radar,s.map,s.p1,s.p2,s.p3,s.p4,s.p5,s.weapon,s.accepted,s.arcana},",")
        if values==prior and now<untilTime then return end
        local file=io.open(dir.."owner.cue","wb")
        if not file then return end
        seq=seq+1
        local saved=file:write(token," ",seq,",",values,"!")
        if file:close() and saved then
            prior=values
            untilTime=now+((s.held or s.patient~=0) and 0.05 or 0.12)
        end
    end
    return outgoing,poll,send
end
return Cues
