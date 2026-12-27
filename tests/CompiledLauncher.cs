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
    static void ResearchCheck(string original,string root) {
        var file=Combine(original,"Slot_0.json");
        var hash=Guard.Hash(file);
        var prior=JsonNode.Parse(File.ReadAllText(file));
        var a=Combine(root,"work","research-"+Guid.NewGuid().ToString("N"));
        var b=Combine(a,"after");
        Directory.CreateDirectory(b);
        static JsonNode History(JsonNode d) => d["Save"]["Subsystems"]["Research"]["SaveLoadResearchedProjects"];
        static JsonNode Gear(JsonNode d) => d["Save"]["GameInstance"]["ProgressManager"]["IntegerMaps"]["Progression.Category.Unlocked.Items"]["map"];
        const string project="Research.Weapon.HandCannon.Light";
        const string access="Type.Item.Weapon.HandCannon.Light";
        History(prior)[project]=1;
        Gear(prior)[access]=1;
        Gear(prior)["Type.Item.Booster.Varia.Health.01"]=1;
        File.WriteAllText(Combine(a,"Slot_0.json"),prior.ToJsonString());
        var next=prior.DeepClone();
        Gear(next).AsObject().Remove("Type.Item.Booster.Varia.Health.01");
        History(next)["Research.Weapon.HandCannon.Heavy"]=1;
        Gear(next)["Type.Item.Weapon.HandCannon.Heavy"]=1;
        void Test() {
            File.WriteAllText(Combine(b,"Slot_0.json"),next.ToJsonString());
            Characters.VerifyUnlocks(a,b);
        }
        Test();
        History(next).AsObject().Remove(project);
        Reject(Test,"lost completed research in storage");
        History(next)[project]=0;
        Reject(Test,"decreased completed research count");
        History(next)[project]=1;
        Gear(next).AsObject().Remove(access);
        Reject(Test,"lost access despite completed research");
        Gear(next)[access]="1";
        Reject(Test,"invalid unlock type");
        Gear(next)[access]=1;
        Test();
        const string prefix="/Game/Gameplay/Research/ResearchProjectsData.ResearchProjectsData|";
        const string study="Research.Weapon.Shotgun.Medium";
        JsonArray Pending(double units) => new JsonArray(new JsonObject {
            ["projectHandle"]=prefix+study,["timeUnits"]=units,["questId"]=-1
        });
        prior["Save"]["Subsystems"]["Research"]["SaveLoadCurrentProjects"]=Pending(3.5);
        File.WriteAllText(Combine(a,"Slot_0.json"),prior.ToJsonString());
        void Return() {
            Test();
            Characters.VerifyProjects(a,b);
        }
        var research=next["Save"]["Subsystems"]["Research"];
        Reject(Return,"lost active project");
        research["SaveLoadCurrentProjects"]=Pending(3);
        Reject(Return,"lost research time");
        research["SaveLoadCurrentProjects"]=Pending(4);
        Return();
        Require(Characters.ProjectSummary(b).Contains("Medium Shotgun (4 time units)"),"project summary");
        string ownerKey=Guid.NewGuid().ToString("N");
        var store=Combine(a,"personal");
        var personal=Combine(store,ownerKey);
        Directory.CreateDirectory(personal);
        File.Copy(Combine(a,"Slot_0.json"),Combine(personal,"Slot_0.json"));
        string token=Guid.NewGuid().ToString("N");
        string Apply(string receipt) => Characters.CarryResearch(personal,b,token,receipt);
        string claim=token+" "+study+",20,20!";
        var incoming=Guard.Hash(Combine(b,"Slot_0.json"));
        Reject(()=>Apply(null),"missing local study receipt");
        Reject(()=>Apply(claim.Replace(token,Guid.NewGuid().ToString("N"))),"wrong visit");
        Reject(()=>Apply(claim.Replace("Shotgun","AutoRifle")),"unowned project");
        Reject(()=>Apply(claim.Replace(",20,20!",",21,20!")),"time above cost");
        Reject(()=>Apply(claim.Replace(",20,20!",",NaN,20!")),"invalid time");
        Reject(()=>Apply(claim.Replace(",20,20!",",3,20!")),"regressed time");
        Reject(()=>Apply(token+" "+study+",20,20|"+study+",20,20!"),"duplicate field project");
        Require(Apply(token+" "+study+",3.5,20!")==b,"kept higher native progress");
        var confirmed=Apply(claim);
        Require(Characters.ProjectSummary(confirmed).Contains("Medium Shotgun (20 time units)") &&
            Guard.Hash(Combine(b,"Slot_0.json"))==incoming,"carry earned time on independent staging copy");
        Console.WriteLine("PASS active research time, visit, identity, cap and unchanged game output");
        research["SaveLoadCurrentProjects"].AsArray().Add(Pending(5)[0].DeepClone());
        Reject(Return,"duplicate research");
        research["SaveLoadCurrentProjects"]=new JsonArray();
        History(next)[study]=1;
        Return();
        var claims=Characters.ProjectSummary(b);
        Require(!claims.Contains("Saved research") && claims.Contains("Light hand cannon") &&
            claims.Contains("Heavy hand cannon") && !claims.Contains("Medium Shotgun"),"verify both history and unlock");
        Gear(next)["Type.Item.Weapon.Shotgun.Medium"]=1;
        Return();
        Require(Characters.ProjectSummary(b).Contains("Medium Shotgun"),"unlocked weapon listed after claim");
        var stored=next["Save"]["PlayerController"]["ItemStorage"]["SaveLoadItemDataContainers"].AsArray();
        int slot=stored.Max(i=>(int)i["slotId"])+1;
        var native=Guard.Hash(Combine(b,"Slot_0.json"));
        Reject(()=>Characters.ConfirmHomeWeapon(personal,b,4,slot),"partner rifle");
        Reject(()=>Characters.ConfirmHomeWeapon(personal,b,3,slot-1),"occupied research slot");
        Reject(()=>Characters.ConfirmHomeWeapon(personal,b,3,slot+1),"unknown research slot");
        File.WriteAllText(Combine(store,"current.txt"),ownerKey);
        var revision=new CoopRevision(store,Guid.ParseExact(token,"N"));
        var live=token+" 3!";
        var proof=token+" 3,"+slot+"!";
        Reject(()=>revision.ConfirmEquipment(b,true,true,live),"new weapon without proof");
        Reject(()=>revision.ConfirmEquipment(b,false,true,live,proof),"guest cannot rebuild the host slot");
        Reject(()=>revision.ConfirmEquipment(b,true,false,live,proof),"new weapon in field");
        Reject(()=>revision.ConfirmEquipment(b,true,true,live,proof,3),"temporary guest access");
        Reject(()=>revision.ConfirmEquipment(b,true,true,live,proof.Replace(token,ownerKey)),"stale first equip");
        Reject(()=>revision.ConfirmEquipment(b,true,true,live,proof.Replace(" 3,"," 4,")),"different observed item");
        var weapon=revision.ConfirmEquipment(b,true,true,live,proof);
        Require(Characters.Get(store,null,false)==personal,"staging alone cannot publish a first equip");
        Require(Characters.Secondary(weapon)==3 && Characters.Secondary(personal)==0 &&
            Guard.Hash(Combine(b,"Slot_0.json"))==native,"verified new shotgun on separate staging copy");
        Reject(()=>Characters.ConfirmHomeWeapon(personal,b,3,slot),"duplicate first equip");
        Console.WriteLine("PASS personal first equip, slot collision, partner exclusion and repeat protection");
        Console.WriteLine("PASS personal project time, field loss checks and completed research");
        Require(Guard.Hash(file)==hash,"research comparison changed character");
        Console.WriteLine("PASS completed research and stored equipment access retained independently of new projects and run bonuses");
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
        ResearchCheck(first,root);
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
        foreach(var (code,family,row) in new[]{(3,"Shotguns","Shotgun.Medium"),(4,"AutoRifles","AutoRifle.Heavy")}) {
            var sample=extra.DeepClone();
            var stored=sample["Save"]["PlayerController"]["ItemStorage"];
            var item=stored["SaveLoadItemDataContainers"].AsArray().Single(n=>(int)n["slotId"]==9);
            var definition=stored["SaveLoadWeaponDataDetails"].AsArray().Single(n=>(int)n["detailsId"]==9);
            item["sourceHandle"]=$"/Game/Gameplay/Inventory/Data/Weapons/{family}ItemData.{family}ItemData|{row}.Common";
            File.WriteAllText(currentWeapon,sample.ToJsonString());
            Reject(()=>Characters.Secondary(gearOwner),"cross-family definition");
            definition["sourceHandle"]=$"/Game/Gameplay/Inventory/Data/ItemDetails/WeaponDataDetails.WeaponDataDetails|{row}.Common";
            File.WriteAllText(currentWeapon,sample.ToJsonString());
            Require(Characters.Secondary(gearOwner)==code && Characters.ReadyForParty(gearOwner),"common "+row);
            item["sourceHandle"]=((string)item["sourceHandle"]).Replace(".Common",".Rare");
            File.WriteAllText(currentWeapon,sample.ToJsonString());
            Reject(()=>Characters.Secondary(gearOwner),"unknown tier of "+row);
        }
        Console.WriteLine("PASS Medium Shotgun and Heavy Auto Rifle with independent matching item definitions");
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
