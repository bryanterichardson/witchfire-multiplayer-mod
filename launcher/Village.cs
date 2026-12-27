using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Net.NetworkInformation;
using System.Reflection;
using System.Text;
using System.Text.RegularExpressions;
using System.Security.Cryptography;
using Microsoft.Win32;

namespace WitchfireCoop;

internal static class Village {
    internal static readonly string Root = Path.TrimEndingDirectorySeparator(AppContext.BaseDirectory);
    internal static readonly string Lab = Path.Combine(Root,"work","lab");
    internal static readonly string Record = Path.Combine(Lab,"deployed.txt");
    internal static readonly string Preset = Path.Combine(Root,"starter.json");
    internal static readonly string Archive = Path.Combine(Root,"downloads","UE4SS_v4.0.0.zip");
    internal const string LoaderHash = "251AD0D1381A241750E036F5918CBF2B5D7EC58EBC608CB2DD09D459D0C81E45";
    internal static readonly Roster Personal = new(Path.Combine(Root,"profiles","native-starter"));
    static string Store => Personal.Selected;
    internal static volatile bool Cancelled;

    static int Main(string[] args) {
        try {
            Guard.Direct(Root);
            Directory.SetCurrentDirectory(Root);
            Console.CancelKeyPress += (_,e) => { e.Cancel=true; Cancelled=true; };
            string mode = args.Length == 0 ? "menu" : args[0].ToLowerInvariant();
            if (mode == "menu") { Menu(); return 0; }
            int limit = 0;
            if (mode == "local" && (args.Length != 2 || !int.TryParse(args[1],out limit) || limit is < 15 or > 3600))
                throw new ArgumentException("Specify 15 to 3600 seconds for the two-window local rehearsal.");
            Run(mode,limit);
            return 0;
        } catch (OperationCanceledException) {
            Console.WriteLine("Cancelled.");
            return 0;
        } catch (Exception ex) {
            Console.WriteLine("Could not continue. " + ex.Message);
            return 1;
        }
    }

    static void Menu() {
        Console.WriteLine($"WITCHFIRE    /    Two-player co-op    v{BuildData.Version}");
        Console.WriteLine("Open Steam on both PCs and leave Witchfire closed.");
        Console.WriteLine("Meet at the Hermitorium. Choose expeditions there. Kill rewards are shared.");
        while (true) {
            Cancelled = false;
            Console.WriteLine();
            bool pending = File.Exists(Record);
            if (pending) {
                Console.WriteLine("A previous session needs cleanup. Close Witchfire first.");
                Console.WriteLine("  R   Recover     Q   Quit");
            } else {
                Console.WriteLine("  H   Host a campaign     Invite one Steam friend");
                Console.WriteLine("  J   Join a friend       Enter their code");
                Console.WriteLine("  B   Visit the Hermitorium alone with your co-op character");
                if(!Path.Exists(Path.Combine(Root,"profiles")))
                    Console.WriteLine("  I   Copy my co-op characters from v0.2.1, v0.3.0 or v0.4.0");
                Console.WriteLine("\n  C   Check game and character     R   Recover files     Q   Quit");
            }
            Console.Write("Choose a letter  ");
            string choice = Console.ReadLine()?.Trim().ToUpperInvariant();
            if (choice is null or "Q" or "QUIT" or "EXIT") return;
            if (choice == "") continue;
            string action = choice switch {
                "H" or "HOST" or "3" => "host", "J" or "JOIN" or "4" => "join",
                "B" or "BASE" => "base", "I" or "IMPORT" => "import",
                "C" or "CHECK" or "1" => "check", "R" or "RECOVER" or "5" => "recover", _ => null };
            if (pending && action != "recover") { Console.WriteLine("Recover this session first with R."); continue; }
            if (action == null) { Console.WriteLine("Choose one of the letters shown above."); continue; }
            try {
                // A Steam session and its threads belong to one command. Keep the
                // interactive parent alive through retries, cancellations and errors.
                if (Console.IsInputRedirected) Run(action,0);
                else {
                    var start = new ProcessStartInfo(Environment.ProcessPath) { UseShellExecute=false };
                    start.ArgumentList.Add(Assembly.GetExecutingAssembly().Location);
                    start.ArgumentList.Add(action);
                    using var child = Process.Start(start);
                    child.WaitForExit();
                    if (child.ExitCode is not (0 or 1)) Console.WriteLine("The command closed unexpectedly. Check for recovery below.");
                }
            } catch (OperationCanceledException) { Console.WriteLine("Cancelled."); }
              catch (Exception ex) { Console.WriteLine("Could not continue. " + ex.Message); }
        }
    }

    // Check the bundled data before creating a character or touching Steam.
    internal static string VerifyFiles() {
        Guard.Direct(Archive);
        Guard.Direct(Preset);
        if (!File.Exists(Archive) || Guard.Hash(Archive) != LoaderHash)
            throw new IOException("Missing or damaged UE4SS ZIP. Extract the full release again.");
        if (Guard.Hash(Preset) != BuildData.PresetHash || Guard.Revision(Root,BuildData.Scripts) != BuildData.ScriptHash)
            throw new IOException("Client files differ. Extract the whole package into a new folder.");
        return Guard.Hash(Assembly.GetExecutingAssembly().Location);
    }
    static void Run(string mode,int limit) {
        if (mode is not ("check" or "recover" or "host" or "join" or "setup" or "local" or "verify" or "base" or "import"))
            throw new ArgumentException("Unknown command.");
        Guard.Direct(Record);
        if (mode == "verify") {
            Console.WriteLine("Verified co-op v" + BuildData.Version + "   /   Native client " + VerifyFiles()[..12]);
            return;
        }
        if (mode == "setup") {
            VerifyFiles();
            Characters.Get(Store,Preset,true);
            Console.WriteLine("Your co-op character is ready.");
            return;
        }
        if (File.Exists(Record) && mode != "recover") throw new IOException("Choose R to recover first.");
        if (mode == "import") {
            VerifyFiles();
            RosterCopy.Prompt();
            return;
        }
        if (mode == "join") {
            Console.Write("Private code from your friend (Enter to go back)  ");
            string code = Console.ReadLine()?.Trim();
            if (string.IsNullOrEmpty(code) || code.Equals("q",StringComparison.OrdinalIgnoreCase)) return;
            if (PartyCode.Lookup(code)==0) throw new IOException("Check the seven characters in the code, then choose J to try again.");
            Play(mode,code,limit);
        } else Play(mode,null,limit);
    }

    static void Play(string mode,string code,int limit,bool share=false,bool island=false) {
        string apps = FindSteamApps();
        string exe = Guard.Check(apps);
        Deployment.Quiet();
        string solo = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"Witchfire","Saved");
        string expected = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile),"AppData","Local","Witchfire","Saved");
        if (!solo.Equals(expected,StringComparison.OrdinalIgnoreCase)) throw new IOException("Cannot confirm the solo profile location.");
        Guard.Direct(solo);
        if (mode=="recover" && File.Exists(Record)) {
            new Deployment(exe,solo,File.ReadAllText(Record)).Recover();
            return;
        }
        Guard.CheckLoaderSpace(Path.GetDirectoryName(exe));
        if (mode=="recover") { Console.WriteLine("Nothing to recover."); return; }
        string revision = VerifyFiles();
        SteamApi.CheckLibrary(apps);
        Console.WriteLine($"Witchfire build {Guard.Build}   /   Co-op v{BuildData.Version}   /   Native client {revision[..12]}");
        if (mode=="check") {
            string selected = Characters.Get(Store,Preset,false);
            Console.WriteLine("Game, loader, Steam library and native files verified. Networking has not started.");
            Console.WriteLine(selected!=null ? CoopRevision.Describe(selected) : "Host or Join will create your co-op character automatically.");
            return;
        }
        if (Console.IsInputRedirected && mode!="local") throw new IOException("Open Play.cmd in an interactive window to play.");
        if (Process.GetProcessesByName("steam").Length==0) throw new IOException("Open Steam first and sign in.");
        if ((mode=="host" || mode=="local") && IPGlobalProperties.GetIPGlobalProperties().GetActiveUdpListeners().Any(p=>p.Port==17777))
            throw new IOException("Local game port 17777 is in use.");
        var stage = new Deployment(exe,solo,Guid.NewGuid().ToString("N"));
        var profiles = new Dictionary<string,string>();
        bool trialBase=false;
#if TRIAL_WINDOWS
        trialBase=mode=="local" && Environment.GetEnvironmentVariable("WITCHFIRE_TRIAL_BASE")=="1";
#endif
        if (mode=="base") {
            Hermitorium.Run(stage,Store,Preset,revision,false);
            return;
        }
        if (mode=="local") {
            string rehearsal=stage.Token;
            string template=Preset;
#if TRIAL_WINDOWS
            string prior=Environment.GetEnvironmentVariable("WITCHFIRE_TRIAL_PRIOR");
            if(!string.IsNullOrEmpty(prior)) {
                if(!Guid.TryParseExact(prior,"N",out var key) || key.ToString("N")!=prior)
                    throw new IOException("Invalid rehearsal ID.");
                var path=Path.Combine(Lab,prior,"returned","party.owner");
                Guard.Direct(path);
                if(File.ReadAllText(path)!=prior) throw new IOException("Incomplete earlier rehearsal.");
                rehearsal=prior;
            }
#endif
            if(trialBase) {
#if TRIAL_WINDOWS
                if(Environment.GetEnvironmentVariable("WITCHFIRE_TRIAL_LEVEL")=="1") {
                    if(rehearsal!=stage.Token) throw new IOException("Start the level trial with new characters.");
                    string root=Path.Combine(Root,"work","quick-"+rehearsal);
                    string file=TrialProfile.Fund(root,Preset);
                    Hermitorium.Run(stage,Path.Combine(root,"Guest"),file,revision,true);
                    return;
                }
#endif
                Hermitorium.Run(stage,Path.Combine(Root,"work","quick-"+rehearsal,"Host"),
                    rehearsal==stage.Token ? Preset : null,revision,true);
                return;
            }
#if TRIAL_WINDOWS
            if(Environment.GetEnvironmentVariable("WITCHFIRE_TRIAL_EQUIPMENT")=="1") {
                if(rehearsal!=stage.Token) throw new IOException("Use an empty equipment rehearsal.");
                TrialProfile.EquipPair(Path.Combine(Root,"work","quick-"+rehearsal),Preset,
                    Environment.GetEnvironmentVariable("WITCHFIRE_TRIAL_REVERSE")=="1");
            }
            if(Environment.GetEnvironmentVariable("WITCHFIRE_TRIAL_LEVEL")=="paired") {
                if(rehearsal!=stage.Token) throw new IOException("Start with disposable characters.");
                template=TrialProfile.Fund(Path.Combine(Root,"work","quick-"+rehearsal),Preset,true);
            }
            island=Environment.GetEnvironmentVariable("WITCHFIRE_TRIAL_ISLAND")=="1";
            share=Environment.GetEnvironmentVariable("WITCHFIRE_TRIAL_SHARE")=="1";
            string source=Environment.GetEnvironmentVariable("WITCHFIRE_TRIAL_LEVEL_SOURCE");
            if(!string.IsNullOrEmpty(source)) {
                if(rehearsal!=stage.Token) throw new IOException("Use a fresh paired test.");
                TrialProfile.ReopenLevel(source,Path.Combine(Root,"work","quick-"+rehearsal));
            }
#endif
            foreach (string role in new[]{"Host","Guest"})
                profiles[role]=Characters.Get(Path.Combine(Root,"work","quick-"+rehearsal,role),template,rehearsal==stage.Token)
                    ?? throw new IOException("Missing earlier rehearsal.");
            if (Characters.Id(profiles["Host"])==Characters.Id(profiles["Guest"])) throw new IOException("Duplicate local identities.");
        } else {
            profiles[mode=="host" ? "Host" : "Guest"]=Characters.Get(Store,Preset,true);
            Console.WriteLine("Your starting build is Forsaken. Use F4 at home to choose a character for the next expedition.");
        }
        if(mode!="local") Console.WriteLine(CoopRevision.Describe(profiles[mode=="host" ? "Host" : "Guest"]));
        if(mode!="local" && !Characters.ReadyForParty(profiles.Values.Single()))
            throw new IOException("Choose B to edit your character. Keep the starting hand cannon in slot one. Slot two can hold a common Light or Heavy hand cannon, Medium Shotgun or Heavy Auto Rifle. Leave the demonic slot empty and save with F7.");
        bool campaign=mode!="local";
#if TRIAL_WINDOWS
        if(mode=="local") campaign=Environment.GetEnvironmentVariable("WITCHFIRE_TRIAL_CAMPAIGN")=="1";
#endif
        new Expedition(stage,profiles,limit,share,island,campaign).Run(apps,revision,code);
    }

    static string FindSteamApps() {
        var found = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        var roots = new[]{Registry.GetValue(@"HKEY_CURRENT_USER\Software\Valve\Steam","SteamPath",null) as string,
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86),"Steam")};
        string Add(string root) {
            if (string.IsNullOrEmpty(root) || !Regex.IsMatch(root,@"^[A-Za-z]:[\\/]")) return null;
            var drive = new DriveInfo(root[..3]);
            if (!drive.IsReady || drive.DriveType is not (DriveType.Fixed or DriveType.Removable)) return null;
            string apps=Path.GetFullPath(Path.Combine(root,"steamapps"));
            if (File.Exists(Path.Combine(apps,"appmanifest_3156770.acf"))) found.Add(apps);
            return apps;
        }
        foreach (string root in roots) {
            string apps = Add(root);
            if (apps==null) continue;
            string file=Path.Combine(apps,"libraryfolders.vdf");
            if (!File.Exists(file)) continue;
            foreach (string line in File.ReadLines(file)) {
                var match=Regex.Match(line,"^\\s*\"path\"\\s+\"([^\"]+)\"\\s*$");
                if (match.Success) Add(match.Groups[1].Value.Replace(@"\\",@"\"));
            }
        }
        if (found.Count!=1) throw new IOException(found.Count==0 ? "Witchfire was not found. Check your Steam installation." : "Multiple Witchfire installations found.");
        return found.Single();
    }
}
