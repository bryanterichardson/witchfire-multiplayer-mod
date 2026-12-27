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
        const string path="/Game/Gameplay/Inventory/Data/Weapons/HandCannonsItemData.HandCannonsItemData|HandCannon.";
        var details=bag["SaveLoadWeaponDataDetails"].AsArray()
            .Where(i=>(int?)i?["detailsId"]==(int)match[0]["detailsId"]).ToArray();
        const string detail="/Game/Gameplay/Inventory/Data/ItemDetails/WeaponDataDetails.WeaponDataDetails|HandCannon.";
        var handle=(string)match[0]["sourceHandle"];
        if(details.Length!=1 || handle==null || !handle.StartsWith(path,StringComparison.Ordinal) ||
           (string)details[0]["sourceHandle"]!=detail+handle[path.Length..])
            throw new InvalidDataException("Second weapon and upgrade record do not match.");
        return handle switch {
            path+"Light.Common" => 1, path+"Heavy.Common" => 2,
            _ => throw new InvalidDataException("Unsupported second weapon. Visit the Hermitorium and empty the second slot.")
        };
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
        if(expected is not (1 or 2) || Secondary(source)!=expected || Secondary(returned)!=0 ||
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

    // The listen server may need to resolve a guest weapon the host
    // has never researched. A return cannot grant the host that weapon.
    internal static void VerifyPersonalGear(string original,string returned,int other) {
        if(other==0) return;
        string kind=other switch {
            1=>"Light",2=>"Heavy",_=>throw new InvalidDataException("Invalid guest loadout.")
        };
        string row="HandCannon."+kind;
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
        try { return Secondary(folder) is 0 or 1 or 2; }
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
