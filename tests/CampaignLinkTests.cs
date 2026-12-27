using System;
using System.Collections.Concurrent;
using System.Diagnostics;
using System.IO;
using System.Threading;
using static WitchfireCoop.NativeLink;

namespace WitchfireCoop;

public static class CampaignLinkTests {
    sealed class Wire : IPartyLink {
        readonly ConcurrentQueue<byte[]> queue=new();
        public Wire Peer;
        public bool Ready {get;set;}=true;
        public bool Pause;
        public byte[] LastCue,LastResult,LastControl;
        public void Send(byte[] data) {
            if(data[18]==6) LastCue=data;
            if(data[18]==8) LastResult=data;
            if(data[18]==4) LastControl=data;
            if(!Pause) Peer.queue.Enqueue(data);
        }
        public byte[] Read() => queue.TryDequeue(out var data) ? data : null;
    }
    static void Check(bool ok,string why) {
        if(!ok) throw new Exception("Campaign link failure: "+why);
    }
    static void Wait(Func<bool> ok) {
        var watch=Stopwatch.StartNew();
        while(!ok()){
            Check(watch.ElapsedMilliseconds<5000,"timeout");
            Thread.Sleep(15);
        }
    }
    static void Start(NativeLink a,NativeLink b,int seed,int route=0) {
        Wait(()=>a.Peer.Phase==1 && b.Peer.Phase==1);
        Check(JoiningLoadout(a.Peer)==null,"uninitialized equipment");
        int second=seed%5;
        b.AnnounceLoadout(second);
        Wait(()=>JoiningLoadout(a.Peer)==second);
        Check(JoiningLoadout(new State(2,seed,second<<24,0))==second,"late equipment");
        try { b.AnnounceLoadout(0); throw new Exception("duplicate equipment"); }
        catch(InvalidOperationException) { }
        try { JoiningLoadout(new State(1,0,6)); throw new Exception("unknown equipment"); }
        catch(InvalidDataException) { }
        Check(b.Peer.Other==route,"host route does not match agreed world");
        Check(a.LatestCue==null && b.LatestCue==null && a.LatestPassage==null &&
            b.LatestPassage==null && !a.Agreed && !b.Agreed,"previous visit leaked");
        a.Publish(2,seed); b.Publish(2,seed,second<<24);
        Wait(()=>a.Peer.Phase==2 && b.Peer.Phase==2);
        a.Publish(3,seed); Wait(()=>b.Peer.Phase==3);
        b.Publish(4,seed,101,100); a.Publish(4,seed,100,101);
        Wait(()=>a.Peer.Phase==4 && b.Peer.Phase==4);
    }
    public static void Run(){
        var x=new Wire(); var y=new Wire();
        x.Peer=y; y.Peer=x;
        string session=Guid.NewGuid().ToString("N");
        var a=new NativeLink(x,true,session,17777);
        var b=new NativeLink(y,false,session,17777);
        try {
            bool refused=false;
            try {a.Regroup(Transition.Defeated);} catch(InvalidOperationException){refused=true;}
            Check(refused,"early wipe");
            Start(a,b,800);
            a.PublishCue("1,1,20,900,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0");
            a.Report(Guid.NewGuid(),1,Passage.Step.Offer);
            Wait(()=>b.LatestCue!=null && b.LatestPassage!=null);
            var stale=x.LastCue;
            var pulse=x.LastControl;
            int seed=800;
            foreach(var step in new[]{Transition.Outskirts,Transition.Extracted,Transition.Island,Transition.Defeated,Transition.Coast,Transition.Extracted}){
                x.Pause=true;
                a.Regroup(step); b.Regroup(step);
                Thread.Sleep(180);
                Check(!a.Agreed && !b.Agreed,"one-way outage accepted");
                x.Pause=false;
                Wait(()=>a.Agreed && b.Agreed);
                byte[] old=x.LastResult;
                a=a.ContinueParty();
                b=b.ContinueParty();
                x.Send(pulse); x.Send(old);
                Start(a,b,++seed,step==Transition.Outskirts ? 2 : step==Transition.Island ? 1 : 0);
                x.Send(stale); x.Send(old); x.Send(pulse);
                Thread.Sleep(130);
                Check(b.LatestCue==null && b.Peer.Seed==seed && b.Failure==null && !b.Agreed,"stale packet");
            }
            a.Regroup(Transition.Coast); b.Regroup(Transition.Island);
            Wait(()=>a.Failure!=null || b.Failure!=null);
            Check(!a.Agreed && !b.Agreed,"conflicting transition");
        } finally {a.Dispose(); b.Dispose();}
        Console.WriteLine("PASS one party through Outskirts, Island, wipe, home, Coast and return. Rejected stale packets, one-way loss and disagreement.");
    }
}
