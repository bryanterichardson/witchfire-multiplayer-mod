using System;
using System.IO;
using System.Text;
using static System.IO.Path;

namespace WitchfireCoop;

// All choices belong to the local computer. The first slot uses the
// v0.1.0 store. Neither a filename nor a selection travels over Steam.
internal sealed class Roster {
    readonly string first, pointer;
    internal Roster(string starter) {
        first=GetFullPath(starter);
        pointer=first+".character";
        Guard.Direct(first);
        Guard.Direct(pointer);
    }
    internal int Active {
        get {
            Guard.Direct(pointer);
            if(Directory.Exists(pointer)) throw new IOException("Invalid character selection.");
            if(!File.Exists(pointer)) return 1;
            if(new FileInfo(pointer).Length!=1) throw new IOException("Damaged character selection.");
            return File.ReadAllText(pointer) switch {
                "1" => 1, "2" => 2, "3" => 3,
                _ => throw new IOException("Unknown character selection.")
            };
        }
    }
    internal string Store(int slot) => slot switch {
        1 => first, 2 => first+"-2", 3 => first+"-3",
        _ => throw new IOException("Invalid character slot.")
    };
    internal string Selected {
        get {
            int slot=Active;
            var dir=Store(slot);
            if(slot!=1 && Characters.Get(dir,null,false)==null)
                throw new IOException("Selected co-op character is missing. Other slots were kept.");
            return dir;
        }
    }
    internal void WriteCards(string folder,string token,string current) {
        int active=Active;
        if(Characters.Get(Store(active),null,false)!=current)
            throw new IOException("Selected character changed.");
        var text=new StringBuilder(token+" "+active);
        var weapons=new StringBuilder(" ");
        for(int i=1;i<=3;i++){
            var saved=Characters.Get(Store(i),null,false);
            int level=saved==null ? 0 : Characters.ReadyForParty(saved) ? Ranks.Read(saved).Level : -1;
            text.Append(","+level);
            weapons.Append(level>0 ? Characters.Secondary(saved) : 0);
        }
        text.Append(weapons);
        var path=Combine(folder,"home.cards");
        Guard.Direct(path);
        using var output=new FileStream(path,FileMode.CreateNew,FileAccess.Write,FileShare.None);
        output.Write(Encoding.ASCII.GetBytes(text+"!"));
    }
    // Only called after both home saves have closed and both launchers
    // agree on the map. Previewing an empty slot never creates a character.
    internal string Choose(int slot,string current,string preset) {
        var target=Store(slot);
        var gate=pointer+".lock";
        Guard.Direct(gate);
        using var writer=new FileStream(gate,FileMode.OpenOrCreate,FileAccess.ReadWrite,FileShare.None);
        if(Characters.Get(Selected,null,false)!=current) throw new IOException("Previous selection changed.");
        if(Active==slot) return current;
        var next=Characters.Get(target,preset,true);
        if(!Characters.ReadyForParty(next)) throw new IOException("That character cannot depart.");
        for(int i=1;i<=3;i++){
            if(i==slot) continue;
            var other=Characters.Get(Store(i),null,false);
            if(other!=null && Characters.Id(other)==Characters.Id(next))
                throw new IOException("Duplicate co-op characters. Original selection retained.");
        }
        var pending=pointer+"."+Guid.NewGuid().ToString("N")+".pending";
        Guard.Direct(pending);
        using(var file=new FileStream(pending,FileMode.CreateNew,FileAccess.Write,FileShare.None)){
            file.WriteByte((byte)('0'+slot));
            file.Flush(true);
        }
        if(Characters.Get(Selected,null,false)!=current || Characters.Get(target,null,false)!=next)
            throw new IOException("Character changed while selecting.");
        File.Move(pending,pointer,true);
        if(Characters.Get(Selected,null,false)!=next) throw new IOException("Could not confirm character.");
        return next;
    }
}
