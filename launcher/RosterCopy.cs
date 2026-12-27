using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using static System.IO.Path;

namespace WitchfireCoop;

// Only read selected revisions from known private packages. The game,
// previous launcher and any programs in the source folder never run here.
internal sealed class RosterCopy {
    readonly record struct Entry(int Slot,string Folder,string Id,string Hash,string Description);
    readonly List<Entry> entries=new();
    readonly int active;
    readonly string source;
    internal IEnumerable<string> Preview => entries.Select(e =>
        $"Slot {e.Slot}{(active==e.Slot ? " (selected)" : "")}   {e.Description}");

    static string Header(string folder) {
        var file=Combine(folder,"Village.dll");
        var version=Combine(folder,"VERSION.txt");
        var starter=Combine(folder,"starter.json");
        foreach(var item in new[]{file,version,starter}) Guard.Direct(item);
        if(!File.Exists(file) || !File.Exists(version) || !File.Exists(starter) ||
           new FileInfo(file).Length is not (135168 or 147968 or 157184) ||
           new FileInfo(version).Length!=5 || new FileInfo(starter).Length!=3292 ||
           Guard.Hash(starter)!=BuildData.PresetHash)
            throw new IOException("Choose the extracted v0.2.1, v0.3.0 or v0.4.0 folder that contains Play.cmd.");
        string name=File.ReadAllText(version);
        if((name=="0.2.1" && Guard.Hash(file)=="48A1EDC9380D752F340464146A3AAAAF7196DA949D060FC17264CB38DDB97420") ||
           (name=="0.3.0" && Guard.Hash(file)=="AC723923F054CB674A392637D379399A79BB80C5DEFC501B3D80E3E7CDBB8823") ||
           (name=="0.4.0" && Guard.Hash(file)=="CF33CC7253F59E3E52A9F62A9407055C24C613A8D61DB9EBFB07800116E0F0FD"))
            return name;
        throw new IOException("Unrecognized source build. Keep your original folder.");
    }

    static void Closed(string folder) {
        var record=Combine(folder,"work","lab","deployed.txt");
        Guard.Direct(record);
        if(Path.Exists(record)) throw new IOException("Recover the unfinished session in its original folder first.");
    }
    static void Separate(string from,string to) {
        Guard.Direct(from);
        Guard.Direct(to);
        if((from+DirectorySeparatorChar).StartsWith(to+DirectorySeparatorChar,StringComparison.OrdinalIgnoreCase) ||
           (to+DirectorySeparatorChar).StartsWith(from+DirectorySeparatorChar,StringComparison.OrdinalIgnoreCase))
            throw new IOException("Use separate extracted folders.");
        var target=Combine(to,"profiles");
        Guard.Direct(target);
        if(Path.Exists(target)) throw new IOException("This folder already has a roster. Use a fresh extraction.");
        Closed(from);
        Closed(to);
    }
    internal static string SourceFolder(string input) {
        string path=input.Trim().Trim('"');
        if(!IsPathFullyQualified(path) || path.Length<3 || !char.IsAsciiLetter(path[0]) ||
           path[1]!=':' || path.AsSpan(2).Contains(':') ||
           new DriveInfo(GetPathRoot(path)).DriveType!=DriveType.Fixed)
            throw new IOException("Use a full folder path on a local drive.");
        string full=TrimEndingDirectorySeparator(GetFullPath(path));
        if(GetFileName(full).Equals("Play.cmd",StringComparison.OrdinalIgnoreCase)) full=GetDirectoryName(full);
        Guard.Direct(full);
        string solo=Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"Witchfire");
        if((full+DirectorySeparatorChar).StartsWith(solo+DirectorySeparatorChar,StringComparison.OrdinalIgnoreCase))
            throw new IOException("Use the old co-op launcher folder. Solo profiles cannot be copied.");
        return full;
    }
    internal static void Prompt() {
        Deployment.Quiet();
        Console.WriteLine("Close the old launcher. Copy only your own local co-op characters.");
        Console.Write("Paste the old folder path or drag its Play.cmd here (Enter to cancel)  ");
        string input=Console.ReadLine();
        if(string.IsNullOrWhiteSpace(input)) return;
        var from=SourceFolder(input);
        Separate(from,Village.Root);
        string version=Header(from);
        var copy=new RosterCopy(from);
        Console.WriteLine("From v"+version+"   "+from);
        foreach(var line in copy.Preview) Console.WriteLine(line);
        Console.Write("Copy these characters here? Y to copy, Enter to cancel  ");
        if(!"Y".Equals(Console.ReadLine()?.Trim(),StringComparison.OrdinalIgnoreCase)) return;
        Deployment.Quiet();
        if(Village.Cancelled || Header(from)!=version) throw new IOException("Copy cancelled. The old roster was kept.");
        copy.Publish(Village.Root);
        Console.WriteLine("Characters copied. The two folders now save separately. Choose C to check your character.");
    }

    internal RosterCopy(string folder) {
        source=folder;
        Closed(source);
        var roster=new Roster(Combine(source,"profiles","native-starter"));
        active=roster.Active;
        for(int slot=1;slot<=3;slot++) {
            string store=roster.Store(slot);
            var index=Combine(store,"current.txt");
            Guard.Direct(index);
            if(File.Exists(store) || Directory.Exists(index) || File.Exists(index) && new FileInfo(index).Length!=32)
                throw new IOException("Invalid co-op selection.");
            string dir=Characters.Get(store,null,false);
            if(dir==null) continue;
            var id=Characters.Id(dir);
            if(entries.Any(e=>StringComparer.OrdinalIgnoreCase.Equals(id,e.Id)) || !Characters.ReadyForParty(dir))
                throw new IOException("Duplicate character or unsupported equipment. Check the old roster.");
            entries.Add(new Entry(slot,dir,id,Guard.Hash(Combine(dir,"Slot_0.json")),CoopRevision.Describe(dir)));
        }
        if(!entries.Any(e=>e.Slot==active)) throw new IOException("No selected co-op character. Check the old folder.");
    }

    void Verify(string root,bool original) {
        var check=new RosterCopy(root);
        if(check.active!=active || entries.Count!=check.entries.Count ||
           entries.Any(e=>!check.entries.Any(copy=>e.Slot==copy.Slot && e.Id==copy.Id && e.Hash==copy.Hash &&
               (!original || e.Folder==copy.Folder))))
            throw new IOException("Roster changed during copy. Keep your original folder.");
    }

    // Stage beside the target on the same drive. Only the final directory
    // rename exposes the roster. A cancelled or interrupted copy cannot
    // publish just one character or replace a selection made meanwhile.
    internal void Publish(string root) {
        Separate(source,root);
        Verify(source,true);
        string scratch=Combine(root,"work","copy-"+Guid.NewGuid().ToString("N"));
        string staged=Combine(scratch,"profiles"), final=Combine(root,"profiles");
        Guard.Direct(staged);
        if(Path.Exists(scratch)) throw new IOException("Copy folder occupied.");
        Directory.CreateDirectory(staged);
        var roster=new Roster(Combine(staged,"native-starter"));
        foreach(var entry in entries) {
            var store=roster.Store(entry.Slot);
            var key=Guid.NewGuid().ToString("N");
            string dir=Combine(store,key);
            Guard.Direct(dir);
            Directory.CreateDirectory(dir);
            var original=Combine(entry.Folder,"Slot_0.json");
            var file=Combine(dir,"Slot_0.json");
            Guard.Direct(original);
            Guard.Direct(file);
            using(var input=File.OpenRead(original))
            using(var output=new FileStream(file,FileMode.CreateNew,FileAccess.Write,FileShare.None)) {
                if(input.Length is 0 or >33554432) throw new IOException("Unexpected co-op save size.");
                input.CopyTo(output);
                output.Flush(true);
            }
            WriteSelection(Combine(store,"current.txt"),key);
        }
        WriteSelection(roster.Store(1)+".character",active.ToString(System.Globalization.CultureInfo.InvariantCulture));
        Verify(scratch,false);
        Verify(source,true);
        Separate(source,root);
        Guard.Direct(staged);
        if(Village.Cancelled) throw new OperationCanceledException();
        Directory.Move(staged,final);
    }
    static void WriteSelection(string path,string value) {
        Guard.Direct(path);
        using var output=new FileStream(path,FileMode.CreateNew,FileAccess.Write,FileShare.None);
        output.Write(System.Text.Encoding.ASCII.GetBytes(value));
        output.Flush(true);
    }
}
