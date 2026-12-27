using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Text.RegularExpressions;
using System.Threading;
using static System.IO.Path;

namespace WitchfireCoop;

// A personal trip to Base has no lobby, relay or expedition. Publish only
// after the isolated process is closed and recovery verified the originals.
internal static class Hermitorium {
    const string Role="Base";
    internal static void Run(Deployment stage,string store,string preset,string build,bool trial) {
        var selected=Characters.Get(store,preset,preset!=null) ?? throw new IOException("Missing co-op character.");
        var revision=new CoopRevision(store,Guid.ParseExact(stage.Token,"N"));
        var saved=stage.Saved(Role);
        Console.WriteLine(CoopRevision.Describe(selected));
        Console.WriteLine("Opening the Hermitorium for this co-op character. Keep the starting hand cannon in slot one. Slot two can hold a common Light or Heavy hand cannon, Medium Shotgun or Heavy Auto Rifle.");
        Console.WriteLine("Close in-game menus, then hold F7 to save and close. F8 discards changes. Q here also cancels.");
        Process game=null;
        int firstGold=0,firstFire=0,gold=0,fire=0,secondary=-1;
        bool ready=false;
        try {
            stage.Prepare(new Dictionary<string,string>{{Role,selected}},build);
            stage.Install();
            game=stage.Start(Role,0,trial,null);
            File.WriteAllText(Combine(stage.Stage,Role+".pid"),game.Id.ToString());
            var timer=Stopwatch.StartNew();
            var watch=new WindowWatch(saved,game.Id);
            while(true) {
                if(Village.Cancelled || (!Console.IsInputRedirected && Console.KeyAvailable && Console.ReadKey(true).Key==ConsoleKey.Q))
                    throw new OperationCanceledException();
                if(game.HasExited) throw new IOException("Game closed. Previous co-op character preserved.");
                if((trial || !ready) && timer.Elapsed.TotalSeconds>(trial ? 175 : 240))
                    throw new IOException("Hermitorium timed out. Previous co-op character preserved.");
                watch.Tick();
                if(!ready && Read(saved,stage.Token,"ready") is string first) {
                    string version=Combine(saved,"GameVersion.txt");
                    Guard.Direct(version);
                    if(File.ReadAllText(version).Trim()!=Characters.Version)
                        throw new IOException("Unexpected game version.");
                    (firstGold,firstFire)=Parse(first);
                    if(!CoopRevision.BalancesMatch(selected,new CoopRevision.Receipt(
                        Guid.ParseExact(stage.Token,"N"),Characters.Id(selected),firstGold,0,firstFire)))
                        throw new IOException("The loaded balances differ from your co-op save.");
                    stage.Original();
                    ready=true;
                    Console.WriteLine($"Hermitorium ready with {firstFire} Witchfire and {firstGold} gold.");
                }
                string reply=Read(saved,stage.Token,"result");
                if(reply=="cancel") {
                    Console.WriteLine("Left without saving. Your previous character is unchanged.");
                    return;
                }
                if(reply!=null) {
                    if(!ready || !reply.StartsWith("save,",StringComparison.Ordinal))
                        throw new IOException("Could not confirm preparation. Previous co-op character preserved.");
                    var confirmation=Regex.Match(reply,@"\Asave,([0-9]{1,8},[0-9]{1,8}),([01234])\z");
                    if(!confirmation.Success) throw new IOException("No confirmed loadout. Previous character preserved.");
                    (gold,fire)=Parse(confirmation.Groups[1].Value);
                    secondary=int.Parse(confirmation.Groups[2].Value);
                    break;
                }
                Thread.Sleep(100);
            }
        } finally {
            try {
                if(stage.HasRecord) {
                    if(game!=null) stage.Stop(new[]{game});
                    stage.Recover();
                    if(game!=null) stage.CheckExit(Role,game.ExitCode);
                } else if(game!=null) throw new IOException("Missing session receipt.");
            } finally { game?.Dispose(); }
        }
        revision.StageBase(Combine(saved,"SaveGames"),firstGold,firstFire,gold,fire,secondary);
        revision.SelectAfterReturn();
        Console.WriteLine("Hermitorium saved. "+CoopRevision.Describe(Characters.Get(store,null,false)));
    }

    static (int,int) Parse(string text) {
        var m=Regex.Match(text,@"\A([0-9]{1,8}),([0-9]{1,8})\z");
        if(!m.Success) throw new IOException("Invalid Hermitorium balance.");
        return (int.Parse(m.Groups[1].Value),int.Parse(m.Groups[2].Value));
    }
    static string Read(string saved,string token,string kind) {
        string path=Combine(saved,"base."+kind);
        Guard.Direct(path);
        if(!File.Exists(path)) return null;
        try {
            using var input=new FileStream(path,FileMode.Open,FileAccess.Read,FileShare.ReadWrite);
            if(input.Length>64) throw new IOException("Invalid Hermitorium confirmation.");
            Span<byte> bytes=stackalloc byte[(int)input.Length];
            input.ReadExactly(bytes);
            string value=System.Text.Encoding.ASCII.GetString(bytes);
            if(!value.EndsWith('!')) return null;
            if(!value.StartsWith(token+" ",StringComparison.Ordinal))
                throw new IOException("Old Hermitorium confirmation.");
            return value[33..^1];
        } catch(IOException e) when(e is EndOfStreamException || (e.HResult&65535)==32) {return null;}
    }
}
