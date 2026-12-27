using System;
using System.IO;
using System.Diagnostics;
using System.Threading;
using static System.IO.Path;
namespace WitchfireCoop;

// Two real launcher state machines with synthetic in-game status files.
// Run inside the no-game test build, with fresh starter copies only.
internal static class CampaignPair {
    internal static void Run(string root) {
        var party=NativeLink.LocalPair();
        using var host=party[0];
        using var guest=party[1];
        string[] role={"Host","Guest"};
        string[] token={Guid.NewGuid().ToString("N"),Guid.NewGuid().ToString("N")};
        var original=new string[2];
        var folder=new string[2];
        var visit=new Homecoming[2];
        var clock=Stopwatch.StartNew();
        void Require(bool value,string reason) {
            if(!value) throw new Exception("Campaign test failed: "+reason);
        }
        void Wait(Func<bool> done) {
            while(!done()) {
                Require(clock.ElapsedMilliseconds<18000,"timeout");
                Thread.Sleep(40);
            }
        }
        for(int i=0;i<2;i++) {
            string store=Combine(root,"work","party-"+token[i]);
            original[i]=Characters.Get(store,Village.Preset,true);
            folder[i]=Combine(root,"work","hub-"+token[i]);
            Directory.CreateDirectory(folder[i]);
            Guard.Snapshot(original[i],Combine(folder[i],"SaveGames"));
            visit[i]=new Homecoming(role[i],party[i],folder[i],token[i],original[i],200+i,201-i,hub:true);
        }
        Wait(()=>host.Peer.Phase==1 && guest.Peer.Phase==1);
        host.Publish(4,123,200,201); guest.Publish(4,123,201,200);
        Wait(()=>host.Peer.Phase==4 && guest.Peer.Phase==4);
        int serial=0,site=1;
        int[] yes={0,0},no={0,0};
        string Status(int i) {
            var f=Combine(folder[i],"exit.status");
            return File.Exists(f) ? File.ReadAllText(f).Split(' ')[1] : "";
        }
        void Tick() {
            serial++;
            for(int i=0;i<2;i++){
                var dir=folder[i];
                if(Status(i)=="Depart,"+site+"!")
                    File.WriteAllText(Combine(dir,"exit.lock"),token[i]+" "+site+"!");
                if(Status(i)=="Travelling,"+site+"!")
                    File.WriteAllText(Combine(dir,"exit.result"),token[i]+" home,"+site+",0,0,0,0,"+(i+1)+"!");
                File.WriteAllText(Combine(dir,"exit.sample"),token[i]+" "+serial+","+site+","+yes[i]+","+no[i]+"!");
                visit[i].Poll(clock.ElapsedMilliseconds);
            }
        }
        Wait(()=>{Tick();return serial>=10;});
        yes[1]++;
        Wait(()=>{Tick();return serial>=14;});
        yes[0]++;
        Wait(()=>{Tick();return Status(1)=="Offer,1!";});
        Require(!visit[1].Travelling,"early press counted");
        no[1]++;
        Wait(()=>{Tick();return Status(1)=="Idle,0!" && Status(0)=="Idle,0!";});
        site=2; yes[0]++;
        Wait(()=>{Tick();return Status(1)=="Offer,2!";});
        yes[1]++;
        Wait(()=>{Tick();return visit[0].Home && visit[1].Home;});
        Require(visit[0].Next==NativeLink.Transition.Coast && visit[1].Next==visit[0].Next,"route agreement");
        // Only the host rewrote its slot. Joining without spending anything
        // must preserve the guest revision while still reserving that writer.
        File.AppendAllText(Combine(folder[0],"SaveGames","Slot_0.json"),"\n");
        Require(visit[0].CharacterSlot==1 && visit[1].CharacterSlot==2,"independent selection");
        using var left=visit[0].Prepare();
        using var right=visit[1].Prepare();
        Wait(()=>visit[0].Verify(clock.ElapsedMilliseconds) & visit[1].Verify(clock.ElapsedMilliseconds));
        left.Verify(); right.Verify();
        for(int i=0;i<2;i++){
            visit[i].Select();
            var next=Characters.Get(GetDirectoryName(original[i]),null,false);
            Require((i==0 ? next!=original[i] : next==original[i]) && Characters.Id(next)==Characters.Id(original[i]),"same character");
            Require(CoopRevision.Wins(next)==0 && CoopRevision.Wins(next,true)==0,"no free extraction");
        }
        Console.WriteLine("PASS reciprocal home invite, decline, map change and save with two distinct original characters.");
    }
}
