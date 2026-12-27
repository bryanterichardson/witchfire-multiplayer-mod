using System;
using static WitchfireCoop.NativeLink.Passage;
using static WitchfireCoop.VillageExit;

namespace WitchfireCoop;

// State for one verified pair. Only fresh local samples can publish a new
// reply. A repeated network frame cannot prove two seconds of agreement.
internal sealed class ExitBallot {
    internal readonly record struct Sample(int Serial,int Site,int Accept,int Cancel);
    internal readonly record struct Status(Guid Key,int Site,Step State);
    readonly bool host;
    readonly int guest;
    readonly VillageExit vote;
    int seen,accepted,declined,otherSerial;
    long heard=-1,at=-1,offered;
    internal Status Current { get; private set; }
    internal bool Taken { get; private set; }
    internal ExitBallot(bool host,int own,int peer) {
        this.host=host;
        guest=host?peer:own;
        vote=new VillageExit(host?own:peer,guest);
    }
    internal static bool Read(string line,string token,out Sample sample) {
        sample=default;
        if(line==null || line.Length>90 || !line.StartsWith(token+" ",StringComparison.Ordinal) ||
           !line.EndsWith('!')) return false;
        var parts=line[(token.Length+1)..^1].Split(',');
        if(parts.Length!=4) return false;
        Span<int> value=stackalloc int[4];
        for(int i=0;i<value.Length;i++){
            if(!int.TryParse(parts[i],System.Globalization.NumberStyles.None,
                System.Globalization.CultureInfo.InvariantCulture,out value[i])) return false;
        }
        var s=new Sample(value[0],value[1],value[2],value[3]);
        if(s.Serial<=0 || s.Site>=1048576 || (s.Site & (s.Site-1))!=0 ||
           s.Accept>s.Serial || s.Cancel>s.Serial) return false;
        sample=s;
        return true;
    }
    internal bool Tick(long now,Sample local,NativeLink.Passage remote,bool connected) {
        if(Taken || local.Serial<=seen) return false;
        bool yes=seen>0 && local.Accept>accepted;
        bool no=seen>0 && local.Cancel>declined;
        bool fresh=at<0 || (now>=at && now-at<=500);
        at=now; seen=local.Serial; accepted=local.Accept; declined=local.Cancel;
        bool changed=remote!=null && remote.Serial>otherSerial;
        if(changed){otherSerial=remote.Serial;heard=now;}
        connected &= fresh && heard>=0 && now>=heard && now-heard<=500;
        int site=local.Site;
        if(host) {
            // The game emits a single site bit only after checking both
            // live bodies, the volume, safety, enemies and portal phase.
            var world=new World(site,site,site!=0,site!=0,site!=0,site!=0,false);
            if(Current.State==Step.Idle){
                if(!no && yes && vote.Propose(now,world,connected)){
                    Current=new(vote.Ballot,site,Step.Offer);
                }
                return true;
            }
            Reply decision=!changed ? Reply.None : remote.Action switch {
                Step.Yes=>Reply.Yes,Step.Confirm=>Reply.Confirm,Step.Decline=>Reply.No,_=>Reply.None
            };
            var answer=decision==Reply.None ? default :
                new Answer(remote.Ballot,guest,remote.Serial,remote.Site,decision);
            var result=vote.Tick(now,world,connected,no,answer);
            if(result==Result.Ready && vote.TakeReady(now,world,connected,Current.Key)){
                Taken=true;
                Current=Current with {State=Step.Depart};
            } else if(result==Result.Checking) Current=Current with {State=Step.Checking};
            else if(result!=Result.Voting) Current=default;
            return true;
        }
        // A press made before seeing the host's proposal is never consent.
        if(remote==null || remote.Action==Step.Idle){Current=default;return true;}
        if(Current.Key!=remote.Ballot){
            if(remote.Action!=Step.Offer || !connected || site==0 || remote.Site!=site){Current=default;return true;}
            offered=now;
            Current=new(remote.Ballot,site,Step.Offer);
            return true;
        }
        if(!connected || no || site!=Current.Site || remote.Site!=site || now-offered>=25000)
            Current=Current with {State=Step.Decline};
        else if(Current.State==Step.Offer && remote.Action==Step.Offer && yes)
            Current=Current with {State=Step.Yes};
        else if(Current.State==Step.Yes && remote.Action==Step.Checking)
            Current=Current with {State=Step.Confirm};
        else if(Current.State==Step.Confirm && remote.Action==Step.Depart){
            Taken=true;
            Current=Current with {State=Step.Travelling};
        }
        return true;
    }

    // Offer on a guest is a private prompt until the player replies.
    internal Step Outgoing => !host && Current.State==Step.Offer ? Step.Idle : Current.State;
}
