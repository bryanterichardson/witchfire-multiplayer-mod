using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Text.RegularExpressions;
using System.Threading;
using static System.Console;
using static System.IO.Path;

namespace WitchfireCoop;

internal sealed class Expedition {
    Deployment stage;
    readonly bool campaign;
    int guestChoice;
    NativeLink.World world;
    bool hub => world==NativeLink.World.Home;
    bool island => world==NativeLink.World.Island;
    bool outskirts => world==NativeLink.World.Outskirts;
    NativeLink.Transition outcome;
    readonly Dictionary<string,string> profiles;
    readonly Dictionary<string,Seat> seats=new();
    readonly Dictionary<string,Roster> rosters=new();
    readonly Stopwatch time=Stopwatch.StartNew();
    readonly int localSeconds;
    readonly bool share;
    string Map => hub ? "Home" : outskirts ? "Prologue" : island ? "Tower" : "Village";
    string Destination => hub ? "Hermitorium" : outskirts ? "Outskirts" : island ? "Island of the Damned" : "Village";
    int Route => NativeLink.Route(world);
    bool Local => localSeconds>0;
    double Now => time.Elapsed.TotalSeconds;
    internal Expedition(Deployment stage,Dictionary<string,string> profiles,int localSeconds,bool share=false,bool island=false,bool campaign=false) {
        this.campaign=campaign;
        world=campaign ? NativeLink.World.Home : island ? NativeLink.World.Island : NativeLink.World.Coast;
        this.share=campaign || share;
        this.stage=stage;
        this.profiles=profiles;
        this.localSeconds=localSeconds;
        if(campaign) foreach(var (role,profile) in profiles)
            rosters[role]=Local ? new Roster(GetDirectoryName(profile)) : Village.Personal;
    }
    internal sealed record Visit(string Phase,int Seed,int Self,int Other);
    sealed class Seat(string role, NativeLink link) {
        internal readonly string Role=role;
        internal readonly NativeLink Link=link;
        internal Process Game;
        internal WindowWatch Focus;
        internal Homecoming Exit;
        internal Visit Home,Ready;
        internal int? FieldSeed;
        internal bool Wiped,Departed,InField,Notified,Waiting,Title;
        internal long Bytes=-1;
        internal double LastLog,NextCue;
        internal int WrittenCue;
    }

    // Use the game's own status lines as the travel gate. A lobby or a UDP
    // handshake alone cannot turn on the in-game PLAY notification.
    internal static Visit Parse(string[] lines) {

        var error=lines.LastOrDefault(s=>Regex.IsMatch(s," (native error|node error|trip cancelled|weapon expired|weapon restore refused)"));
        if (error!=null) throw new IOException(error);
        if(lines.Any(s=>s.EndsWith(" team defeated",StringComparison.Ordinal))) return new Visit("Wipe",0,0,0);
        if(lines.Any(s=>s.EndsWith(" visit ended",StringComparison.Ordinal))) return new Visit("End",0,0,0);
        foreach (string row in lines.Reverse()) {
            var m=Regex.Match(row,@" ready (Base|Village|Tower|Prologue|Play) (-?\d+)(?: (\d+) (\d+))?$");
            if (!m.Success) continue;
            return new Visit(m.Groups[1].Value,int.Parse(m.Groups[2].Value),
                m.Groups[3].Success ? int.Parse(m.Groups[3].Value) : 0,
                m.Groups[4].Success ? int.Parse(m.Groups[4].Value) : 0);
        }
        return null;
    }
    static ConsoleKey Key() {
        if (Village.Cancelled) throw new OperationCanceledException();
        if (IsInputRedirected || !KeyAvailable) return 0;
        var key=ReadKey(true).Key;
        if (key==ConsoleKey.Q) throw new OperationCanceledException();
        return key;
    }
    void CheckConnection() {
        Key();
        foreach (var seat in seats.Values) {
            var link=seat.Link;
            if (link.Failure!=null) throw new IOException(link.Failure);
            long quiet=link.Silence;
            bool playing=seat.Ready!=null && Confirm(seat.Ready,link.Peer);
            if (quiet>=(playing ? 60000 : link.Peer.Phase<1 ? 100000 : 30000))
                throw new IOException(playing ? "Connection lost for 60 seconds. Ending this visit." : "No reply from the other player.");
            if (playing && quiet>=1500 && !seat.Waiting) {
                seat.Waiting=true;
                WriteLine(seat.Role+" lost contact. Keep both games running while the same session tries to recover.");
            } else if (seat.Waiting && playing && quiet<500) {
                seat.Waiting=false;
                WriteLine(seat.Role+" heard from the same session again.");
            }
        }
    }

    void Connect(SteamParty network,string code) {
        var settings=new PartyRules(2,60,5,20,4000,35,200);
        var role=profiles.Keys.Single();
        if (role=="Host") {
            WriteLine("Your private code    "+network.Host(settings));
            WriteLine("Ask your Steam friend to choose J and enter this code within five minutes.");
        } else network.Join(code,settings);
        network.MarkReady();
        WriteLine("Waiting for your Steam friend. Press Q here to cancel.");
        double until=Now+300;
        while (!network.Ready) {
            network.Pump();
            if (network.Party.Closed || Now>until) throw new IOException("Party closed or timed out.");
            Key();
            Thread.Sleep(50);
        }
        WriteLine($"Verify together. Your Steam ID ends in {network.Party.Self.ToString()[^4..]}. Your partner's ends in {network.Party.Partner.ToString()[^4..]}.");
        WriteLine("Press Y here if both match, or Q to leave.");
        until=Now+90;
        while (true) {
            network.Pump();
            if (!network.Ready || Now>until) throw new IOException("Party changed or confirmation expired.");
            if (Key()==ConsoleKey.Y) break;
            Thread.Sleep(50);
        }
        seats.Add(role,new Seat(role,new NativeLink(network,island)));
    }
    internal void Run(string apps,string revision,string code) {
        SteamParty network=null;
        try {
            if (Local) {
                var pair=NativeLink.LocalPair(island:island);
                seats["Host"]=new Seat("Host",pair[0]);
                seats["Guest"]=new Seat("Guest",pair[1]);
            } else {
                Environment.SetEnvironmentVariable("SteamAppId","3156770");
                Environment.SetEnvironmentVariable("SteamGameId","3156770");
                network=new SteamParty(apps,revision);
                Connect(network,code);
            }
            while (true) {
                try {
                    Handshake(revision);
                    Play();
                    if(outcome==NativeLink.Transition.None) return;
                    foreach(var seat in seats.Values) seat.Link.EndGameTraffic();
                } finally {
                    CloseGames();
                }
                if(!campaign) return;
                foreach(var seat in seats.Values) seat.Link.Regroup(outcome);
                double until=Now+75;
                while(!seats.Values.All(s=>s.Link.Agreed)) {
                    CheckConnection();
                    if(Now>until) throw new IOException("Party could not regroup. Reopen the last saved characters.");
                    Thread.Sleep(40);
                }
                world=After(hub,outcome);
                outcome=NativeLink.Transition.None;
                foreach(var role in seats.Keys.ToArray()) {
                    var saved=profiles[role];
                    var current=Characters.Get(GetDirectoryName(saved),null,false);
                    if(current==null || Characters.Id(current)!=Characters.Id(saved) ||
                        !Characters.ReadyForParty(current))
                        throw new IOException("Cannot reopen this character safely. Check your equipment at home.");
                    if(!hub) {
                        current=rosters[role].Choose(seats[role].Exit.CharacterSlot,current,Village.Preset);
                        WriteLine("Character "+rosters[role].Active+". "+CoopRevision.Describe(current));
                    }
                    profiles[role]=current;
                    seats[role]=new Seat(role,seats[role].Link.ContinueParty());
                }
                stage=stage.Next();
                WriteLine("Same party. Loading "+Destination+" together.");
            }
        } finally {
            try { foreach(var seat in seats.Values) seat.Link.Dispose(); }
            finally { network?.Dispose(); }
        }
    }

    internal static NativeLink.World After(bool atHome,NativeLink.Transition result) {
        var target=NativeLink.Destination(result);
        if(atHome==(target==NativeLink.World.Home)) throw new IOException("Invalid campaign transition.");
        return target;
    }

    void CloseGames() {
        var active=seats.Values.Where(s=>s.Game!=null).ToArray();
        try {
            if (stage.HasRecord) {
                foreach (var seat in active) {
                    if (seat.Ready==null || seat.Game.HasExited) continue;
                    try { stage.Signal(seat.Role,"closing"); }
                    catch (Exception e) when (e is IOException or UnauthorizedAccessException) {
                        WriteLine("Stopping without an in-game close notice for "+seat.Role+".");
                    }
                }
                // Give the host one bounded window to retire the guest weapon
                // while its controller is still valid. A crash, pause or timeout
                // always falls through to normal recovery, never a save.
                var host=active.FirstOrDefault(s=>s.Role=="Host");
                if(guestChoice>0 && host?.Ready!=null && !host.Game.HasExited) {
                    var file=Combine(stage.Saved("Host"),"gear.closed");
                    var until=Now+2;
                    while(Now<until && !host.Game.HasExited && !File.Exists(file)) Thread.Sleep(40);
                }
                stage.Stop(active.Select(s=>s.Game));
                stage.Recover();
                foreach (var seat in active) stage.CheckExit(seat.Role,seat.Game.ExitCode);
            }
        } finally { foreach(var seat in active) seat.Game.Dispose(); }
    }

    void Handshake(string revision) {
        WriteLine("Checking the private connection. Press Q here to cancel.");
        if(seats.TryGetValue("Guest",out var client))
            client.Link.AnnounceLoadout(Characters.Secondary(profiles["Guest"]));
        seats.TryGetValue("Host",out var server);
        double deadline=Now+110;
        while (seats.Values.Any(s=>s.Link.Peer.Phase<1) ||
            server!=null && !NativeLink.JoiningLoadout(server.Link.Peer).HasValue) {
            CheckConnection();
            if (Now>deadline) throw new IOException("Two-way handshake timed out. No game launched.");
            Thread.Sleep(60);
        }
        CheckConnection();
        if(seats.TryGetValue("Guest",out var joining)) {
            var host=joining.Link.Peer;
            if(host.Phase is <1 or >2 || ((campaign || Local) ? host.Other!=Route : host.Other is <0 or >1))
                throw new IOException("Unknown expedition destination.");
            if(!campaign && !Local) world=host.Other==1 ? NativeLink.World.Island : NativeLink.World.Coast;
        }
        WriteLine($"Connected. Witchfire will open and enter {Destination} automatically. Wait for PLAY.");
        guestChoice=server==null ? Characters.Secondary(profiles["Guest"]) :
            NativeLink.JoiningLoadout(server.Link.Peer) ?? throw new IOException("Guest loadout changed.");
        stage.Prepare(profiles,revision,world);
        CheckConnection();
        if(hub) foreach(var (role,roster) in rosters)
            roster.WriteCards(stage.Saved(role),stage.Token,profiles[role]);
        stage.Install();
        WriteLine("Session "+stage.Token);
    }
    void Start(Seat s) {
        var host=Local && s.Role=="Guest" ? seats["Host"].Game : null;
        s.Game=stage.Start(s.Role,s.Link.Port,Local,host);
        File.WriteAllText(Combine(stage.Stage,s.Role+".pid"),s.Game.Id.ToString());
        s.Link.Attach(s.Game.Id);
        s.Focus=new WindowWatch(stage.Saved(s.Role),s.Game.Id);
        WriteLine($"Started {s.Role} with a separate profile.");
    }
    bool Advance(Seat seat) {
        string role=seat.Role;
        var link=seat.Link;
        bool host=role=="Host";
        string saved=stage.Saved(role);
        string log=Combine(saved,"Party.log");
        Guard.Direct(log);
        var info=new FileInfo(log);
        long bytes=info.Exists ? info.Length : 0;
        if (bytes!=seat.Bytes) { seat.Bytes=bytes; seat.LastLog=Now; }
        if (Now-seat.LastLog>(seat.Ready==null ? 240 : 35)) throw new IOException(role+" stopped reporting.");
        if (bytes==0) return true;
        // A writer may be between the final digits of a player id. Only
        // consume complete records, and keep the read bounded on long visits.
        using var stream=new FileStream(log,FileMode.Open,FileAccess.Read,FileShare.ReadWrite);
        long start=Math.Max(0,bytes-65536);
        stream.Position=start;
        using var reader=new StreamReader(stream);
        if (start!=0) reader.ReadLine();
        string text=reader.ReadToEnd();
        int end=text.LastIndexOf('\n');
        if (end<0) return true;
        var lines=text[..end].Replace("\r","").Split('\n').TakeLast(50).ToArray();
        if(!seat.Title && lines.Any(s=>s.EndsWith(" guest title screen active"))) {
            seat.Title=true;
            WriteLine("Witchfire reopened the title screen during join. Waiting for your character to resume.");
        }
        if (seat.Ready==null && !seat.Notified && lines.TakeLast(12).Any(s=>s.EndsWith(" menu paused"))) {
            WriteLine($"{role} opened the pause menu. Choose Resume when ready.");
            seat.Notified=true;
        }
        var status=Parse(lines);
        if(status?.Phase=="Wipe") {
            if(!campaign || hub || seat.Ready==null || !Confirm(seat.Ready,link.Peer)) return false;
            seat.Wiped=true;
            return true;
        }
        if (status?.Phase=="End") { WriteLine("Team defeated, disconnected or left the expedition. Ending the visit."); return false; }
        if (status?.Phase=="Base" && seat.Home==null) {
            string version=Combine(saved,"GameVersion.txt");
            Guard.Direct(version);
            if (File.ReadAllText(version).Trim()!=Characters.Version) throw new IOException("Unexpected game version.");
            stage.Original();
            if (host && !NativeLink.Owned(17777,seat.Game.Id)) throw new IOException("Expected a loopback-only host.");
            seat.Home=status;
            var own=host ? default : Ranks.Read(profiles[role]);
            var secondary=Characters.Secondary(profiles[role]);
            link.Publish(2,status.Seed,own.First | secondary<<24,host ? Route : own.Second);
            WriteLine(role+" ready. Waiting for both games to load.");
            if (Local && host) Start(seats["Guest"]);
        }
        var peer=link.Peer;
        if (seat.Home!=null && !seat.Departed && peer.Phase>=2) {
            if (!outskirts && seat.Home.Seed!=peer.Seed) throw new IOException("Expedition seeds differ. No expedition started.");
            if (host || peer.Phase>=3) {
                // During the Base handshake only, the two ID slots describe
                // purchased attributes and a bounded second weapon ID.
                int secondary=host ? peer.Self>>24 : Characters.Secondary(profiles[role]);
                if(secondary!=guestChoice) throw new InvalidDataException("Weapon selection changed during the visit.");
                var ranks=host ? Ranks.FromPeer(peer.Self&0xFFFFFF,peer.Other) : Ranks.Read(profiles[role]);
                if(secondary>0) stage.Signal(role,"secondary"+secondary);
                var file=Combine(saved,"guest.ranks");
                Guard.Direct(file);
                using(var output=new FileStream(file,FileMode.CreateNew,FileAccess.Write))
                    output.Write(System.Text.Encoding.ASCII.GetBytes(stage.Token+" "+ranks.Fields+"!"));
                if(peer.Phase!=(host ? 2 : 3) || (!host && (peer.Self is <0 or >1 || peer.Other!=Route)))
                    throw new IOException("Invalid expedition settings.");
                if(!host) {
                    seat.FieldSeed=AcceptSeed(world,seat.Home.Seed,peer.Seed);
                    if(outskirts) {
                        var path=Combine(saved,"outskirts.seed");
                        Guard.Direct(path);
                        using var seedFile=new FileStream(path,FileMode.CreateNew,FileAccess.Write);
                        seedFile.Write(System.Text.Encoding.ASCII.GetBytes(stage.Token+" "+peer.Seed.ToString(System.Globalization.CultureInfo.InvariantCulture)+"!"));
                    }
                }
                if(!hub && (host ? share : peer.Self==1)) {
                    stage.Signal(role,"essence");
                    WriteLine("Shared kill rewards enabled. Each player keeps their own balance.");
                }
                stage.Signal(role,"depart");
                seat.Departed=true;
                WriteLine(hub ? "Meeting in the Hermitorium." : host ? $"Host departing for {Destination}." : $"Joining the host in {Destination}.");
            }
        }
        if (host && !seat.InField && (hub ? seat.Departed : status?.Phase==Map)) {
            if(hub) status=seat.Home;
            if (!seat.Departed || seat.Home==null || !NativeLink.Owned(17777,seat.Game.Id))
                throw new IOException("Unverified expedition listener or visit.");
            seat.FieldSeed=AcceptSeed(world,seat.Home.Seed,status.Seed);
            seat.InField=true;
            link.Publish(3,status.Seed,!hub && share ? 1 : 0,Route);
            WriteLine($"Host is in {Destination}. Waiting for the other player.");
        }
        if (status?.Phase=="Play" && seat.Ready==null) {
            if (!seat.Departed || seat.FieldSeed!=status.Seed || link.Sent==0 || link.Received==0)
                throw new IOException("Unverified visit.");
            link.Publish(4,status.Seed,status.Self,status.Other);
            seat.Ready=status;
            WriteLine(role+" is ready to play.");
        }
        return true;
    }
    // Outskirts rolls its seed while the host is loading. Other routes
    // must keep the seed the two local bases already agreed on.
    internal static int AcceptSeed(NativeLink.World world,int before,int loaded) {
        if(world==NativeLink.World.Outskirts ? loaded<=0 : before!=loaded)
            throw new IOException("Unexpected seed for the selected expedition.");
        return loaded;
    }
    internal static bool Confirm(Visit own,NativeLink.State peer) {
        if (own==null || peer.Phase!=4) return false;
        if (own.Seed!=peer.Seed || own.Self!=peer.Other || own.Other!=peer.Self || own.Self==own.Other)
            throw new IOException("Player IDs or visit differ.");
        return true;
    }
    // Small files under this run's disposable Saved folder only. Ignore a
    // partial write and try the next sample. The game never parses a path
    // from its peer, and the local token never goes on the wire.
    void PumpCues(Seat s) {
        if (Now<s.NextCue) return;
        s.NextCue=Now+0.04;
        string folder=stage.Saved(s.Role);
        string from=Combine(folder,"owner.cue"),to=Combine(folder,"peer.cue");
        Guard.Direct(from);
        Guard.Direct(to);
        if (File.Exists(from)) {
            try {
                using var file=new FileStream(from,FileMode.Open,FileAccess.Read,FileShare.ReadWrite);
                if (file.Length is >33 and <=194) {
                    Span<byte> data=stackalloc byte[(int)file.Length];
                    file.ReadExactly(data);
                    string text=System.Text.Encoding.ASCII.GetString(data);
                    if (text.StartsWith(stage.Token+" ",StringComparison.Ordinal) && text.EndsWith('!'))
                        s.Link.PublishCue(text[33..^1]);
                }
            } catch(IOException e) when (e is EndOfStreamException || (e.HResult&65535)==32) { }
        }
        var latest=s.Link.LatestCue;
        if (s.Link.CuesStalled || latest==null || latest.Serial<=s.WrittenCue) return;
        try {
            File.WriteAllText(to,stage.Token+" "+latest.Value+"!");
            s.WrittenCue=latest.Serial;
        } catch(IOException e) when ((e.HResult&65535)==32) { }
    }
    void Finish() {
        var active=seats.Values.ToArray();
        stage.Stop(active.Select(s=>s.Game));
        foreach(var s in active) stage.CheckExit(s.Role,s.Game.ExitCode);
        stage.Original();
        if(active.Length is <1 or >2) throw new IOException("Unexpected local player count.");
        using var first=active[0].Exit.Prepare();
        using var second=active.Length==2 ? active[1].Exit.Prepare() : null;
        double until=Now+60;
        while(true) {
            bool complete=true;
            foreach(var s in active) complete &= s.Exit.Verify(time.ElapsedMilliseconds);
            if(complete) break;
            if(Now>=until) throw new IOException("No matching return from the other player. Previous selection retained.");
            if(active.Any(s=>!s.Exit.Approved)) CheckConnection();
            Thread.Sleep(100);
        }
        stage.Recover();
        first?.Verify();
        second?.Verify();
        foreach(var s in active) s.Exit.Select();
    }
    void Play() {
        double start=Now,next=start,playing=-1,report=0;
#if TRIAL_WINDOWS
        int outage=Local && int.TryParse(Environment.GetEnvironmentVariable("WITCHFIRE_TRIAL_GAP"),out var ms) ? ms : 0;
#endif
        Start(seats.TryGetValue("Host",out var host) ? host : seats["Guest"]);
        while (true) {
            CheckConnection();
            foreach (var s in seats.Values) {
                if (s.Game==null) continue;
                if (s.Game.HasExited) {
                    if (playing<0) throw new IOException(s.Role+" closed before joining.");
                    WriteLine(s.Role+" closed. Ending this visit.");
                    return;
                }
                s.Focus.Tick();
                if (playing>=0) {
                    if(!s.Exit.Released) PumpCues(s);
                    s.Exit.Poll(time.ElapsedMilliseconds);
                }
            }
            if(playing>=0 && seats.Values.All(s=>s.Exit.Home)) {
                var steps=seats.Values.Select(s=>s.Exit.Next).Distinct().ToArray();
                if(steps.Length!=1) throw new IOException("Different departure choices.");
                Finish();
                if(campaign) outcome=steps[0];
                return;
            }
            if (Now<next) { Thread.Sleep(30); continue; }
            next=Now+0.4;
            if (playing<0 && Now-start>420) throw new IOException("Timed out getting both players into the expedition.");
            foreach (var s in seats.Values) if (s.Game!=null && s.Exit?.Travelling!=true && !Advance(s)) return;
            if(campaign && playing>=0 && seats.Values.All(s=>s.Wiped)) {
                if(seats.Values.Any(s=>s.Exit.Travelling)) throw new IOException("Return already in progress.");
                WriteLine("Both players fell. Returning to the Hermitorium with your last saved characters.");
                outcome=NativeLink.Transition.Defeated;
                return;
            }
            if (playing<0 && seats.Values.All(s=>Confirm(s.Ready,s.Link.Peer))) {
                stage.Original();
                foreach (var role in seats.Keys) {
                    var s=seats[role];
                    s.Exit=new Homecoming(role,s.Link,stage.Saved(role),stage.Token,profiles[role],s.Ready.Self,s.Ready.Other,island,hub,outskirts,guestChoice);
                    stage.Signal(role,"extraction");
                    stage.Signal(role,"cues");
                    stage.Signal(role,"play");
                }
                File.WriteAllText(Combine(stage.Stage,"playing.local"),Map);
                WriteLine($"PLAY   /   {Destination}. Both characters connected. Use normal controls.");
                if(hub) WriteLine("Host starts an available expedition at the portal. Both players travel together automatically. F4 changes your own character before departure.");
                else if(outskirts) WriteLine("Stand together at the Outskirts return passage. Host offers with F7, guest confirms with F7. F8 cancels.");
                else WriteLine("Stay together in an open portal zone. Host offers with F7, guest confirms with F7. F8 cancels. Q here abandons the visit.");
                playing=Now;
                report=Now+60;
            }
            if (playing<0) continue;
#if TRIAL_WINDOWS
            if (outage>0 && Now-playing>=40) {
                foreach(var seat in seats.Values) seat.Link.InterruptPipe(outage);
                WriteLine($"Trial discarding local relay traffic for {outage/1000} seconds.");
                outage=0;
            }
#endif
            if (Local && Now-playing>=localSeconds && seats.Values.All(s=>!s.Exit.Travelling)) { WriteLine("Local rehearsal complete."); return; }
            if (Now>=report) {
                WriteLine("Connected for "+TimeSpan.FromSeconds(Now-playing).ToString(@"hh\:mm\:ss")+".");
                report=Now+60;
            }
        }
    }
}
