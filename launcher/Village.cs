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
    static readonly string Store = Path.Combine(Root,"profiles","native-starter");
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
        Console.WriteLine("WITCHFIRE    /    Village co-op");
        Console.WriteLine("Open Steam on both PCs and leave Witchfire closed.");
        Console.WriteLine("Your co-op character and gear are set up automatically. Visits save no progress.");
        while (true) {
            Cancelled = false;
            Console.WriteLine();
            bool pending = File.Exists(Record);
            if (pending) {
                Console.WriteLine("A previous session needs cleanup. Close Witchfire first.");
                Console.WriteLine("  R   Recover     Q   Quit");
            } else {
                Console.WriteLine("  H   Host a friend       Get a private code");
                Console.WriteLine("  J   Join a friend       Enter their code");
                Console.WriteLine("\n  C   Check installation     R   Recover     Q   Quit");
            }
            Console.Write("Choose a letter  ");
            string choice = Console.ReadLine()?.Trim().ToUpperInvariant();
            if (choice is null or "Q" or "QUIT" or "EXIT") return;
            if (choice == "") continue;
            string action = choice switch {
                "H" or "HOST" or "3" => "host", "J" or "JOIN" or "4" => "join",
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
        if (mode is not ("check" or "recover" or "host" or "join" or "setup" or "local" or "verify"))
            throw new ArgumentException("Unknown command.");
        Guard.Direct(Record);
        if (mode == "verify") {
            Console.WriteLine("Verified private client " + VerifyFiles()[..12]);
            return;
        }
        if (mode == "setup") {
            VerifyFiles();
            Characters.Get(Store,Preset,true);
            Console.WriteLine("Your co-op character is ready.");
            return;
        }
        if (File.Exists(Record) && mode != "recover") throw new IOException("Choose R to recover first.");
        if (mode == "join") {
            Console.Write("Private code from your friend (Enter to go back)  ");
            string code = Console.ReadLine()?.Trim();
            if (string.IsNullOrEmpty(code) || code.Equals("q",StringComparison.OrdinalIgnoreCase)) return;
            if (PartyCode.Lookup(code)==0) throw new IOException("Check the seven characters in the code, then choose J to try again.");
            Play(mode,code,limit);
        } else Play(mode,null,limit);
    }

    static void Play(string mode,string code,int limit) {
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
        Console.WriteLine($"Witchfire build {Guard.Build}   /   Native client {revision[..12]}");
        if (mode=="check") {
            bool ready = Characters.Get(Store,Preset,false)!=null;
            Console.WriteLine("Game, loader, Steam library and native files verified. Networking has not started.");
            Console.WriteLine(ready ? "Your co-op character is ready." : "Host or Join will create your co-op character automatically.");
            return;
        }
        if (Console.IsInputRedirected && mode!="local") throw new IOException("Open Play.cmd in an interactive window to play.");
        if (Process.GetProcessesByName("steam").Length==0) throw new IOException("Open Steam first and sign in.");
        if (mode!="join" && IPGlobalProperties.GetIPGlobalProperties().GetActiveUdpListeners().Any(p=>p.Port==17777))
            throw new IOException("Local game port 17777 is in use.");
        var stage = new Deployment(exe,solo,Guid.NewGuid().ToString("N"));
        var profiles = new Dictionary<string,string>();
        if (mode=="local") {
            foreach (string role in new[]{"Host","Guest"})
                profiles[role]=Characters.Get(Path.Combine(Root,"work","quick-"+stage.Token,role),Preset,true);
            if (Characters.Id(profiles["Host"])==Characters.Id(profiles["Guest"])) throw new IOException("Duplicate local identities.");
        } else {
            profiles[mode=="host" ? "Host" : "Guest"]=Characters.Get(Store,Preset,true);
            Console.WriteLine("Your co-op character is ready. Your solo character stays separate.");
        }
        new Expedition(stage,profiles,limit).Run(apps,revision,code);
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
