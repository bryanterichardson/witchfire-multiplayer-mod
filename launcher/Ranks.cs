using System;
using System.IO;
using System.Text.Json;
using static System.IO.Path;

namespace WitchfireCoop;

// Six purchased ranks, excluding class defaults and temporary equipment
// modifiers. No names, save data, spendable balance or health on the wire.
internal readonly record struct Ranks(int Flesh,int Mind,int Blood,int Witchery,int Arsenal,int Faith) {
    internal int Level => 1+Flesh+Mind+Blood+Witchery+Arsenal+Faith;
    internal int First => Flesh | Mind<<8 | Blood<<16;
    internal int Second => Witchery | Arsenal<<8 | Faith<<16;
    internal string Fields => $"{Flesh},{Mind},{Blood},{Witchery},{Arsenal},{Faith}";

    internal static Ranks FromPeer(int first,int second) {
        if((first|second) is <0 or >0xFFFFFF) throw new InvalidDataException("Invalid character ranks.");
        return new Ranks(first&255,(first>>8)&255,first>>16,second&255,(second>>8)&255,second>>16).Checked();
    }

    Ranks Checked() {
        foreach(int n in new[]{Flesh,Mind,Blood,Witchery,Arsenal,Faith})
            if(n is <0 or >100) throw new InvalidDataException("Unsupported character rank.");
        return this;
    }
    internal static Ranks Read(string folder) {
        string path=Combine(folder,"Slot_0.json");
        Guard.Direct(path);
        using var input=File.OpenRead(path);
        using var json=JsonDocument.Parse(input,new JsonDocumentOptions{MaxDepth=512});
        var root=json.RootElement;
        var values=root.GetProperty("Save").GetProperty("Player").GetProperty("AbilitySystem")
            .GetProperty("SaveLoadPropertyValues");
        int Rank(string key) {
            if(!values.TryGetProperty(key+"Level",out var node) || !node.TryGetInt32(out var n))
                throw new InvalidDataException("Missing player stat. Original character preserved.");
            return n;
        }
        var ranks=new Ranks(Rank("Flesh"),Rank("Mind"),Rank("Blood"),Rank("Witchery"),Rank("Arsenal"),Rank("Faith")).Checked();
        if(ranks.Level!=root.GetProperty("PlayerLevel").GetInt32())
            throw new InvalidDataException("Character level and allocated ranks differ. Original character preserved.");
        return ranks;
    }
}
