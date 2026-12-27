using System;
using System.IO;
using System.Globalization;
using System.Linq;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;

namespace WitchfireCoop;

// Same on-disk co-op format as the earlier launcher. Character generation
// uses only the project's empty preset. Never look for a player's solo slot.
internal static class Characters {
    internal const string Version = "0.9.6.74203";
    static readonly JsonDocumentOptions Options = new() { MaxDepth = 512 };
    static JsonNode Read(string path) {
        Guard.Direct(path);
        if (new FileInfo(path).Length is 0 or > 33554432)
            throw new InvalidDataException("Unexpected character file size.");
        using var input = File.OpenRead(path);
        return JsonNode.Parse(input, null, Options) ?? throw new InvalidDataException("Empty character data.");
    }
    internal static string Id(string folder) {
        Guard.Direct(folder);
        string id = null;
        foreach (var file in Directory.EnumerateFileSystemEntries(folder)) {
            Guard.Direct(file);
            var name = Path.GetFileName(file);
            if (!Regex.IsMatch(name, @"\ASlot_0(_Backup_[0-9]+)?\.json\z") || !File.Exists(file))
                throw new InvalidDataException("Unexpected co-op profile contents. Keep this folder safe.");
            var data = Read(file);
            string guid = (string)data["GUID"];
            if (!Guid.TryParseExact(guid,"N",out _) || (string)data["GameVersion"] != Version ||
                data["Save"] is not JsonObject { Count: > 0 })
                throw new InvalidDataException("Unrecognized co-op character. Original files preserved.");
            if (name != "Slot_0.json") continue;
            var progress = data["Save"]?["GameInstance"]?["ProgressManager"]?["IntegerMaps"]?["Progression.Category.Default"]?["map"];
            var items = data["Save"]?["PlayerController"]?["ItemStorage"]?["SaveLoadItemDataContainers"] as JsonArray;
            if ((string)data["PlayerClass"] != "Player.Class.Forsaken" ||
                (int?)progress?["Progression.Prologue.Completed"] != 1 ||
                (int?)progress?["Progression.Base.ArrivalCutscenePlayed"] != 1 ||
                (int?)progress?["Progression.Run.SavedSeed.Village"] == null ||
                items == null || !items.Any(i => ((string)i?["sourceHandle"])?.EndsWith("|HandCannon.Medium.Common", StringComparison.Ordinal) == true &&
                                                    (bool?)i?["bStashed"] == false))
                throw new InvalidDataException("This co-op character cannot start Village. Original files preserved.");
            id = guid;
        }
        return id ?? throw new InvalidDataException("The co-op character is missing.");
    }

    internal static int VillageSeed(string folder) {
        var data=Read(Path.Combine(folder,"Slot_0.json"));
        return (int?)data["Save"]?["GameInstance"]?["ProgressManager"]?["IntegerMaps"]?
            ["Progression.Category.Default"]?["map"]?["Progression.Run.SavedSeed.Village"]
            ?? throw new InvalidDataException("Missing expedition seed.");
    }

    // These IDs are part of the private-link format. The item definition
    // and upgrade must both belong to the same installed weapon family.
    static readonly (string Table,string Row)[] Secondaries = {
        ("",""),("HandCannons","HandCannon.Light"),("HandCannons","HandCannon.Heavy"),
        ("Shotguns","Shotgun.Medium"),("AutoRifles","AutoRifle.Heavy")
    };

    // Only known native Common variants. The peer never supplies a path,
    // an inventory slot, arbitrary class name or an ammunition count.
    internal static int Secondary(string folder) {
        var data=Read(Path.Combine(folder,"Slot_0.json"));
        var bag=data["Save"]["PlayerController"]["ItemStorage"];
        var slots=bag["SaveLoadEquippedSlotData"].AsArray()
            .Where(i=>(string)i?["equipSlotTag"]=="Type.Item.Weapon").ToArray();
        if(slots.Length!=1 || slots[0]["equippedSlotIds"] is not JsonArray {Count:3} ids)
            throw new InvalidDataException("Missing weapon loadout.");
        if((int?)ids[2]!=-1 || (int?)ids[0] is not >=0 || ids[1]==null)
            throw new InvalidDataException("Keep the first weapon equipped and the demonic slot empty.");
        int id=(int)ids[1];
        if(id==-1) return 0;
        var match=bag["SaveLoadItemDataContainers"].AsArray().Where(i=>(int?)i?["slotId"]==id).ToArray();
        if(id<0 || (int)ids[0]==id || match.Length!=1 || (bool?)match[0]["bStashed"]!=false ||
           (int?)match[0]["itemCount"]!=1 || (int?)match[0]["detailsId"] is not >=0)
            throw new InvalidDataException("Unexpected second weapon.");
        var details=bag["SaveLoadWeaponDataDetails"].AsArray()
            .Where(i=>(int?)i?["detailsId"]==(int)match[0]["detailsId"]).ToArray();
        const string path="/Game/Gameplay/Inventory/Data/";
        const string detail=path+"ItemDetails/WeaponDataDetails.WeaponDataDetails|";
        var handle=(string)match[0]["sourceHandle"];
        for(int i=1;i<Secondaries.Length;i++) {
            var (family,row)=Secondaries[i];
            var table=family+"ItemData";
            if(handle!=path+"Weapons/"+table+"."+table+"|"+row+".Common") continue;
            if(details.Length!=1 || (string)details[0]["sourceHandle"]!=detail+row+".Common")
                throw new InvalidDataException("Second weapon and upgrade record do not match.");
            return i;
        }
        throw new InvalidDataException("Unsupported second weapon. Visit the Hermitorium and empty the second slot.");
    }

    // The listen server equips a copy of the host's loadout while
    // creating the other pawn. Defer slot two only on the disposable
    // host copy. The item, its upgrade record and ownership stay intact.
    internal static void DeferSecondary(string source,string folder) {
        if(Path.GetFullPath(source).Equals(Path.GetFullPath(folder),StringComparison.OrdinalIgnoreCase))
            throw new IOException("A disposable character copy is required.");
        var file=Path.Combine(folder,"Slot_0.json");
        Guard.Direct(file);
        var selected=Path.Combine(source,"Slot_0.json");
        Guard.Direct(selected);
        var sha=Guard.Hash(selected);
        if(Guard.Hash(file)!=sha || Secondary(source)==0 || Id(source)!=Id(folder))
            throw new IOException("Unverified temporary equipment.");
        var data=Read(file);
        var slots=data["Save"]["PlayerController"]["ItemStorage"]["SaveLoadEquippedSlotData"].AsArray()
            .Single(s=>(string)s["equipSlotTag"]=="Type.Item.Weapon");
        int id=(int)slots["equippedSlotIds"][1];
        slots["equippedSlotIds"][1]=-1;
        var next=file+".pending";
        Guard.Direct(next);
        using(var output=new FileStream(next,FileMode.CreateNew,FileAccess.Write))
            JsonSerializer.Serialize(output,data,new JsonSerializerOptions{MaxDepth=512});
        var check=Read(next);
        check["Save"]["PlayerController"]["ItemStorage"]["SaveLoadEquippedSlotData"].AsArray()
            .Single(s=>(string)s["equipSlotTag"]=="Type.Item.Weapon")["equippedSlotIds"][1]=id;
        if(!JsonNode.DeepEquals(Read(selected),check) || Guard.Hash(selected)!=sha || Guard.Hash(file)!=sha)
            throw new IOException("The equipment changed before launch.");
        File.Move(next,file,true);
    }

    // A listen server may serialize the deferred slot from its input file,
    // even though the character equipped the original item in the field.
    // Reconnect just that pointer on a new staging copy. Never create an
    // item, change a nonempty slot or rewrite either input file.
    internal static string RestoreDeferred(string source,string returned,int expected) {
        if(expected<=0 || expected>=Secondaries.Length || Secondary(source)!=expected || Secondary(returned)!=0 ||
           !ReadyForVillage(returned,primaryOnly:true) || Id(source)!=Id(returned))
            throw new InvalidDataException("Cannot confirm the returned weapon.");
        var initial=Path.Combine(source,"Slot_0.json");
        var final=Path.Combine(returned,"Slot_0.json");
        var before=Guard.Hash(initial);
        var after=Guard.Hash(final);
        var old=Read(initial);
        var next=Read(final);
        static JsonNode Bag(JsonNode data) => data["Save"]["PlayerController"]["ItemStorage"];
        static JsonNode Slots(JsonNode data) => Bag(data)["SaveLoadEquippedSlotData"].AsArray()
            .Single(s=>(string)s["equipSlotTag"]=="Type.Item.Weapon")["equippedSlotIds"];
        static JsonNode Item(JsonNode data,int id) => Bag(data)["SaveLoadItemDataContainers"].AsArray()
            .Single(s=>(int)s["slotId"]==id);
        int id=(int)Slots(old)[1];
        if((int)Slots(next)[0]!=(int)Slots(old)[0] ||
           (int)Item(old,id)["detailsId"]!=(int)Item(next,id)["detailsId"] ||
           (string)Item(old,id)["sourceHandle"]!=(string)Item(next,id)["sourceHandle"])
            throw new InvalidDataException("Equipped item identity changed.");
        var restored=Path.Combine(Path.GetDirectoryName(returned),"confirmed-gear");
        Guard.Direct(restored);
        if(Directory.Exists(restored)) throw new IOException("Weapon already reconciled for this visit.");
        Directory.CreateDirectory(restored);
        var file=Path.Combine(restored,"Slot_0.json");
        Guard.Direct(file);
        Slots(next)[1]=id;
        using(var output=new FileStream(file,FileMode.CreateNew,FileAccess.Write))
            JsonSerializer.Serialize(output,next,new JsonSerializerOptions{MaxDepth=512});
        var check=Read(file);
        Slots(check)[1]=-1;
        if(!JsonNode.DeepEquals(check,Read(final)) || Secondary(restored)!=expected ||
           Id(source)!=Id(restored) || before!=Guard.Hash(initial) || after!=Guard.Hash(final))
            throw new InvalidDataException("Equipped item verification failed.");
        return restored;
    }

    // A native Research claim grants access, not an item. Only restore a
    // first Common equip observed in the local authority bag at departure.
    // Fail closed on a stored variant, ambiguous detail ID or occupied slot.
    internal static string ConfirmHomeWeapon(string original,string returned,int code,int slot) {
        static InvalidDataException Bad() => new("Cannot confirm an equipped research reward. Previous character kept.");
        if(code<=0 || code>=Secondaries.Length || slot<1 || slot>65535 ||
           Secondary(original)!=0 || Secondary(returned)!=0 || Id(original)!=Id(returned) ||
           !ReadyForVillage(original,true) || !ReadyForVillage(returned,true)) throw Bad();
        var initial=Path.Combine(original,"Slot_0.json");
        var final=Path.Combine(returned,"Slot_0.json");
        var before=Guard.Hash(initial);
        var after=Guard.Hash(final);
        var a=Read(initial)["Save"];
        var data=Read(final);
        var b=data["Save"];
        var (family,row)=Secondaries[code];
        var project="Research.Weapon."+row;
        var handle="/Game/Gameplay/Research/ResearchProjectsData.ResearchProjectsData|"+project;
        bool Earned(JsonNode save) =>
            (int?)save["Subsystems"]?["Research"]?["SaveLoadResearchedProjects"]?[project]==1 &&
            (int?)save["GameInstance"]?["ProgressManager"]?["IntegerMaps"]?["Progression.Category.Unlocked.Items"]?["map"]?["Type.Item.Weapon."+row]==1;
        JsonNode[] Pending(JsonNode save) =>
            (save["Subsystems"]?["Research"]?["SaveLoadCurrentProjects"]?.AsArray() ?? new JsonArray())
                .Where(p=>(string)p["projectHandle"]==handle).ToArray();
        var active=Pending(a);
        if(!Earned(b) || Pending(b).Length!=0 ||
           !(Earned(a) && active.Length==0 || !Earned(a) && active.Length==1 &&
             (int?)active[0]["questId"]==-1 && (double?)active[0]["timeUnits"]>0)) throw Bad();

        static JsonNode Bag(JsonNode save) => save["PlayerController"]["ItemStorage"];
        static JsonNode Slots(JsonNode save) => Bag(save)["SaveLoadEquippedSlotData"].AsArray()
            .Single(i=>(string)i["equipSlotTag"]=="Type.Item.Weapon")["equippedSlotIds"];
        if((int)Slots(a)[0]!=(int)Slots(b)[0]) throw Bad();
        foreach(var save in new[]{a,b}) {
            var items=Bag(save)["SaveLoadItemDataContainers"].AsArray();
            if(items.Count==0 || items.Max(i=>(int)i["slotId"])!=slot-1 ||
               items.Any(i=>(int?)i["detailsId"]==slot) ||
               Bag(save)["SaveLoadEquippedSlotData"].AsArray().Any(i=>i["equippedSlotIds"].AsArray().Any(id=>(int?)id==slot))) throw Bad();
            foreach(var field in Bag(save).AsObject()) {
                if(field.Value is not JsonArray list) continue;
                if(list.Any(i=>(int?)i["detailsId"]==slot ||
                   ((string)i["sourceHandle"])?.Contains("|"+row+".",StringComparison.Ordinal)==true)) throw Bad();
            }
        }
        const string path="/Game/Gameplay/Inventory/Data/";
        string table=family+"ItemData";
        Bag(b)["SaveLoadItemDataContainers"].AsArray().Add(new JsonObject{
            ["slotId"]=slot,["detailsId"]=slot,["itemCount"]=1,["bStashed"]=false,
            ["dateTimeAdded"]=DateTime.UtcNow.ToString("yyyy.MM.dd-HH.mm.ss",CultureInfo.InvariantCulture),
            ["sourceHandle"]=path+"Weapons/"+table+"."+table+"|"+row+".Common"});
        Bag(b)["SaveLoadWeaponDataDetails"].AsArray().Add(new JsonObject{
            ["detailsId"]=slot,["tierQuestId"]=-1,
            ["sourceHandle"]=path+"ItemDetails/WeaponDataDetails.WeaponDataDetails|"+row+".Common"});
        Slots(b)[1]=slot;
        var folder=Path.Combine(Path.GetDirectoryName(returned),"confirmed-home-weapon");
        Guard.Direct(folder);
        if(Directory.Exists(folder)) throw Bad();
        Directory.CreateDirectory(folder);
        var file=Path.Combine(folder,"Slot_0.json");
        Guard.Direct(file);
        using(var output=new FileStream(file,FileMode.CreateNew,FileAccess.Write))
            JsonSerializer.Serialize(output,data,new JsonSerializerOptions{MaxDepth=512});
        if(!JsonNode.DeepEquals(Read(file),data) || !ReadyForParty(folder) || Secondary(folder)!=code ||
           Id(folder)!=Id(original) || before!=Guard.Hash(initial) || after!=Guard.Hash(final)) throw Bad();
        return folder;
    }

    // The listen server may need to resolve a guest weapon the host
    // has never researched. A return cannot grant the host that weapon.
    internal static void VerifyPersonalGear(string original,string returned,int other) {
        if(other==0) return;
        if(other<1 || other>=Secondaries.Length) throw new InvalidDataException("Invalid guest loadout.");
        string row=Secondaries[other].Row;
        static JsonNode Save(string folder) => Read(Path.Combine(folder,"Slot_0.json"))["Save"];
        static JsonNode Projects(JsonNode save) => save["Subsystems"]?["Research"]?["SaveLoadResearchedProjects"];
        static JsonNode Unlocks(JsonNode save) =>
            save["GameInstance"]?["ProgressManager"]?["IntegerMaps"]?["Progression.Category.Unlocked.Items"]?["map"];
        int Items(JsonNode save) {
            int count=0;
            foreach(var item in save["PlayerController"]["ItemStorage"]["SaveLoadItemDataContainers"].AsArray()) {
                if(((string)item["sourceHandle"])?.Contains("|"+row+".",StringComparison.Ordinal)!=true) continue;
                if((int?)item["itemCount"]!=1)
                    throw new InvalidDataException("Unexpected weapon count. Previous character kept.");
                count++;
            }
            return count;
        }
        var a=Save(original);
        var b=Save(returned);
        var key="Type.Item.Weapon."+row;
        var research="Research.Weapon."+row;
        if(Items(a)!=Items(b) ||
           !JsonNode.DeepEquals(Projects(a)?[research],Projects(b)?[research]) ||
           !JsonNode.DeepEquals(Unlocks(a)?[key],Unlocks(b)?[key]))
            throw new InvalidDataException("Guest equipment changed the host character. The previous character is preserved.");
    }

    // Research history and permanent gear access belong to the local
    // character, including items they left in storage. A changing list
    // of active projects or temporary Arcana is not a loss of ownership.
    internal static void VerifyUnlocks(string original,string returned) {
        static JsonNode Save(string path) => Read(Path.Combine(path,"Slot_0.json"))["Save"];
        static JsonNode History(JsonNode save) =>
            save["Subsystems"]?["Research"]?["SaveLoadResearchedProjects"];
        static JsonNode Gear(JsonNode save) =>
            save["GameInstance"]?["ProgressManager"]?["IntegerMaps"]?["Progression.Category.Unlocked.Items"]?["map"];
        static bool Equipment(string key) =>
            new[]{"Weapon.","Ability.","Ring.","Relic.","Fetish."}.Any(
                prefix=>key.StartsWith("Type.Item."+prefix,StringComparison.Ordinal));
        static void Retained(JsonNode from,JsonNode to,bool gear) {
            if(from==null) return;
            if(from is not JsonObject histories)
                throw new InvalidDataException("Cannot verify research history. Previous character kept.");
            foreach(var entry in histories) {
                if(gear ? !Equipment(entry.Key) : !entry.Key.StartsWith("Research.",StringComparison.Ordinal)) continue;
                if(entry.Value is not JsonValue v || !v.TryGetValue<int>(out var old) || old<0 ||
                   (old>0 && (to?[entry.Key] is not JsonValue value ||
                              !value.TryGetValue<int>(out var current) || current<old)))
                    throw new InvalidDataException("Lost research or equipment access. Previous character kept.");
            }
        }
        var a=Save(original);
        var b=Save(returned);
        Retained(History(a),History(b),false);
        Retained(Gear(a),Gear(b),true);
    }

    // Projects may be cancelled or claimed at home. During a field visit
    // they can advance or complete, but a silent reset loses earned time.
    // Co-op passage and extraction can write stale research even after
    // a native resave. Reconcile only the elapsed time of matching local
    // projects. A claim, item or permanent unlock must come from the game.
    internal static string CarryResearch(string original,string returned,string token,string receipt) {
        const string prefix="/Game/Gameplay/Research/ResearchProjectsData.ResearchProjectsData|";
        static InvalidDataException Bad() => new("Cannot verify personal research time. Previous character kept.");
        static JsonArray Active(JsonNode save) =>
            save["Save"]?["Subsystems"]?["Research"]?["SaveLoadCurrentProjects"]?.AsArray() ?? new JsonArray();
        static double Number(string text) {
            if(!double.TryParse(text,NumberStyles.Float,CultureInfo.InvariantCulture,out var n) ||
               !double.IsFinite(n) || n<0 || n>100000) throw Bad();
            return n;
        }
        var source=Path.Combine(original,"Slot_0.json");
        var active=Active(Read(source));
        var timed=active.Where(row=>(int?)row["questId"]==-1).ToArray();
        if(receipt==null && timed.Length==0) return returned;
        if(receipt==null || receipt.Length>2048 || !receipt.StartsWith(token+" ",StringComparison.Ordinal) ||
           !receipt.EndsWith('!') || !Guid.TryParseExact(token,"N",out var key) || key==Guid.Empty ||
           Id(original)!=Id(returned)) throw Bad();
        var path=Path.Combine(returned,"Slot_0.json");
        var snapshot=Guard.Hash(path);
        var result=Read(path);
        var after=Active(result);
        var seen=new System.Collections.Generic.HashSet<string>(StringComparer.Ordinal);
        bool changed=false;
        foreach(var line in receipt[(token.Length+1)..^1].Split('|')) {
            var parts=line.Split(',');
            if(parts.Length!=3 || !Regex.IsMatch(parts[0],@"\AResearch\.[a-zA-Z0-9_.]{1,81}\z") ||
               !seen.Add(parts[0])) throw Bad();
            var handle=prefix+parts[0];
            var first=active.Where(row=>(string)row["projectHandle"]==handle).ToArray();
            var last=after.Where(row=>(string)row["projectHandle"]==handle).ToArray();
            if(first.Length!=1 || last.Length!=1 || (int?)first[0]["questId"]!=-1 || (int?)last[0]["questId"]!=-1) throw Bad();
            double time=Number(parts[1]),max=Number(parts[2]);
            double start=(double)first[0]["timeUnits"],end=(double)last[0]["timeUnits"];
            if(max<=0 || time>max || start<0 || end<0 || time+0.0001<start || end>max+0.0001) throw Bad();
            if(time>end) {
                last[0]["timeUnits"]=time;
                changed=true;
            }
        }
        if(seen.Count!=timed.Length) throw Bad();
        if(!changed) return returned;
        string folder=Path.Combine(Path.GetDirectoryName(returned),"confirmed-research");
        Guard.Direct(folder);
        if(Directory.Exists(folder)) throw Bad();
        Directory.CreateDirectory(folder);
        var file=Path.Combine(folder,"Slot_0.json");
        Guard.Direct(file);
        using(var output=new FileStream(file,FileMode.CreateNew,FileAccess.Write,FileShare.None))
            JsonSerializer.Serialize(output,result,new JsonSerializerOptions{MaxDepth=512});
        if(Guard.Hash(path)!=snapshot || Id(folder)!=Id(original)) throw Bad();
        VerifyProjects(original,folder);
        return folder;
    }

    internal static void VerifyProjects(string original,string returned) {
        static JsonNode Research(string path) =>
            Read(Path.Combine(path,"Slot_0.json"))["Save"]?["Subsystems"]?["Research"];
        const string data="/Game/Gameplay/Research/ResearchProjectsData.ResearchProjectsData|";
        static double Units(JsonNode project) {
            if(project?["timeUnits"] is JsonValue value && value.TryGetValue<double>(out var units) &&
               double.IsFinite(units) && units>=0) return units;
            throw new InvalidDataException("Invalid project progress. Previous character kept.");
        }
        var a=Research(original);
        if(a?["SaveLoadCurrentProjects"] is not JsonArray {Count:>0} started) return;
        var b=Research(returned);
        var active=b?["SaveLoadCurrentProjects"] as JsonArray ?? new JsonArray();
        foreach(var item in started) {
            var handle=(string)item?["projectHandle"];
            if(handle==null || !handle.StartsWith(data+"Research.",StringComparison.Ordinal) ||
                started.Count(row=>(string)row?["projectHandle"]==handle)!=1)
                throw new InvalidDataException("Cannot identify the active project. Previous character kept.");
            var name=handle[data.Length..];
            var found=active.Where(row=>(string)row?["projectHandle"]==handle).ToArray();
            int old=(int?)a["SaveLoadResearchedProjects"]?[name] ?? 0;
            int now=(int?)b?["SaveLoadResearchedProjects"]?[name] ?? 0;
            if(found.Length==0 && now>old) continue;
            if(found.Length!=1 || Units(found[0])<Units(item))
                throw new InvalidDataException("Research progress lost during travel. Previous character kept.");
        }
    }

    static string ProjectName(string id) => id switch {
        "Research.Weapon.HandCannon.Light"=>"Light hand cannon",
        "Research.Weapon.HandCannon.Heavy"=>"Heavy hand cannon",
        "Research.Weapon.Shotgun.Medium"=>"Medium Shotgun",
        "Research.Weapon.AutoRifle.Heavy"=>"Heavy Auto Rifle",
        _=>id!=null && Regex.IsMatch(id,@"\AResearch\.[a-zA-Z0-9_\.]{1,80}\z")
            ? id["Research.".Length..].Replace('.',' ') : "Project"
    };

    internal static string ProjectSummary(string path) {
        var save=Read(Path.Combine(path,"Slot_0.json"))["Save"];
        var data=save?["Subsystems"]?["Research"];
        var done=data?["SaveLoadResearchedProjects"];
        var access=save?["GameInstance"]?["ProgressManager"]?["IntegerMaps"]?["Progression.Category.Unlocked.Items"]?["map"];
        static bool Positive(JsonNode n) => n is JsonValue v && v.TryGetValue<int>(out var i) && i>0;
        var unlocked=Secondaries.Skip(1).Where(item=>Positive(done?["Research.Weapon."+item.Row]) &&
            Positive(access?["Type.Item.Weapon."+item.Row])).Select(item=>ProjectName("Research.Weapon."+item.Row)).ToArray();
        var summary=unlocked.Length>0 ? " Research unlocked • "+string.Join(", ",unlocked)+"." : "";
        if(data?["SaveLoadCurrentProjects"] is not JsonArray {Count:>0} projects) return summary;
        var parts=projects.Select(row=>{
            var id=((string)row?["projectHandle"])?.Split('|').LastOrDefault();
            var label=ProjectName(id);
            var units=row?["timeUnits"];
            return units is JsonValue n && n.TryGetValue<double>(out var v) && double.IsFinite(v) && v>=0
                ? $"{label} ({v:0.##} time units)" : label;
        });
        return summary+" Saved research • "+string.Join(", ",parts)+".";
    }

    // Permanent equipment brought into an expedition must still belong to
    // the same character on return. Preserve the matching definition and
    // let quest counters and legitimate new drops change independently.
    internal static void VerifyFieldItems(string source,string candidate) {
        static JsonNode Bag(string path) => Read(Path.Combine(path,"Slot_0.json"))["Save"]["PlayerController"]["ItemStorage"];
        static JsonNode Item(JsonNode bag,int slot) {
            var rows=bag["SaveLoadItemDataContainers"].AsArray().Where(i=>(int?)i["slotId"]==slot).ToArray();
            if(rows.Length!=1 || (int?)rows[0]["itemCount"]!=1 || string.IsNullOrEmpty((string)rows[0]["sourceHandle"]))
                throw new InvalidDataException("Personal equipment missing or ambiguous. Previous character kept.");
            return rows[0];
        }
        static string Definition(JsonNode bag,string table,int id) {
            if(bag[table] is not JsonArray rows) return null;
            string handle=null;
            foreach(var row in rows) {
                if((int?)row?["detailsId"]!=id) continue;
                var name=(string)row["sourceHandle"];
                if(handle!=null || string.IsNullOrEmpty(name))
                    throw new InvalidDataException("Ambiguous equipment detail. Previous character kept.");
                handle=name;
            }
            return handle;
        }
        var before=Bag(source);
        var after=Bag(candidate);
        foreach(var group in before["SaveLoadEquippedSlotData"].AsArray()) {
            var kind=(string)group["equipSlotTag"];
            if(kind is not ("Type.Item.Weapon" or "Type.Item.Ability.Melee" or "Type.Item.Ability.Spell.Light" or
                "Type.Item.Ability.Spell.Heavy" or "Type.Item.Ring" or "Type.Item.Relic" or "Type.Item.Fetish")) continue;
            var slots=group["equippedSlotIds"].AsArray();
            if(!slots.Any(id=>(int?)id>=0)) continue;
            var matches=after["SaveLoadEquippedSlotData"].AsArray()
                .Where(entry=>(string)entry?["equipSlotTag"]==kind).ToArray();
            if(matches.Length!=1 || matches[0]["equippedSlotIds"] is not JsonArray equipped)
                throw new InvalidDataException("An equipment slot is missing or ambiguous. Previous character kept.");
            for(int index=0;index<slots.Count;index++) {
                int slot=(int)slots[index];
                if(slot==-1) continue;
                // Retaining the bag entry is not enough. The same item must
                // still be equipped when this expedition returns to home.
                if(slot<0 || index>=equipped.Count || (int?)equipped[index]!=slot)
                    throw new InvalidDataException("An equipped item lost its slot. Previous character kept.");
                var item=Item(before,slot);
                var kept=Item(after,slot);
                if((string)item["sourceHandle"]!=(string)kept["sourceHandle"] ||
                   (int?)item["detailsId"]!=(int?)kept["detailsId"])
                    throw new InvalidDataException("An equipped item was replaced on the expedition. Previous character kept.");
                if(item["detailsId"]==null || (int)item["detailsId"]<0) continue;
                int id=(int)item["detailsId"];
                string table=kind=="Type.Item.Weapon" ? "SaveLoadWeaponDataDetails" :
                    kind.StartsWith("Type.Item.Ability.",StringComparison.Ordinal) ? "SaveLoadAbilityItemDataDetails" :
                    "SaveLoadItemDataDetails";
                // Some items have no separate detail. When the original has
                // one, retaining the number alone can hide a lost upgrade.
                var handle=Definition(before,table,id);
                if(handle!=null && Definition(after,table,id)!=handle)
                    throw new InvalidDataException("Personal equipment details changed. Previous character kept.");
            }
        }
    }

    internal static bool ReadyForParty(string folder) {
        if(!ReadyForVillage(folder)) return false;
        try { return Secondary(folder)<Secondaries.Length; }
        catch(InvalidDataException) { return false; }
    }

    // The primary must stay in slot one throughout the campaign.
    internal static bool ReadyForVillage(string folder,bool primaryOnly=false) {
        var data=Read(Path.Combine(folder,"Slot_0.json"));
        var bag=data["Save"]?["PlayerController"]?["ItemStorage"];
        if (bag?["SaveLoadEquippedSlotData"] is not JsonArray gear ||
            bag["SaveLoadItemDataContainers"] is not JsonArray items) return false;
        var weapons=gear.Where(i=>(string)i?["equipSlotTag"]=="Type.Item.Weapon").ToArray();
        if(weapons.Length!=1 || weapons[0]["equippedSlotIds"] is not JsonArray {Count:>0} ids ||
            ids[0]==null || (int)ids[0]<0) return false;
        // During listen-server login the temporary host copy must still
        // have an empty secondary. Verify this again before reconciling.
        if(primaryOnly && (ids.Count!=3 || (int?)ids[1]!=-1 || (int?)ids[2]!=-1)) return false;
        var first=items.Where(i=>(int?)i?["slotId"]==(int)ids[0]).ToArray();
        return first.Length==1 && (bool?)first[0]["bStashed"]==false &&
            (string)first[0]["sourceHandle"]=="/Game/Gameplay/Inventory/Data/Weapons/HandCannonsItemData.HandCannonsItemData|HandCannon.Medium.Common";
    }

    internal static string Get(string store, string preset, bool create) {
        string index = Path.Combine(store,"current.txt");
        Guard.Direct(index);
        if (File.Exists(index)) {
            var key = File.ReadAllText(index);
            if (!Regex.IsMatch(key, @"\A[0-9a-f]{32}\z")) throw new InvalidDataException("Invalid co-op save index. Existing files preserved.");
            var selected = Path.Combine(store,key);
            Id(selected);
            return selected;
        }
        if (Directory.Exists(store) && Directory.EnumerateFileSystemEntries(store).Any())
            throw new IOException("Co-op files exist without a valid index. Keep this folder and extract a fresh copy elsewhere.");
        if (!create) return null;
        var character = Read(preset);
        string now = DateTime.UtcNow.ToString("yyyy.MM.dd-HH.mm.ss", CultureInfo.InvariantCulture);
        string guid = Guid.NewGuid().ToString("N").ToUpperInvariant();
        character["GUID"] = guid;
        character["LastPlayedDate"] = now;
        foreach (var item in character["Save"]["PlayerController"]["ItemStorage"]["SaveLoadItemDataContainers"].AsArray())
            item["dateTimeAdded"] = now;

        // Publish the pointer only after verifying the new character. No replacement
        // on concurrent creation, damaged profiles, or partial previous saves.
        string revision = Guid.NewGuid().ToString("N");
        string dir = Path.Combine(store,revision);
        string slot = Path.Combine(dir,"Slot_0.json");
        string temp = Path.Combine(store,revision+".pending");
        Guard.Direct(slot);
        Guard.Direct(temp);
        Directory.CreateDirectory(dir);
        using (var file = new FileStream(slot,FileMode.CreateNew,FileAccess.Write))
            JsonSerializer.Serialize(file,character);
        if (Id(dir) != guid) throw new InvalidDataException("The new character could not be verified.");
        using (var file = new FileStream(temp,FileMode.CreateNew,FileAccess.Write))
            file.Write(System.Text.Encoding.ASCII.GetBytes(revision));
        File.Move(temp,index);
        return dir;
    }
}
