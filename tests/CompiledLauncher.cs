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
    static void RosterCheck(string root) {
        string first=Combine(root,"work","roster-"+Guid.NewGuid().ToString("N"));
        var roster=new Roster(first);
        string initial=Characters.Get(first,Village.Preset,true);
        var cards=Combine(root,"work","cards-"+Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(cards);
        string id=Guid.NewGuid().ToString("N");
        roster.WriteCards(cards,id,initial);
        Require(File.ReadAllText(Combine(cards,"home.cards"))==id+" 1,1,0,0 000!" &&
            !Directory.Exists(roster.Store(2)),"preview leaves empty slots untouched");
        Reject(()=>roster.Choose(4,initial,Village.Preset),"unknown hero");
        var second=roster.Choose(2,initial,Village.Preset);
        var third=roster.Choose(3,second,Village.Preset);
        Require(new Roster(first).Selected==roster.Store(3) &&
            new[]{initial,second,third}.Select(Characters.Id).Distinct().Count()==3,"three distinct characters");
        Reject(()=>roster.Choose(1,second,Village.Preset),"old active character");
        Require(roster.Choose(1,third,Village.Preset)==initial && roster.Selected==first,"reopen original");
        File.WriteAllText(first+".character","9");
        Reject(()=>roster.Choose(2,initial,Village.Preset),"bad selection");
        Require(Characters.Get(first,null,false)==initial,"bad pointer never replaced starter");
        Console.WriteLine("PASS three personal slots, no character on preview, stale and corrupt selections blocked");
    }
    static void CopyRoster(string root) {
        string sandbox=Combine(root,"work","upgrade-"+Guid.NewGuid().ToString("N"));
        string source=Combine(sandbox,"from"),target=Combine(sandbox,"new");
        string Folder(string dir) => Combine(dir,"profiles","native-starter");
        string Current(Roster party,int slot) => Characters.Get(party.Store(slot),null,false);
        string Saved(Roster party,int slot) => Combine(Current(party,slot),"Slot_0.json");
        var roster=new Roster(Folder(source));
        Directory.CreateDirectory(source);
        Directory.CreateDirectory(target);
        Require(RosterCopy.SourceFolder("\""+Combine(source,"Play.cmd")+"\"")==source,"quoted source path");
        Reject(()=>RosterCopy.SourceFolder("profiles"),"relative path");
        Reject(()=>RosterCopy.SourceFolder(@"\\offline\folder"),"network path");
        Reject(()=>new RosterCopy(source),"no selected character");
        string initial=Characters.Get(roster.Store(1),Village.Preset,true);
        string last=roster.Choose(3,initial,Village.Preset);
        string firstHash=Guard.Hash(Saved(roster,1)),lastHash=Guard.Hash(Saved(roster,3));
        var backup=Combine(last,"Slot_0_Backup_1.json");
        File.Copy(Saved(roster,3),backup);
        var pending=Combine(source,"work","lab","deployed.txt");
        Directory.CreateDirectory(GetDirectoryName(pending));
        File.WriteAllText(pending,"busy");
        Reject(()=>new RosterCopy(source),"pending recovery");
        File.Move(pending,Combine(source,"work","lab","closed"));
        var plan=new RosterCopy(source);
        Require(plan.Preview.Count()==2,"preview skips empty slot");
        Reject(()=>plan.Publish(Combine(source,"nested")),"nested source");
        roster.Choose(1,last,Village.Preset);
        Reject(()=>plan.Publish(target),"stale character preview");
        roster.Choose(3,initial,Village.Preset);
        File.AppendAllText(Saved(roster,3)," ");
        Reject(()=>plan.Publish(target),"stale contents");
        Require(!Directory.Exists(Combine(target,"profiles")),"no partially selected characters");
        string modified=Guard.Hash(Saved(roster,3));
        Require(modified!=lastHash,"changed fixture");
        new RosterCopy(source).Publish(target);
        var result=new Roster(Folder(target));
        Require(result.Active==3 && Current(result,2)==null && Current(result,1)!=initial &&
                Guard.Hash(Saved(result,1))==firstHash && Guard.Hash(Saved(result,3))==modified &&
                Directory.GetFiles(Current(result,3)).Length==1,"selected characters only");
        Reject(()=>new RosterCopy(source).Publish(target),"existing roster");
        File.AppendAllText(Saved(result,1)," ");
        Require(Guard.Hash(Saved(roster,1))==firstHash && Guard.Hash(Saved(roster,3))==modified &&
                File.Exists(backup) && roster.Active==3,"old characters unchanged");
        File.Copy(Saved(roster,1),Saved(roster,3),true);
        Reject(()=>new RosterCopy(source),"duplicate source identities");
        Console.WriteLine("PASS optional co-op copy, sparse slots, selection, independent files and no overwrite. Refused stale, nested, duplicate and interrupted imports.");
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
        Require(Ranks.Read(first)==new Ranks(0,0,0,0,0,0),"empty starter ranks");
        Require(Characters.Secondary(first)==0 && Characters.Secondary(second)==0,"empty second weapon");
        var extra=JsonNode.Parse(File.ReadAllText(Combine(first,"Slot_0.json")));
        var temp=Combine(root,"work","equipment-"+Guid.NewGuid().ToString("N"));
        var gearOwner=Combine(temp,"gearOwner");
        var copy=Combine(temp,"copy");
        Directory.CreateDirectory(gearOwner);
        var bag=extra["Save"]["PlayerController"]["ItemStorage"];
        var secondGun=bag["SaveLoadItemDataContainers"][1].DeepClone();
        secondGun["slotId"]=9;
        secondGun["detailsId"]=9;
        secondGun["sourceHandle"]="/Game/Gameplay/Inventory/Data/Weapons/HandCannonsItemData.HandCannonsItemData|HandCannon.Light.Common";
        bag["SaveLoadItemDataContainers"].AsArray().Add(secondGun);
        bag["SaveLoadEquippedSlotData"][0]["equippedSlotIds"][1]=9;
        var currentWeapon=Combine(gearOwner,"Slot_0.json");
        File.WriteAllText(currentWeapon,extra.ToJsonString());
        Reject(()=>Characters.Secondary(gearOwner),"missing weapon details");
        var details=bag["SaveLoadWeaponDataDetails"][0].DeepClone();
        details["detailsId"]=9;
        details["sourceHandle"]="/Game/Gameplay/Inventory/Data/ItemDetails/WeaponDataDetails.WeaponDataDetails|HandCannon.Light.Common";
        bag["SaveLoadWeaponDataDetails"].AsArray().Add(details);
        File.WriteAllText(currentWeapon,extra.ToJsonString());
        string beforeGear=Guard.Hash(currentWeapon);
        Guard.Snapshot(gearOwner,copy);
        Reject(()=>Characters.DeferSecondary(gearOwner,gearOwner),"operating on the selected character");
        Characters.DeferSecondary(gearOwner,copy);
        Require(Characters.Secondary(gearOwner)==1 && Characters.Secondary(copy)==0 && Guard.Hash(currentWeapon)==beforeGear
            && Characters.Id(copy)==Characters.Id(gearOwner),"only temporary secondary deferred");
        Reject(()=>Characters.DeferSecondary(gearOwner,copy),"repeat deferral");
        var unmodified=Guard.Hash(Combine(copy,"Slot_0.json"));
        Reject(()=>Characters.RestoreDeferred(gearOwner,copy,2),"wrong deferred slot receipt");
        var confirmed=Characters.RestoreDeferred(gearOwner,copy,1);
        Require(Characters.Secondary(confirmed)==1 && Guard.Hash(Combine(copy,"Slot_0.json"))==unmodified &&
            Guard.Hash(currentWeapon)==beforeGear,"returned slot restored on new copy only");
        Reject(()=>Characters.RestoreDeferred(gearOwner,copy,1),"repeat deferred receipt");
        secondGun["bStashed"]=true;
        File.WriteAllText(currentWeapon,extra.ToJsonString());
        Reject(()=>Characters.Secondary(gearOwner),"stashed secondary");
        secondGun["bStashed"]=false;
        secondGun["sourceHandle"]="/Game/Gameplay/Inventory/Data/Weapons/HandCannonsItemData.HandCannonsItemData|HandCannon.Heavy.Common";
        File.WriteAllText(currentWeapon,extra.ToJsonString());
        Reject(()=>Characters.Secondary(gearOwner),"mismatched weapon record");
        details["sourceHandle"]="/Game/Gameplay/Inventory/Data/ItemDetails/WeaponDataDetails.WeaponDataDetails|HandCannon.Heavy.Common";
        File.WriteAllText(currentWeapon,extra.ToJsonString());
        Require(Characters.Secondary(gearOwner)==2,"owned Heavy secondary");
        bag["SaveLoadEquippedSlotData"][0]["equippedSlotIds"][2]=9;
        File.WriteAllText(currentWeapon,extra.ToJsonString());
        Reject(()=>Characters.Secondary(gearOwner),"unverified demonic slot");
        bag["SaveLoadEquippedSlotData"][0]["equippedSlotIds"][2]=-1;
        secondGun["sourceHandle"]="Other|HandCannon.Heavy.Common";
        File.WriteAllText(currentWeapon,extra.ToJsonString());
        Reject(()=>Characters.Secondary(gearOwner),"foreign secondary table");
        Require(Characters.ReadyForVillage(first,primaryOnly:true),"starter ready for login");
        var check=Combine(root,"work","login-"+Guid.NewGuid().ToString("N"));
        Guard.Snapshot(first,check);
        string checkedFile=Combine(check,"Slot_0.json");
        var checkedData=JsonNode.Parse(File.ReadAllText(checkedFile));
        foreach(int index in new[]{1,2}) {
            var slots=checkedData["Save"]["PlayerController"]["ItemStorage"]["SaveLoadEquippedSlotData"][0]["equippedSlotIds"];
            slots[index]=9;
            File.WriteAllText(checkedFile,checkedData.ToJsonString());
            Require(Characters.ReadyForVillage(check) && !Characters.ReadyForVillage(check,primaryOnly:true),"extra weapon blocks login only");
            slots[index]=-1;
        }
        var build=new Ranks(1,2,3,4,5,6);
        Require(Ranks.FromPeer(build.First,build.Second)==build && build.Level==22 &&
            build.Fields=="1,2,3,4,5,6","six independent purchased stats");
        Reject(()=>Ranks.FromPeer(101,0),"oversized Flesh");
        Reject(()=>Ranks.FromPeer(0,101<<16),"oversized Faith");
        Reject(()=>Ranks.FromPeer(-1,0),"negative rank field");
        Reject(()=>Ranks.FromPeer(0,1<<24),"unexpected extra rank");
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
        Require(Expedition.AcceptSeed(NativeLink.World.Outskirts,0,12959)==12959,"host rolled Outskirts on entry");
        Reject(()=>Expedition.AcceptSeed(NativeLink.World.Outskirts,0,0),"missing host seed");
        Reject(()=>Expedition.AcceptSeed(NativeLink.World.Outskirts,0,-3),"invalid host seed");
        Reject(()=>Expedition.AcceptSeed(NativeLink.World.Island,12,13),"changed Island seed");
        Reject(()=>Expedition.AcceptSeed(NativeLink.World.Coast,12,13),"changed Coast seed");
        Require(!Expedition.Confirm(visit,new NativeLink.State(3,24461)),"waiting for partner");
        Require(Expedition.Confirm(visit,new NativeLink.State(4,24461,258,257)),"reciprocal players");
        Reject(()=>Expedition.Confirm(visit,new NativeLink.State(4,24462,258,257)),"different seed");
        Reject(()=>Expedition.Confirm(visit,new NativeLink.State(4,24461,259,257)),"different player");
        Require(Expedition.Parse(new[]{"00:00:01 visit ended"}).Phase=="End","end of visit");
        Reject(()=>Expedition.Parse(new[]{"00:00:01 native error test"}),"runtime error");
        RosterCheck(root);
        CopyRoster(root);
        CampaignPair.Run(root);
        File.AppendAllText(Combine(root,BuildData.Scripts[0]),"-- test corruption");
        Reject(()=>Village.VerifyFiles(),"modified client");
        Require(Expedition.After(true,NativeLink.Transition.Island)==NativeLink.World.Island &&
                Expedition.After(true,NativeLink.Transition.Coast)==NativeLink.World.Coast &&
                Expedition.After(false,NativeLink.Transition.Extracted)==NativeLink.World.Home &&
                Expedition.After(false,NativeLink.Transition.Defeated)==NativeLink.World.Home &&
                Expedition.After(true,NativeLink.Transition.Outskirts)==NativeLink.World.Outskirts &&
                Expedition.Parse(new[]{"00:00:01 ready Prologue 0"}).Phase=="Prologue","campaign loop");
        Reject(()=>Expedition.After(true,NativeLink.Transition.Defeated),"death outside a run");
        Reject(()=>Expedition.After(false,NativeLink.Transition.Island),"direct replay");
        Reject(()=>Expedition.After(false,NativeLink.Transition.Outskirts),"cannot skip the Hermitorium");
        Reject(()=>Expedition.After(false,NativeLink.Transition.None),"disconnect is not a wipe");
        Require(Expedition.Parse(new[]{"12:01:01 team defeated","12:01:01 visit ended"})?.Phase=="Wipe" &&
            Expedition.Parse(new[]{"12:01:01 visit ended"})?.Phase=="End","separate team defeat from disconnection");
        Console.WriteLine("PASS both destinations, extraction, defeat and no retry after disconnect");
        Console.WriteLine("PASS simulated reciprocal readiness, player and seed mismatch, disconnect and changed files");
        return 0;
    }
}
