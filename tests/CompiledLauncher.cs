using System;
using System.IO;
using System.Linq;
using System.Collections.Generic;
using System.Text.Json.Nodes;
using static System.IO.Path;
namespace WitchfireCoop;

internal static class CompiledTests {
    static void Require(bool ok, string detail) {
        if (!ok) throw new Exception("Failed: " + detail);
    }
    static void Reject(Action action,string context) {
        try { action(); } catch(IOException){return;} catch(InvalidDataException){return;}
        throw new Exception("Should have rejected "+context);
    }
    static int Main(string[] args) {
        // Disposable offline tree only. No registry, Steam, game or real profiles.
        string root=Village.Root;
        Directory.SetCurrentDirectory(root);
        Require(GetFileName(root)=="offline" && !Directory.Exists(Combine(root,"src")),"fresh test root");
        foreach(string entry in BuildData.Scripts.Concat(new[]{"starter.json","downloads/UE4SS_v4.0.0.zip"})) {
            string target=Combine(root,entry);
            Directory.CreateDirectory(GetDirectoryName(target));
            File.Copy(Combine(args[0],entry),target);
        }
        string version=Village.VerifyFiles();
        string order="";
        SteamParty.Finish(()=>order+="C",()=>order+="L",()=>order+="P",()=>{},()=>order+="S");
        Require(order=="CL"+new string('P',12)+"S","peer and lobby closed before final callbacks and shutdown");
        order="";
        Reject(()=>SteamParty.Finish(()=>{throw new IOException();},()=>order+="L",()=>order+="P",()=>{},()=>order+="S"),"close failed");
        Require(order=="LS","failed close leaves lobby and shuts down");
        order="";
        Reject(()=>SteamParty.Finish(()=>order+="C",()=>order+="L",()=>{throw new IOException();},()=>{},()=>order+="S"),"callback failed");
        Require(order=="CLS","failed pump still shuts down");
        Console.WriteLine("PASS simulated Steam shutdown order, close failure and callback failure");
        string a=Combine(root,"one"),b=Combine(root,"two");
        Require(Characters.Get(a,Village.Preset,false)==null && !Directory.Exists(a),"no implicit setup");
        string first=Characters.Get(a,Village.Preset,true),second=Characters.Get(b,Village.Preset,true);
        string hash=Guard.Hash(Combine(first,"Slot_0.json"));
        Require(Characters.Id(first)!=Characters.Id(second),"unique character IDs");
        Require(Characters.Get(a,Village.Preset,true)==first,"reused identity");
        var data=JsonNode.Parse(File.ReadAllText(Combine(first,"Slot_0.json")));
        var storage=data["Save"]["PlayerController"]["ItemStorage"];
        Require(storage["SaveLoadEquippedSlotData"].AsArray().Count==8 &&
                (int)storage["SaveLoadEquippedSlotData"][0]["equippedSlotIds"][0]==2 &&
                data["Save"]["Player"]["AbilitySystem"]["SaveLoadPropertyValues"].AsObject().Count==10 &&
                (int)data["Save"]["GameInstance"]["ProgressManager"]["IntegerMaps"]["Progression.Category.Default"]["map"]["Progression.Run.SavedSeed.Village"]==24461,
                "level-one gear and movement defaults");
        Console.WriteLine("PASS distinct characters, saved selection, starting gear and movement defaults");
        string bin=Combine(root,"test-bin"),solo=Combine(root,"test-solo");
        Directory.CreateDirectory(bin);
        Directory.CreateDirectory(solo);
        string keep=Combine(solo,"keep.txt");
        File.WriteAllText(keep,"untouched");
        var stage=new Deployment(Combine(bin,"no-game.exe"),solo,Guid.NewGuid().ToString("N"),
            () => Require(!File.Exists(Combine(bin,"no-game.exe")),"fake game only"));
        stage.Prepare(new Dictionary<string,string>{{"Host",first},{"Guest",second}},version);
        foreach(string role in new[]{"Guest","Host"}) {
            var saved=stage.Saved(role);
            Guard.VerifySnapshot(role=="Host" ? first : second,Combine(saved,"SaveGames"));
            Require(File.ReadAllText(Combine(saved,"Config","WindowsNoEditor","Engine.ini")).Contains("?listen")==(role=="Host"),"local listener");
        }
        File.WriteAllText(Combine(stage.Saved("Host"),"SaveGames","Slot_0.json"),"{}");
        Require(Guard.Hash(Combine(first,"Slot_0.json"))==hash,"disposable character");
        stage.Install();
        string owner=Combine(bin,"ue4ss","party.owner");
        File.WriteAllText(owner,"foreign");
        Reject(stage.Recover,"foreign loader");
        Require(File.Exists(Combine(bin,"dwmapi.dll")) && stage.HasRecord,"preserved foreign files");
        File.WriteAllText(owner,stage.Token);
        File.WriteAllText(keep,"changed");
        Reject(stage.Original,"changed solo snapshot");
        Require(File.ReadAllText(keep)=="changed","never overwrite solo data");
        File.WriteAllText(keep,"untouched");
        stage.Recover();
        Require(!stage.HasRecord && !Directory.Exists(Combine(bin,"ue4ss")) && !File.Exists(Combine(bin,"dwmapi.dll")),"recovery");
        string from=Combine(stage.Stage,"returned"),to=Combine(root,"archive");
        Guard.Snapshot(from,Combine(root,"expected"));
        Reject(()=>Deployment.MoveContents(from,solo,Combine(from,"party.owner")),"occupied archive");
        Deployment.MoveContents(from,to,Combine(from,"party.owner"));
        Guard.VerifySnapshot(to,Combine(root,"expected"));
        Require(!Directory.Exists(from) && File.ReadAllText(keep)=="untouched","file-by-file recovery");
        Console.WriteLine("PASS separate-drive recovery routine on synthetic folders");
        File.WriteAllText(Combine(a,"current.txt"),"bad");
        Reject(()=>Characters.Get(a,Village.Preset,true),"invalid index");
        Require(Guard.Hash(Combine(first,"Slot_0.json"))==hash,"invalid index preserved");
        Console.WriteLine("PASS synthetic two-profile staging, ownership rejection, solo protection and interrupted recovery");
        var visit=Expedition.Parse(new[]{"00:00:00 ready Base 24461","00:00:01 ready Play 24461 257 258"});
        Require(!Expedition.Confirm(visit,new NativeLink.State(3,24461)),"waiting for partner");
        Require(Expedition.Confirm(visit,new NativeLink.State(4,24461,258,257)),"reciprocal players");
        Reject(()=>Expedition.Confirm(visit,new NativeLink.State(4,24462,258,257)),"different seed");
        Reject(()=>Expedition.Confirm(visit,new NativeLink.State(4,24461,259,257)),"different player");
        Require(Expedition.Parse(new[]{"00:00:01 visit ended"}).Phase=="End","end of visit");
        Reject(()=>Expedition.Parse(new[]{"00:00:01 native error test"}),"runtime error");
        File.AppendAllText(Combine(root,BuildData.Scripts[0]),"-- test corruption");
        Reject(()=>Village.VerifyFiles(),"modified client");
        Console.WriteLine("PASS simulated reciprocal readiness, player and seed mismatch, disconnect and changed files");
        return 0;
    }
}
