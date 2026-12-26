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
