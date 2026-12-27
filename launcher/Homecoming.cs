using System;
using System.IO;
using System.Text.RegularExpressions;
using static System.IO.Path;
using static WitchfireCoop.NativeLink.Passage;

namespace WitchfireCoop;

// One local character. Control messages contain no user IDs, save data
// or paths. The host and guest must observe the same guest earnings.
internal sealed class Homecoming {
    readonly bool host,island,hub,outskirts;
    bool prepared,chart;
    Ranks? purchase;
    int cost,gnosis,progress;
    internal int CharacterSlot { get; private set; }
    internal NativeLink.Transition Next => !hub ? NativeLink.Transition.Extracted : ballot.Current.Site switch {
        1 => NativeLink.Transition.Island, 2 => NativeLink.Transition.Coast, 4 => NativeLink.Transition.Outskirts,
        _ => throw new IOException("Unsupported destination.")
    };
    readonly NativeLink link;
    readonly ExitBallot ballot;
    readonly string saved,token,personal;
    readonly int guestChoice;
    readonly CoopRevision revision;
    string shown;
    long departAt=-1,doneAt=-1;
    int wins,amount,guestGold,opening,fire,openingFire,guestFire;
    internal bool Travelling => departAt>=0;
    internal bool Released {get; private set;}
    internal bool Home => hub || outskirts ? prepared : wins>0;
    internal bool Approved => doneAt>=0;
    internal Homecoming(string role,NativeLink link,string saved,string token,string character,int own,int peer,bool island=false,bool hub=false,bool outskirts=false,int guestChoice=0) {
        this.guestChoice=guestChoice;
        personal=character;
        this.outskirts=outskirts;
        this.hub=hub;
        this.island=island;
        host=role=="Host";
        this.link=link; this.saved=saved; this.token=token;
        ballot=new ExitBallot(host,own,peer);
        revision=new CoopRevision(GetDirectoryName(character),Guid.ParseExact(token,"N"));
    }
    string Read(string name) {
        string path=Combine(saved,name);
        Guard.Direct(path);
        if(!File.Exists(path)) return null;
        try {
            using var f=new FileStream(path,FileMode.Open,FileAccess.Read,FileShare.ReadWrite);
            if(f.Length<34 || f.Length>(name=="research.result" ? 2048 : 128)) return null;
            Span<byte> b=stackalloc byte[(int)f.Length];
            f.ReadExactly(b);
            return System.Text.Encoding.ASCII.GetString(b);
        } catch(IOException e) when(e is EndOfStreamException || (e.HResult&65535)==32){return null;}
    }
    void Show(Step step,int site) {
        string value=token+" "+step+","+site+"!";
        if(value==shown) return;
        string path=Combine(saved,"exit.status");
        Guard.Direct(path);
        try{File.WriteAllText(path,value);shown=value;}
        catch(IOException e) when((e.HResult&65535)==32){}
    }
    void Signal(Step step,int amount=0,int essence=0) {
        var s=ballot.Current;
        if(step==Step.Idle) link.Report(Guid.Empty,0,step);
        else link.Report(s.Key,s.Site,step,amount,essence);
    }
    internal void Poll(long now) {
        if(!Travelling){
            if(!ExitBallot.Read(Read("exit.sample"),token,out var local) ||
                !ballot.Tick(now,local,link.LatestPassage,link.Silence<500)) return;
            if(!ballot.Taken){
                Show(ballot.Current.State,ballot.Current.Site);
                Signal(ballot.Outgoing);
                return;
            }
            departAt=now;
            if(host) Signal(Step.Depart);
        }
        if(!Released){
            // Keep the game and cues live until each game thread itself
            // has checked the committed site. A transport ack is insufficient.
            int site=ballot.Current.Site;
            Show(Step.Depart,site);
            if(now-departAt>4000) throw new IOException("Portal confirmation expired. Previous character retained.");
            if(Read("exit.lock")!=token+" "+site+"!") return;
            var other=link.LatestPassage;
            if(!host) Signal(Step.Travelling);
            if(other==null || other.Ballot!=ballot.Current.Key || other.Site!=site ||
                other.Action!=Step.Travelling || link.Silence>=500) return;
            if(host) Signal(Step.Travelling);
            link.EndGameTraffic();
            Released=true;
            if(hub) Console.WriteLine("Portal confirmed. Preparing both characters.");
            else Console.WriteLine("Both players agreed. Returning to your own Base.");
        }
        Show(Step.Travelling,ballot.Current.Site);
        if(now-departAt>90000) throw new IOException("Return timed out. Previous character retained.");
        if(Home) return;
        var result=Read("exit.result");
        if(result==null || !result.StartsWith(token+" ",StringComparison.Ordinal)) return;
        if(hub) {
            var home=Regex.Match(result[33..],@"\Ahome,([124]),([0-9]{1,8}),([0-9]{1,8}),([0-9]{1,8}),([0-9]{1,8}),([123])(T?)(?:R([0-9]{1,3}),([0-9]{1,3}),([0-9]{1,3}),([0-9]{1,3}),([0-9]{1,3}),([0-9]{1,3}),([1-9][0-9]{0,7}),([0-9]{1,3}),([0-9]{1,3}))?!\z");
            if(!home.Success) return;
            if(int.Parse(home.Groups[1].Value)!=ballot.Current.Site) throw new IOException("Destination changed.");
            opening=int.Parse(home.Groups[2].Value);
            openingFire=int.Parse(home.Groups[3].Value);
            amount=int.Parse(home.Groups[4].Value);
            fire=int.Parse(home.Groups[5].Value);
            if(amount>opening || fire>openingFire) throw new IOException("Unexpected funds at home.");
            CharacterSlot=int.Parse(home.Groups[6].Value);
            chart=home.Groups[7].Value=="T";
            if(home.Groups[8].Success) {
                int Rank(int i) => int.Parse(home.Groups[i].Value);
                purchase=new Ranks(Rank(8),Rank(9),Rank(10),Rank(11),Rank(12),Rank(13));
                cost=Rank(14); gnosis=Rank(15); progress=Rank(16);
            }
            prepared=true;
            return;
        }
        string receipt=result[33..];
        if(outskirts) {
            if(!receipt.StartsWith("passage,1,",StringComparison.Ordinal)) throw new IOException("Missing Outskirts passage receipt.");
            receipt=receipt["passage,".Length..];
        }
        var match=Regex.Match(receipt,@"\A([0-9]{1,7}),([0-9]{1,8}),([0-9]{1,8}),([0-9]{1,9}),([0-9]{1,8}),([0-9]{1,8}),([0-9]{1,8}),([0-9]{1,8}),([0-9]{1,8})!\z");
        if(!match.Success) return;
        if(int.Parse(match.Groups[1].Value)!=ballot.Current.Site || match.Groups[2].Value!=match.Groups[5].Value)
            throw new IOException("Unexpected exit receipt. Original character retained.");
        wins=int.Parse(match.Groups[4].Value);
        amount=int.Parse(match.Groups[2].Value);
        opening=int.Parse(match.Groups[6].Value);
        guestGold=host ? int.Parse(match.Groups[3].Value) : amount-opening;
        fire=int.Parse(match.Groups[7].Value);
        openingFire=int.Parse(match.Groups[8].Value);
        guestFire=host ? int.Parse(match.Groups[9].Value) : fire-openingFire;
        if(outskirts) prepared=true;
        if(!Home) throw new IOException("No extraction recorded.");
    }
    CoopRevision.Selection selection;
    internal CoopRevision.Selection Prepare() {
        if(!Home) throw new InvalidOperationException("No completed return.");
        var returned=revision.ConfirmEquipment(Combine(saved,"SaveGames"),host,hub,Read("gear.result"),
            host && hub ? Read("home-weapon.result") : null,guestChoice);
        if(!hub) returned=Characters.CarryResearch(personal,returned,token,Read("research.result"));
        if(host) Characters.VerifyPersonalGear(personal,returned,guestChoice);
        if(hub) {
            if(!Characters.ReadyForParty(returned)) throw new IOException("Keep the starting hand cannon in slot one. Slot two supports a common Light or Heavy hand cannon, Medium Shotgun or Heavy Auto Rifle. Leave the demonic slot empty.");
            if(purchase.HasValue) returned=revision.Purchased(returned,purchase.Value,openingFire,fire,cost,gnosis,progress);
            selection=revision.PrepareHome(returned,opening,openingFire,amount,fire,chart);
        } else if(outskirts) {
            selection=revision.PreparePassage(returned,wins,amount,opening,fire,openingFire);
        } else {
            revision.StageExtraction(returned,wins,amount,opening,fire,openingFire,island);
            selection=revision.Reserve();
        }
        try {
            Signal(Step.Returned,guestGold,guestFire);
            return selection;
        } catch { selection.Dispose(); throw; }
    }
    internal bool Verify(long now) {
        var other=link.LatestPassage;
        if(other==null || other.Ballot!=ballot.Current.Key || other.Site!=ballot.Current.Site ||
           other.Action is not (Step.Returned or Step.Complete)) return false;
        if(other.GuestGold!=guestGold || other.GuestFire!=guestFire) throw new IOException("Guest inventory mismatch. Both characters kept their previous saves.");
        if(doneAt<0) selection.Verify();
        Signal(Step.Complete,guestGold,guestFire);
        if(other.Action!=Step.Complete) return false;
        if(doneAt<0) doneAt=now;
        return now-doneAt>=1400;
    }
    internal void Select() {
        if(!Approved) throw new InvalidOperationException("Other return not verified.");
        selection.Publish();
        if(hub) Console.WriteLine("Hermitorium saved. Loading the expedition.");
        else if(outskirts) Console.WriteLine($"Back from Outskirts with {fire} Witchfire and {amount} gold.");
        else Console.WriteLine($"Extraction saved. Your character has {fire} Witchfire, {amount} gold and {wins} successful {(island?"Island":"Village")} return{(wins==1?"":"s")}.");
    }
}
