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
    readonly Deployment stage;
    readonly Dictionary<string,string> profiles;
    readonly Dictionary<string,Seat> seats=new();
    readonly Stopwatch time=Stopwatch.StartNew();
    readonly int localSeconds;
    bool Local => localSeconds>0;
    double Now => time.Elapsed.TotalSeconds;
    internal Expedition(Deployment stage,Dictionary<string,string> profiles,int localSeconds) {
        this.stage=stage;
        this.profiles=profiles;
        this.localSeconds=localSeconds;
    }
    internal sealed record Visit(string Phase,int Seed,int Self,int Other);
    sealed class Seat(string role, NativeLink link) {
        internal readonly string Role=role;
        internal readonly NativeLink Link=link;
        internal Process Game;
        internal WindowWatch Focus;
        internal Visit Home,Ready;
        internal bool Departed,InVillage,Notified;
        internal long Bytes=-1;
        internal double LastLog,NextCue;
        internal int WrittenCue;
    }

    // Use the game's own status lines as the travel gate. A lobby or a UDP
    // handshake alone cannot turn on the in-game PLAY notification.
    internal static Visit Parse(string[] lines) {
        if (lines.Any(s=>s.EndsWith(" visit ended",StringComparison.Ordinal))) return new Visit("End",0,0,0);
        var error=lines.LastOrDefault(s=>Regex.IsMatch(s," (native error|node error|trip cancelled|weapon expired|weapon restore refused)"));
        if (error!=null) throw new IOException(error);
        foreach (string row in lines.Reverse()) {
            var m=Regex.Match(row,@" ready (Base|Village|Play) (-?\d+)(?: (\d+) (\d+))?$");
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
            if (link.Silence>(link.Peer.Phase<1 ? 100000 : 30000)) throw new IOException("No reply from the other player.");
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
        seats.Add(role,new Seat(role,new NativeLink(network)));
    }
    internal void Run(string apps,string revision,string code) {
        SteamParty network=null;
        try {
            if (Local) {
                var pair=NativeLink.LocalPair();
                seats["Host"]=new Seat("Host",pair[0]);
                seats["Guest"]=new Seat("Guest",pair[1]);
            } else {
                Environment.SetEnvironmentVariable("SteamAppId","3156770");
                Environment.SetEnvironmentVariable("SteamGameId","3156770");
                network=new SteamParty(apps,revision);
                Connect(network,code);
            }
            WriteLine("Checking the private connection. Press Q here to cancel.");
            double deadline=Now+110;
            while (seats.Values.Any(s=>s.Link.Peer.Phase<1)) {
                CheckConnection();
                if (Now>deadline) throw new IOException("Two-way handshake timed out. No game launched.");
                Thread.Sleep(60);
            }
            CheckConnection();
            WriteLine("Connected. Witchfire will open and enter Village automatically. Wait for PLAY.");
            stage.Prepare(profiles,revision);
            CheckConnection();
            stage.Install();
            WriteLine("Session "+stage.Token);
            Play();
        } finally {
            try {
                foreach (var seat in seats.Values) seat.Link.Dispose();
            } finally {
                var active=seats.Values.Where(s=>s.Game!=null).ToArray();
                try {
                    if (stage.HasRecord) {
                        stage.Stop(active.Select(s=>s.Game));
                        stage.Recover();
                        foreach (var seat in active) stage.CheckExit(seat.Role,seat.Game.ExitCode);
                    }
                } finally {
                    try { foreach (var seat in active) seat.Game.Dispose(); }
                    finally { network?.Dispose(); }
                }
            }
        }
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
        if (seat.Ready==null && !seat.Notified && lines.TakeLast(12).Any(s=>s.EndsWith(" menu paused"))) {
            WriteLine($"If {role} is paused, choose Resume in the game.");
            seat.Notified=true;
        }
        var status=Parse(lines);
        if (status?.Phase=="End") { WriteLine("Team defeated, disconnected or left Village. Ending the visit."); return false; }
        if (status?.Phase=="Base" && seat.Home==null) {
            string version=Combine(saved,"GameVersion.txt");
            Guard.Direct(version);
            if (File.ReadAllText(version).Trim()!=Characters.Version) throw new IOException("Unexpected game version.");
            stage.Original();
            if (host && !NativeLink.Owned(17777,seat.Game.Id)) throw new IOException("Expected a loopback-only host.");
            seat.Home=status;
            link.Publish(2,status.Seed);
            WriteLine(role+" ready. Waiting for both games to load.");
            if (Local && host) Start(seats["Guest"]);
        }
        var peer=link.Peer;
        if (seat.Home!=null && !seat.Departed && peer.Phase>=2) {
            if (seat.Home.Seed!=peer.Seed) throw new IOException("Village seeds differ. No expedition started.");
            if (host || peer.Phase>=3) {
                stage.Signal(role,"depart");
                seat.Departed=true;
                WriteLine(host ? "Host departing for Village." : "Joining the host in Village.");
            }
        }
        if (status?.Phase=="Village" && host && !seat.InVillage) {
            if (!seat.Departed || seat.Home?.Seed!=status.Seed || !NativeLink.Owned(17777,seat.Game.Id))
                throw new IOException("Unverified Village listener or visit.");
            seat.InVillage=true;
            link.Publish(3,status.Seed);
            WriteLine("Host is in Village. Waiting for the other player.");
        }
        if (status?.Phase=="Play" && seat.Ready==null) {
            if (!seat.Departed || seat.Home?.Seed!=status.Seed || link.Sent==0 || link.Received==0)
                throw new IOException("Unverified visit.");
            link.Publish(4,status.Seed,status.Self,status.Other);
            seat.Ready=status;
            WriteLine(role+" is ready to play.");
        }
        return true;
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
                if (file.Length is >33 and <=134) {
                    Span<byte> data=stackalloc byte[(int)file.Length];
                    file.ReadExactly(data);
                    string text=System.Text.Encoding.ASCII.GetString(data);
                    if (text.StartsWith(stage.Token+" ",StringComparison.Ordinal) && text.EndsWith('!'))
                        s.Link.PublishCue(text[33..^1]);
                }
            } catch(IOException e) when (e is EndOfStreamException || (e.HResult&65535)==32) { }
        }
        var latest=s.Link.LatestCue;
        if (latest==null || latest.Serial<=s.WrittenCue) return;
        try {
            File.WriteAllText(to,stage.Token+" "+latest.Value+"!");
            s.WrittenCue=latest.Serial;
        } catch(IOException e) when ((e.HResult&65535)==32) { }
    }
    void Play() {
        double start=Now,next=start,playing=-1,report=0;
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
                if (playing>=0) PumpCues(s);
            }
            if (Now<next) { Thread.Sleep(30); continue; }
            next=Now+0.4;
            if (playing<0 && Now-start>420) throw new IOException("Timed out getting both players into Village.");
            foreach (var s in seats.Values) if (s.Game!=null && !Advance(s)) return;
            if (playing<0 && seats.Values.All(s=>Confirm(s.Ready,s.Link.Peer))) {
                stage.Original();
                foreach (var role in seats.Keys) {
                    stage.Signal(role,"cues");
                    stage.Signal(role,"play");
                }
                File.WriteAllText(Combine(stage.Stage,"playing.local"),"Village");
                WriteLine("PLAY   /   Village. Both characters connected. Use normal controls.");
                WriteLine("Keep this launcher open. Press Q here to finish. This visit saves no progress.");
                playing=Now;
                report=Now+60;
            }
            if (playing<0) continue;
            if (Local && Now-playing>=localSeconds) { WriteLine("Local rehearsal complete."); return; }
            if (Now>=report) {
                WriteLine("Connected for "+TimeSpan.FromSeconds(Now-playing).ToString(@"hh\:mm\:ss")+".");
                report=Now+60;
            }
        }
    }
}
