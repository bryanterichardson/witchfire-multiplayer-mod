using System;
using System.IO;
using System.Text.Json.Nodes;
using static System.IO.Path;

namespace WitchfireCoop;

// Rehearsal builds only. A fresh pair with a funded guest, or a new test
// copy of a completed, verified local purchase from another rehearsal.
internal static class TrialProfile {
    internal static void EquipPair(string root,string preset,bool reverse) {
        Guard.Direct(root);
        if(Directory.Exists(root)) throw new IOException("Expected a new equipment rehearsal.");
        var starter=Environment.GetEnvironmentVariable("WITCHFIRE_TRIAL_STARTER");
        if(starter is not (null or "None" or "Host" or "Guest")) throw new IOException("Unexpected trial seat.");
        foreach(string role in new[]{"Host","Guest"}) {
            if(role==starter) {
                Characters.Get(Combine(root,role),preset,true);
                continue;
            }
            var fresh=JsonNode.Parse(File.ReadAllText(preset));
            var save=fresh["Save"];
            var bag=save["PlayerController"]["ItemStorage"];
            bool matching=Environment.GetEnvironmentVariable("WITCHFIRE_TRIAL_MATCHING")=="1";
            var kind=(role=="Host" || matching)!=reverse ? "Heavy" : "Light";
            int id=kind=="Light" ? 5 : 6;
            string row="HandCannon."+kind;
            string key=row+".Common";
            const string data="/Game/Gameplay/Inventory/Data/";
            bag["SaveLoadItemDataContainers"].AsArray().Add(new JsonObject{
                ["slotId"]=id,["detailsId"]=id,["itemCount"]=1,["bStashed"]=false,
                ["sourceHandle"]=data+"Weapons/HandCannonsItemData.HandCannonsItemData|"+key});
            bag["SaveLoadWeaponDataDetails"].AsArray().Add(new JsonObject{
                ["detailsId"]=id,["tierQuestId"]=-1,
                ["sourceHandle"]=data+"ItemDetails/WeaponDataDetails.WeaponDataDetails|"+key});
            foreach(var slot in bag["SaveLoadEquippedSlotData"].AsArray())
                if((string)slot["equipSlotTag"]=="Type.Item.Weapon") slot["equippedSlotIds"][1]=id;
            save["Subsystems"]["Research"]["SaveLoadResearchedProjects"]["Research.Weapon."+row]=1;
            save["GameInstance"]["ProgressManager"]["IntegerMaps"]["Progression.Category.Unlocked.Items"]["map"]["Type.Item.Weapon."+row]=1;
            string file=Combine(root,role+".json");
            Guard.Direct(file);
            Directory.CreateDirectory(root);
            using(var output=new FileStream(file,FileMode.CreateNew,FileAccess.Write))
                System.Text.Json.JsonSerializer.Serialize(output,fresh);
            Characters.Get(Combine(root,role),file,true);
        }
    }

    internal static string Fund(string root,string preset,bool both=false) {
        if(both) {
            Guard.Direct(root);
            if(Directory.Exists(root)) throw new IOException("Occupied Ascension exercise directory.");
            Directory.CreateDirectory(root);
        } else Characters.Get(Combine(root,"Host"),preset,true);
        var fresh=JsonNode.Parse(File.ReadAllText(preset));
        var bag=fresh["Save"]["PlayerController"]["ItemStorage"];
        const string path="/Game/Gameplay/Inventory/Data/";
        const string key="|Currency.Witchfire.Volatile";
        bag["SaveLoadItemDataContainers"].AsArray().Add(new JsonObject{
            ["slotId"]=5,["detailsId"]=5,["itemCount"]=20000,["bStashed"]=false,
            ["sourceHandle"]=path+"CurrencyItemsData.CurrencyItemsData"+key});
        bag["SaveLoadItemDataDetails"].AsArray().Add(new JsonObject{
            ["detailsId"]=5,["tierQuestId"]=-1,
            ["sourceHandle"]=path+"ItemDetails/CurrencyDataDetails.CurrencyDataDetails"+key});
        string file=Combine(root,"trial.json");
        Guard.Direct(file);
        using var stream=new FileStream(file,FileMode.CreateNew,FileAccess.Write);
        System.Text.Json.JsonSerializer.Serialize(stream,fresh);
        return file;
    }

    internal static void ReopenLevel(string source,string target) {
        var parts=source.Split(',');
        if(parts.Length!=2 || !Guid.TryParseExact(parts[0],"N",out var build) ||
           !Guid.TryParseExact(parts[1],"N",out var visit)) throw new IOException("Invalid trial");
        string work=GetFullPath(Combine(Village.Root,"..","..","build-"+build.ToString("N"),"clean","work"));
        var key=visit.ToString("N");
        var lab=Combine(work,"lab");
        var path=Combine(lab,key);
        var receipt=Combine(path,"returned","party.owner");
        var slot=Combine(path,"Base","Witchfire","Saved","SaveGames");
        Guard.Direct(receipt);
        Guard.Direct(slot);
        Guard.Direct(target);
        if(File.Exists(Combine(lab,"deployed.txt")) || File.ReadAllText(receipt)!=key ||
            Directory.Exists(target) || Ranks.Read(slot)!=new Ranks(1,0,0,0,0,0))
            throw new IOException("Expected a completed level two test.");
        var hash=Guard.Hash(Combine(slot,"Slot_0.json"));
        var original=Combine(work,"quick-"+key,"Guest",key);
        Guard.Direct(original);
        if(Characters.Id(slot)!=Characters.Id(original) || Guard.Hash(Combine(original,"Slot_0.json"))!=hash)
            throw new IOException("Unverified prior test slot");
        var store=Combine(target,Environment.GetEnvironmentVariable("WITCHFIRE_TRIAL_LEVEL_HOST")=="1" ? "Host" : "Guest");
        var clone=Combine(store,key);
        Directory.CreateDirectory(clone);
        File.Copy(Combine(original,"Slot_0.json"),Combine(clone,"Slot_0.json"));
        if(Guard.Hash(Combine(clone,"Slot_0.json"))!=hash) throw new IOException("Test profile changed");
        File.WriteAllText(Combine(store,"current.txt"),key);
    }
}
