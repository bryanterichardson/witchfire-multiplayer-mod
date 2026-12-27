using System;
using System.IO;
using System.IO.Compression;
using System.Collections.Generic;
using System.Linq;
using System.Diagnostics;
using System.Security.Cryptography;
using System.Text.RegularExpressions;
using System.Threading;
using static System.IO.Path;

namespace WitchfireCoop;

// One exclusive receipt and one immutable solo snapshot per session. Recovery
// uses the same tokens, paths and checksums as the earlier Village launcher.
internal sealed class Deployment {
    internal readonly string Token, Stage;
    readonly string exe, bin, loader, proxy, solo, original, payload, owned, marker, receipt;
    readonly Action requireClosed;
    internal Deployment(string executable,string saves,string token,Action checkClosed=null) {
        requireClosed=checkClosed ?? (()=>Quiet());
        if (!Regex.IsMatch(token,@"\A[0-9a-f]{32}\z")) throw new IOException("Unexpected recovery record. Files preserved.");
        Token=token;
        exe=executable;
        bin=GetDirectoryName(exe);
        loader=Combine(bin,"ue4ss");
        proxy=Combine(bin,"dwmapi.dll");
        solo=saves;
        Stage=Combine(Village.Lab,Token);
        original=Combine(Stage,"original");
        payload=Combine(Stage,"ue4ss");
        owned=Combine(loader,"party.owner");
        marker=Combine(Stage,"native.run");
        receipt=Combine(Stage,"receipt");
        foreach (var path in new[]{loader,proxy,solo,Stage,marker,receipt,Village.Record}) Guard.Direct(path);
    }
    internal Deployment Next() {
        if(File.Exists(Village.Record)) throw new IOException("Cleanup is still pending.");
        Original();
        requireClosed();
        return new Deployment(exe,solo,Guid.NewGuid().ToString("N"),requireClosed);
    }
    internal string Saved(string role) => Combine(Stage,role,"Witchfire","Saved");
    internal void Signal(string role,string name) {
        string file=Combine(Saved(role),name+".local");
        Guard.Direct(file);
        File.Copy(marker,file);
    }
    internal void Original() => Guard.VerifySnapshot(solo,original);

    static bool Running(int allowed=0) {
        foreach (var process in Process.GetProcesses()) {
            using (process) {
                if (process.Id!=allowed && process.ProcessName.StartsWith("Witchfire",StringComparison.OrdinalIgnoreCase))
                    return true;
            }
        }
        return false;
    }
    internal static void Quiet(int allowed=0) {
        if (Running(allowed)) throw new IOException("Close Witchfire before continuing.");
    }
    internal void Prepare(Dictionary<string,string> profiles,string revision,NativeLink.World world=NativeLink.World.Coast) {
        requireClosed();
        Guard.CheckLoaderSpace(bin);
        if (File.Exists(Village.Record) || Directory.Exists(Stage)) throw new IOException("Occupied session. Check recovery.");
        if (Village.VerifyFiles()!=revision) throw new IOException("The client changed. Reopen Play.cmd.");
        Directory.CreateDirectory(Stage);
        Guard.Snapshot(solo,original);
        Original();
        File.WriteAllText(Combine(Stage,"client.txt"),Guard.Build+" "+revision[..12]);
        File.WriteAllText(marker,Token);
        string scripts=Combine(payload,"Mods","WitchfireParty","Scripts");
        Directory.CreateDirectory(scripts);
        using (var input=File.OpenRead(Village.Archive)) {
            if (Convert.ToHexString(SHA256.HashData(input))!=Village.LoaderHash) throw new IOException("UE4SS ZIP changed.");
            input.Position=0;
            using var zip=new ZipArchive(input,ZipArchiveMode.Read);
            foreach (var file in new[]{"dwmapi.dll","ue4ss/UE4SS.dll","ue4ss/UE4SS-settings.ini","ue4ss/LICENSE",
                "ue4ss/Mods/shared/UEHelpers/UEHelpers.lua","ue4ss/UE4SS_SDK_Backends/UE4SS.json"}) {
                string dest=Combine(Stage,file);
                Guard.Direct(dest);
                Directory.CreateDirectory(GetDirectoryName(dest));
                zip.GetEntry(file).ExtractToFile(dest);
            }
        }
        string cfg=Combine(payload,"UE4SS-settings.ini");
        string text=Regex.Replace(File.ReadAllText(cfg),@"(?m)^MajorVersion = *","MajorVersion = 4");
        text=Regex.Replace(text,@"(?m)^MinorVersion = *","MinorVersion = 27").Replace("EnableDumping = 1","EnableDumping = 0");
        text=Regex.Replace(text,@"(?m)^(Hook(?:ProcessInternal|ProcessLocalScriptFunction|UObjectProcessEvent|BeginPlay|EndPlay|AActorTick|GameViewportClientTick|LoadMap|InitGameState|CallFunctionByNameWithArguments|LocalPlayerExec|ProcessConsoleExec|UStructLink)) += 1","$1 = 0");
        File.WriteAllText(cfg,text);
        File.WriteAllText(Combine(payload,"Mods","mods.txt"),"WitchfireParty : 1");
        foreach (var file in BuildData.Scripts) {
            string dest=Combine(scripts,file=="src/NativePlay.lua" ? "main.lua" : GetFileName(file));
            File.Copy(Combine(Village.Root,file),dest);
        }
        string destination=world switch {
            NativeLink.World.Home => "Base", NativeLink.World.Outskirts => "Prologue",
            NativeLink.World.Island => "Tower", NativeLink.World.Coast => "Village",
            _ => throw new IOException("Unsupported campaign map.")
        };
        string exercise="";
#if TRIAL_WINDOWS
        if(world==NativeLink.World.Home && profiles.Count==2 &&
            Environment.GetEnvironmentVariable("WITCHFIRE_TRIAL_SHORTCUTS")=="1")
            exercise="shortcuts=true,";
#endif
        File.WriteAllText(Combine(scripts,"NativeRoutes.lua"),
            "return {"+exercise+"level=\""+destination+"\",Base=\"/Game/Maps/Base/Persistent_Base\",Village=\"/Game/Maps/Village/Persistent_Village\",Tower=\"/Game/Maps/Tower/Persistent_Tower\",Prologue=\"/Game/Maps/Prologue/Persistent_Prologue\"}");
        File.WriteAllText(Combine(payload,"party.owner"),Token);
        foreach (var (role,source) in profiles) Profile(role,source,profiles.Count==2);
        Original();
    }
    void Profile(string role,string source,bool local) {
        if (role is not ("Host" or "Guest" or "Base")) throw new IOException("Unexpected role");
        string folder=Saved(role), saves=Combine(folder,"SaveGames"), cfg=Combine(folder,"Config","WindowsNoEditor");
        Guard.Direct(cfg);
        if (Directory.Exists(Combine(Stage,role))) throw new IOException("Used profile. Existing files preserved.");
        Directory.CreateDirectory(cfg);
        Guard.Snapshot(source,saves);
        Guard.VerifySnapshot(source,saves);
        if (Characters.Id(source)!=Characters.Id(saves)) throw new IOException("Character mismatch.");
        int second=role=="Host" ? Characters.Secondary(source) : 0;
        if(second>0) {
            Characters.DeferSecondary(source,saves);
            Signal(role,"deferred"+second);
        }
        var settings=new List<string>{
            "[/Script/EngineSettings.GameMapsSettings]","LocalMapOptions="+(role=="Host" ? "?listen" : ""),
            "[/Script/Engine.GameEngine]","!NetDriverDefinitions=ClearArray",
            "+NetDriverDefinitions=(DefName=\"GameNetDriver\",DriverClassName=\"OnlineSubsystemUtils.IpNetDriver\",DriverClassNameFallback=\"OnlineSubsystemUtils.IpNetDriver\")",
            "[OnlineSubsystem]","DefaultPlatformService=NULL","[OnlineSubsystemSteam]","bEnabled=false"};
        var prefs=new List<string>{"[/Script/Astro2.DimensionGameUserSettings]","bAnalyticsEnabled=False","bAnalyticsPromptDisplayed=True"};
        if (local) {
            settings.AddRange(new[]{"[SystemSettings]","r.ShadowQuality=0","r.Streaming.MipBias=2","r.Streaming.PoolSize=768",
                "r.SSR.Quality=0","r.MotionBlurQuality=0","foliage.DensityScale=0.3","grass.DensityScale=0.3","t.MaxFPS=30"});
            prefs.AddRange(new[]{"FPSLimit=30.000000","bFPSLimitEnabled=True"});
        }
        File.WriteAllLines(Combine(cfg,"Engine.ini"),settings);
        File.WriteAllLines(Combine(cfg,"GameUserSettings.ini"),prefs);
    }

    internal bool HasRecord => File.Exists(Village.Record) && File.ReadAllText(Village.Record)==Token;
    internal void Install() {
        requireClosed();
        Guard.CheckLoaderSpace(bin);
        Original();
        File.Copy(marker,Village.Record);
        Guard.Snapshot(payload,loader);
        Guard.VerifySnapshot(payload,loader);
        string dll=Combine(Stage,"dwmapi.dll");
        Guard.Stage(dll,Guard.Hash(dll),proxy,receipt);
    }
    static IEnumerable<string> Tree(string folder) {
        Guard.Direct(folder);
        foreach (var path in Directory.GetFileSystemEntries(folder)) {
            Guard.Direct(path);
            if (Directory.Exists(path)) {
                foreach (var file in Tree(path)) yield return file;
            } else yield return path;
        }
    }
    // Steam and the extracted launcher can be on different drives. Move
    // individual files without replacement there. Keep the ownership marker
    // until last so an interrupted move can resume into a fresh archive.
    internal static void MoveContents(string source,string destination,string owner) {
        Guard.Direct(source);
        Guard.Direct(destination);
        if (Directory.Exists(destination) || File.Exists(destination))
            throw new IOException("Recovery folder occupied. Existing files preserved.");
        Directory.CreateDirectory(destination);
        foreach (var item in Directory.GetFileSystemEntries(source)
                .OrderBy(p=>p.Equals(owner,StringComparison.OrdinalIgnoreCase))) {
            Guard.Direct(item);
            string target=Combine(destination,GetFileName(item));
            Guard.Direct(target);
            if (Directory.Exists(item)) MoveContents(item,target,owner);
            else {
                string hash=Guard.Hash(item);
                File.Move(item,target);
                if (File.Exists(item) || Guard.Hash(target)!=hash)
                    throw new IOException("Could not verify the returned loader. Keep both folders.");
            }
        }
        Directory.Delete(source,false);
    }
    internal void Recover() {
        requireClosed();
        Guard.Direct(Village.Record);
        Guard.Direct(marker);
        Guard.Direct(owned);
        Guard.Direct(receipt);
        Guard.Direct(proxy);
        if (!HasRecord || !File.Exists(marker) || File.ReadAllText(marker)!=Token)
            throw new IOException("Unexpected session ownership. Files preserved.");
        if (Directory.Exists(loader)) {
            if (!File.Exists(owned) || File.ReadAllText(owned)!=Token) throw new IOException("Loader ownership changed. Files preserved.");
            foreach (var file in Tree(loader)) Guard.Direct(file);
            string returned=Combine(Stage,"returned");
            Guard.Direct(returned);
            if (Directory.Exists(returned) || File.Exists(returned)) throw new IOException("Recovery folder already occupied.");
            Guard.Cleanup(proxy,receipt);
            if (File.Exists(proxy)) throw new IOException("Unclaimed proxy preserved.");
            if (string.Equals(GetPathRoot(loader),GetPathRoot(returned),StringComparison.OrdinalIgnoreCase))
                Directory.Move(loader,returned);
            else {
                string temp=Combine(Stage,"returning-"+Guid.NewGuid().ToString("N"));
                MoveContents(loader,temp,owned);
                Directory.Move(temp,returned);
            }
        }
        Guard.CheckLoaderSpace(bin);
        Original();
        File.Delete(Village.Record);
        Console.WriteLine("Temporary loader removed. Solo files verified unchanged.");
    }
    internal Process Start(string role,int relay,bool local,Process host) {
        string root=Combine(Stage,role);
        Guard.Direct(Saved(role));
        Original();
        if (host!=null && (!local || role!="Guest" || host.HasExited)) throw new IOException("Local host unavailable.");
        Quiet(host?.Id ?? 0);
        foreach (var file in Tree(payload)) {
            string live=Combine(loader,GetRelativePath(payload,file));
            Guard.Direct(live);
            if (Guard.Hash(live)!=Guard.Hash(file)) throw new IOException("Loader changed. Keep the folder for recovery.");
        }
        if (Guard.Hash(proxy)!=Guard.Hash(Combine(Stage,"dwmapi.dll"))) throw new IOException("Unexpected proxy file.");
        var start=new ProcessStartInfo(exe) { WorkingDirectory=bin, UseShellExecute=false };
        // Witchfire expects the quotes to surround the value only.
        start.Arguments="-UserDir=\""+Combine(root,"Witchfire")+"\" -nosplash -MULTIHOME=127.0.0.1";
        if (local) start.Arguments+=" -windowed -ResX=840 -ResY=480 -unattended -NoSound";
        if (role=="Host") start.Arguments+=" -port=17777";
        start.Environment["LOCALAPPDATA"]=root;
        start.Environment["WITCHFIRE_PARTY"]=Token;
        start.Environment["WITCHFIRE_NATIVE"]=role.ToLowerInvariant();
        start.Environment["SteamAppId"]=start.Environment["SteamGameId"]="3156770";
        start.Environment["WITCHFIRE_RELAY"]=relay.ToString();
#if TRIAL_WINDOWS
        var surface=Environment.GetEnvironmentVariable("WITCHFIRE_TRIAL_DESKTOP");
        if(local && !string.IsNullOrEmpty(surface)) {
            if(surface!=TrialWindow.Current()) throw new IOException("Missing isolated test desktop");
            start.Arguments+=" -NoMouseCapture";
            return TrialWindow.Start(start,surface,null);
        }
#endif
        return Process.Start(start) ?? throw new IOException("Witchfire could not start.");
    }
    internal void Stop(IEnumerable<Process> active) {
        var timer=Stopwatch.StartNew();
        var requested=new HashSet<int>();
        while (active.Any(p=>!p.HasExited) && timer.Elapsed.TotalSeconds<180) {
            foreach (var p in active) {
                if (p.HasExited || requested.Contains(p.Id)) continue;
                p.Refresh();
                try {
                    if (p.MainModule.FileName.Equals(exe,StringComparison.OrdinalIgnoreCase) && WindowWatch.RequestClose(p.Id))
                        requested.Add(p.Id);
                } catch (Exception) when (p.HasExited) { }
            }
            Thread.Sleep(300);
        }
        if (active.Any(p=>!p.HasExited)) throw new IOException("Exit Witchfire normally and choose R.");
        for (int i=0; i<100 && Running(); i++) Thread.Sleep(200);
    }
    internal void CheckExit(string role,int exit) {
        Console.WriteLine($"{role} exited with code {exit}.");
        if (exit!=0 || Tree(Saved(role)).Any(p=>GetFileName(p)=="CrashContext.runtime-xml"))
            throw new IOException(role+" did not exit cleanly. Original character preserved.");
    }
}
