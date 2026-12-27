using System;
using System.IO;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using static System.IO.Path;

namespace WitchfireCoop;

// Keep a new co-op revision only after a confirmed paired return to Base.
// The visit key, local store and returned slot must all come from this launcher.
internal sealed class CoopRevision {
    readonly string store, original, identity, originalHash, visit, candidate;
    string candidateHash;
    string Index => Combine(store,"current.txt");
    static string Slot(string directory) => Combine(directory,"Slot_0.json");

    internal CoopRevision(string localStore,Guid visitKey) {
        if(visitKey==Guid.Empty) throw new InvalidDataException("Missing visit.");
        store=GetFullPath(localStore);
        Guard.Direct(store);
        original=Characters.Get(store,null,false) ?? throw new InvalidDataException("Missing local character.");
        identity=Characters.Id(original);
        originalHash=Guard.Hash(Slot(original));
        visit=visitKey.ToString("N");
        candidate=Combine(store,visit);
        Guard.Direct(candidate);
        if(Directory.Exists(candidate) || File.Exists(candidate)) throw new IOException("Visit already staged.");
    }

    internal string ConfirmEquipment(string returned,bool host,bool home,string receipt,string item=null,int visiting=0) {
        CheckOriginal();
        int expected=Characters.Secondary(original);
        int actual=Characters.Secondary(returned);
        if(expected==0 && actual==0 && receipt==null) return returned;
        int live=receipt switch {
            var s when s==visit+" 0!" => 0,
            var s when s==visit+" 1!" => 1,
            var s when s==visit+" 2!" => 2,
            var s when s==visit+" 3!" => 3,
            var s when s==visit+" 4!" => 4,
            _ => throw new InvalidDataException("No matching equipment confirmation.")
        };
        if(!home && expected!=live) throw new InvalidDataException("Weapon changed away from home.");
        if(live==actual) return returned;
        if(host && home && live>0 && expected==0 && actual==0 && visiting!=live && item!=null) {
            var proof=System.Text.RegularExpressions.Regex.Match(item,@"\A"+visit+" "+live+@",([1-9][0-9]{0,4})!\z");
            if(proof.Success)
                return Characters.ConfirmHomeWeapon(original,returned,live,int.Parse(proof.Groups[1].Value));
        }
        if(!host || expected!=live || live==0 || actual!=0)
            throw new InvalidDataException("Saved equipment did not match your character. Previous character preserved.");
        return Characters.RestoreDeferred(original,returned,live);
    }

    void CheckOriginal() {
        if(Characters.Get(store,null,false)!=original || Characters.Id(original)!=identity ||
           Guard.Hash(Slot(original))!=originalHash)
            throw new IOException("The co-op character changed. Keep both revisions.");
    }

    // Compare the host-confirmed final balances for this one local owner.
    // These are net totals after spending, never the sum of picked-up items.
    // This is one required check, insufficient on its own to approve travel.
    internal readonly record struct Receipt(Guid Visit,string Owner,int Gold,int Tokens,int Witchfire=0);
    internal static bool BalancesMatch(string folder,Receipt expected) {
        if(expected.Visit==Guid.Empty || expected.Gold<0 || expected.Tokens<0 || expected.Witchfire<0 ||
           Characters.Id(folder)!=expected.Owner) return false;
        return Amounts(folder,out var gold,out var tokens,out var fire) &&
               gold==expected.Gold && tokens==expected.Tokens && fire==expected.Witchfire;
    }
    static bool Amounts(string folder,out long gold,out long tokens,out long fire) {
        const string prefix="/Game/Gameplay/Inventory/Data/CurrencyItemsData.CurrencyItemsData|Currency.";
        using var input=File.OpenRead(Slot(folder));
        using var json=JsonDocument.Parse(input,new JsonDocumentOptions{MaxDepth=512});
        var items=json.RootElement.GetProperty("Save").GetProperty("PlayerController")
            .GetProperty("ItemStorage").GetProperty("SaveLoadItemDataContainers");
        gold=tokens=fire=0;
        bool foundFire=false;
        foreach(var item in items.EnumerateArray()) {
            var key=item.GetProperty("sourceHandle").GetString();
            if(string.IsNullOrEmpty(key)) return false;
            if(!key.EndsWith("|Currency.Gold",StringComparison.Ordinal) &&
               !key.EndsWith("|Currency.BoosterToken",StringComparison.Ordinal) &&
               !key.EndsWith("|Currency.Witchfire.Volatile",StringComparison.Ordinal)) continue;
            if(!item.TryGetProperty("itemCount",out var count) || count.ValueKind!=JsonValueKind.Number ||
               !count.TryGetInt32(out int qty) || qty<0) return false;
            if(key==prefix+"Gold") gold+=qty;
            else if(key==prefix+"BoosterToken") tokens+=qty;
            else if(key==prefix+"Witchfire.Volatile" && !foundFire && item.TryGetProperty("bStashed",out var stashed)
                    && stashed.ValueKind==JsonValueKind.False) {
                foundFire=true;
                fire=qty;
            }
            else return false;
        }
        return gold<=99999999 && tokens<=99999999 && fire<=99999999;
    }

    internal static string Describe(string folder) {
        if(!Amounts(folder,out var gold,out var tokens,out var fire) || tokens!=0)
            throw new InvalidDataException("Unexpected co-op inventory. Previous files preserved.");
        int count=Wins(folder),islands=Wins(folder,true);
        string weapons;
        try {
            weapons=Characters.ReadyForVillage(folder) ? Characters.Secondary(folder) switch {
                0=>"Starting hand cannon only.", 1=>"Starting hand cannon and Light.", 2=>"Starting hand cannon and Heavy.",
                3=>"Starter and Medium Shotgun.", 4=>"Starter and Heavy Auto Rifle.",
                _=>"Check your loadout in B."
            } : "Check your loadout in B.";
        } catch(InvalidDataException) { weapons="Check your loadout in B."; }
        return $"Your level {Ranks.Read(folder).Level} co-op character has {fire} Witchfire, {gold} gold and {count} successful Village return{(count==1?"":"s")}."+
            (islands>0 ? $" Island returns {islands}." : "")+" "+weapons+Characters.ProjectSummary(folder);
    }

    // Navigation charts are permanent adventure items. Accept only the
    // game's exact item, on the current character, at most once.
    internal static bool TowerChart(string folder) {
        const string row="/Game/Gameplay/Inventory/Data/AdventureItemsData.AdventureItemsData|NavigationChart.Tower";
        using var input=File.OpenRead(Slot(folder));
        using var json=JsonDocument.Parse(input,new JsonDocumentOptions{MaxDepth=512});
        var items=json.RootElement.GetProperty("Save").GetProperty("PlayerController")
            .GetProperty("ItemStorage").GetProperty("SaveLoadItemDataContainers");
        bool found=false;
        foreach(var item in items.EnumerateArray()) {
            if(item.GetProperty("sourceHandle").GetString()!=row) continue;
            if(found || item.GetProperty("itemCount").GetInt32()!=1 || item.GetProperty("bStashed").GetBoolean())
                throw new InvalidDataException("Unexpected Island navigation chart.");
            found=true;
        }
        return found;
    }

    internal static int Wins(string folder,bool island=false) => Counter(folder,island ? "Level.Tower" : "Level.Village");
    static int Counter(string folder,string level) {
        Guard.Direct(Slot(folder));
        using var input=File.OpenRead(Slot(folder));
        using var json=JsonDocument.Parse(input,new JsonDocumentOptions{MaxDepth=512});
        var maps=json.RootElement.GetProperty("Save").GetProperty("GameInstance")
            .GetProperty("ProgressManager").GetProperty("IntegerMaps");
        if(!maps.TryGetProperty("Progression.Category.Levels.Extractions",out var levels) ||
           !levels.GetProperty("map").TryGetProperty(level,out var count)) return 0;
        if(!count.TryGetInt32(out int wins) || wins<0) throw new InvalidDataException("Unexpected expedition progress.");
        return wins;
    }

    // A tutorial passage has no extraction bonus. Its native return must
    // leave the win counters alone and save this character's own balances.
    internal Selection PreparePassage(string returned,int count,int gold,int opening,int fire,int openingFire) {
        CheckOriginal();
        var key=Guid.ParseExact(visit,"N");
        if(opening<0 || opening>gold || openingFire<0 || openingFire>fire ||
           !BalancesMatch(original,new Receipt(key,identity,opening,0,openingFire)))
            throw new InvalidDataException("Incorrect starting balance for Outskirts.");
        bool Matches(string folder) => Ranks.Read(folder)==Ranks.Read(original) &&
            Characters.ReadyForVillage(folder) && Characters.Secondary(folder)==Characters.Secondary(original) &&
            Wins(folder)==Wins(original) && Wins(folder,true)==Wins(original,true) &&
            Counter(folder,"Level.Prologue")==count;
        if(Counter(original,"Level.Prologue")!=count || !Matches(returned))
            throw new InvalidDataException("Outskirts changed a rank, weapon or expedition counter.");
        if(Guard.Hash(Slot(returned))==originalHash)
            return PrepareHome(returned,opening,openingFire,gold,fire);
        Stage(returned,new Receipt(key,identity,gold,0,fire),fromField:true);
        if(!Matches(candidate)) {
            candidateHash=null;
            throw new InvalidDataException("Unexpected progression after the passage.");
        }
        return Reserve();
    }

    internal void StageExtraction(string returned,int wins,int gold,int opening,int fire,int openingFire,bool island=false) {
        CheckOriginal();
        if(opening<0 || opening>gold || openingFire<0 || openingFire>fire ||
           !BalancesMatch(original,new Receipt(Guid.ParseExact(visit,"N"),identity,opening,0,openingFire)))
            throw new InvalidDataException("The starting balance differs from the selected co-op character.");
        if(wins<=0 || wins-1!=Wins(original,island) || wins!=Wins(returned,island) ||
           Wins(original,!island)!=Wins(returned,!island))
            throw new InvalidDataException("The game did not save exactly one new extraction on the selected map.");
        if(Characters.Secondary(returned)!=Characters.Secondary(original) || !Characters.ReadyForVillage(returned))
            throw new InvalidDataException("Equipped weapons changed on the expedition. Original character preserved.");
        if(Ranks.Read(returned)!=Ranks.Read(original))
            throw new InvalidDataException("Your allocated stats changed while travelling. Original character preserved.");
        Stage(returned,new Receipt(Guid.ParseExact(visit,"N"),identity,gold,0,fire),fromField:true);
        if(Wins(candidate,island)!=wins || Wins(candidate,!island)!=Wins(original,!island) ||
           Characters.Secondary(candidate)!=Characters.Secondary(original) || !Characters.ReadyForVillage(candidate) ||
           Ranks.Read(candidate)!=Ranks.Read(original)) {
            candidateHash=null;
            throw new InvalidDataException("Unexpected level or extraction count. Previous character preserved.");
        }
    }

    // Base is a personal session. Only a stable in-game save can commit
    // spending. Never turn this route into an expedition, reward or refund.
    internal void StageBase(string returned,int initialGold,int initialFire,int gold,int fire,int confirmedWeapon) {
        CheckOriginal();
        var key=Guid.ParseExact(visit,"N");
        if(gold>initialGold || fire>initialFire ||
           !BalancesMatch(original,new Receipt(key,identity,initialGold,0,initialFire)))
            throw new InvalidDataException("Unexpected Hermitorium balance. Previous character preserved.");
        if(Ranks.Read(returned).Level<Ranks.Read(original).Level)
            throw new InvalidDataException("Lower character level. Previous character preserved.");
        if(Wins(returned)!=Wins(original) || Wins(returned,true)!=Wins(original,true) || !Characters.ReadyForVillage(returned))
            throw new InvalidDataException("Keep the starter hand cannon in the first weapon slot and stay at home. Previous character preserved.");
        int selected=Characters.Secondary(returned);
        if(selected!=confirmedWeapon)
            throw new InvalidDataException("Witchfire saved a different loadout. Your previous character is unchanged.");
        Stage(returned,new Receipt(key,identity,gold,0,fire));
        if(Characters.Secondary(candidate)!=selected || Wins(candidate)!=Wins(original) || Wins(candidate,true)!=Wins(original,true) || Ranks.Read(candidate).Level<Ranks.Read(original).Level || !Characters.ReadyForVillage(candidate)) {
            candidateHash=null;
            throw new InvalidDataException("Your preparation changed before saving.");
        }
    }

    // Prepare only after the game has closed. Copy the one current slot.
    // Save backups from an interrupted visit must never replace this slot.
    internal void Stage(string returned,Receipt expected,bool fromField=false) {
        CheckOriginal();
        if(expected.Visit.ToString("N")!=visit || expected.Owner!=identity || Characters.Id(returned)!=identity)
            throw new InvalidDataException("Different returning visit or character.");
        if(!TowerChart(returned) && TowerChart(original)) throw new InvalidDataException("Island chart lost during travel.");
        var source=Slot(returned);
        string hash=Guard.Hash(source);
        if(Characters.VillageSeed(returned)!=Characters.VillageSeed(original))
            throw new InvalidDataException("The expedition seed changed. Previous character preserved.");
        if(hash==originalHash) throw new InvalidDataException("No new character state.");
        if(!BalancesMatch(returned,expected)) throw new InvalidDataException("Unconfirmed personal balances.");
        if(Directory.Exists(candidate)) throw new IOException("Visit already staged.");
        Directory.CreateDirectory(candidate);
        Guard.Direct(Slot(candidate));
        using(var input=File.OpenRead(source))
        using(var output=new FileStream(Slot(candidate),FileMode.CreateNew,FileAccess.Write,FileShare.None)) {
            input.CopyTo(output);
            output.Flush(true);
        }
        if(Characters.Id(candidate)!=identity || Guard.Hash(Slot(candidate))!=hash)
            throw new IOException("Unverified return.");
        Characters.VerifyUnlocks(original,candidate);
        if(fromField) {
            Characters.VerifyFieldItems(original,candidate);
            Characters.VerifyProjects(original,candidate);
        }
        candidateHash=hash;
    }

    // Secure each local selection before we tell the peer it can commit.
    // Pending pointers have no effect on startup. Each new attempt has a
    // fresh visit ID and cannot reuse an interrupted pointer.
    // The paired Base save can record the new level alongside stale
    // attributes or the old balance. Accept only the local pawn's stable
    // purchase, with the game's exact cost, on a separate staging copy.
    internal string Purchased(string returned,Ranks after,int opening,int fire,int cost,int gnosis,int progress) {
        CheckOriginal();
        if(cost<=0 || fire<0 || opening<fire || cost!=opening-fire || Characters.Id(returned)!=identity ||
            !Amounts(original,out _,out _,out var initial) || initial!=opening ||
            !Amounts(returned,out _,out _,out var recorded) || (recorded!=fire && recorded!=opening))
            throw new InvalidDataException("Unexpected Ascension balance or character.");
        var before=Ranks.Read(original);
        var source=Slot(returned);
        var hash=Guard.Hash(source);
        var node=JsonNode.Parse(File.ReadAllText(source),null,new JsonDocumentOptions{MaxDepth=512});
        int[] Values(Ranks r) => new[]{r.Flesh,r.Mind,r.Blood,r.Witchery,r.Arsenal,r.Faith};
        string[] keys={"FleshLevel","MindLevel","BloodLevel","WitcheryLevel","ArsenalLevel","FaithLevel"};
        int[] old=Values(before),next=Values(after);
        if(after.Level<=before.Level || (int?)node["PlayerLevel"]!=after.Level)
            throw new InvalidDataException("Ascension level was not confirmed by the game.");
        var stats=node["Save"]["Player"]["AbilitySystem"]["SaveLoadPropertyValues"];
        bool changed=false;
        for(int i=0;i<keys.Length;i++) {
            int? actual=(int?)stats[keys[i]];
            if(next[i]<old[i] || next[i]>100 || actual!=next[i] && actual!=old[i])
                throw new InvalidDataException("Unexpected Ascension ranks.");
            if(actual==next[i]) continue;
            stats[keys[i]]=next[i];
            changed=true;
        }
        var prior=JsonNode.Parse(File.ReadAllText(Slot(original)),null,new JsonDocumentOptions{MaxDepth=512})
            ["Save"]["Player"]["AbilitySystem"]["SaveLoadPropertyValues"];
        void Counter(string key,int target) {
            int? n=(int?)stats[key];
            if(n==target) return;
            if(n==null || n!=(int?)prior[key]) throw new InvalidDataException("Unexpected Ascension counters.");
            stats[key]=target;
            changed=true;
        }
        if(gnosis!=(int?)prior["GnosisLevel"] || progress<0 || progress>999 ||
            (int?)prior["AvailableLevelPoints"]!=0 || (int?)prior["LevelPoints"]!=before.Level-1 ||
            (int?)prior["GnosisLevelUpCounter"]+after.Level-before.Level!=progress)
            throw new InvalidDataException("Unexpected Gnosis progress.");
        Counter("LevelPoints",after.Level-1);
        Counter("AvailableLevelPoints",0);
        Counter("GnosisLevel",gnosis);
        Counter("GnosisLevelUpCounter",progress);
        if(recorded!=fire) {
            const string row="/Game/Gameplay/Inventory/Data/CurrencyItemsData.CurrencyItemsData|Currency.Witchfire.Volatile";
            var items=node["Save"]["PlayerController"]["ItemStorage"]["SaveLoadItemDataContainers"].AsArray();
            foreach(var item in items) if((string)item["sourceHandle"]==row) {
                item["itemCount"]=fire;
                changed=true;
                break;
            }
        }
        if(Guard.Hash(source)!=hash) throw new IOException("Home save changed.");
        if(!changed) return returned;
        string verified=Combine(GetDirectoryName(returned),"purchase-"+visit);
        Guard.Direct(verified);
        if(Directory.Exists(verified)) throw new IOException("Unexpected existing purchase.");
        Directory.CreateDirectory(verified);
        Guard.Direct(Slot(verified));
        using(var output=new FileStream(Slot(verified),FileMode.CreateNew,FileAccess.Write,FileShare.None)) {
            JsonSerializer.Serialize(output,node,new JsonSerializerOptions{MaxDepth=512});
            output.Flush(true);
        }
        if(Characters.Id(verified)!=identity || Ranks.Read(verified)!=after ||
            !Amounts(verified,out _,out _,out var paid) || paid!=fire)
            throw new InvalidDataException("Unverified Ascension purchase.");
        return verified;
    }

    // A player who made no changes at home may get byte-identical data.
    // Hold the same writer lock, but do not publish a duplicate revision.
    internal Selection PrepareHome(string returned,int initialGold,int initialFire,int gold,int fire,bool chart=false) {
        CheckOriginal();
        if(chart && !TowerChart(returned)) throw new InvalidDataException("The shared Island chart was not saved.");
        if(Guard.Hash(Slot(returned))==originalHash) {
            var receipt=new Receipt(Guid.ParseExact(visit,"N"),identity,gold,0,fire);
            if(initialGold!=gold || initialFire!=fire || !BalancesMatch(returned,receipt) ||
               candidateHash!=null || Directory.Exists(candidate))
                throw new IOException("Home balances were not saved.");
            return new Selection(this,true);
        }
        // The paired return already passed ConfirmEquipment in Homecoming.
        StageBase(returned,initialGold,initialFire,gold,fire,Characters.Secondary(returned));
        return Reserve();
    }

    internal sealed class Selection : IDisposable {
        readonly CoopRevision revision;
        readonly string pending,previous;
        readonly FileStream writer;
        bool retired;
        readonly bool keep;
        internal Selection(CoopRevision current,bool unchanged=false) {
            keep=unchanged;
            revision=current;
            if(!keep && current.candidateHash==null) throw new IOException("No staged character.");
            var gate=Combine(current.store,"selection.lock");
            pending=Combine(current.store,current.visit+".pending");
            previous=Combine(current.store,current.visit+".previous");
            Guard.Direct(gate);
            Guard.Direct(pending);
            Guard.Direct(previous);
            writer=new FileStream(gate,FileMode.OpenOrCreate,FileAccess.ReadWrite,FileShare.None);
            try {
                current.CheckOriginal();
                if(File.Exists(previous) || Directory.Exists(previous))
                    throw new IOException("Repeated return.");
                if(keep) { Verify(); return; }
                using(var next=new FileStream(pending,FileMode.CreateNew,FileAccess.Write,FileShare.None)) {
                    next.Write(Encoding.ASCII.GetBytes(current.visit));
                    next.Flush(true);
                }
                Verify();
            } catch { writer.Dispose(); throw; }
        }
        internal void Verify() {
            if(retired) throw new IOException("Return already closed.");
            revision.CheckOriginal();
            Guard.Direct(pending);
            Guard.Direct(previous);
            if(keep) {
                if(File.Exists(previous) || Directory.Exists(previous) || File.Exists(pending) || Directory.Exists(pending) ||
                   Directory.Exists(revision.candidate) || revision.candidateHash!=null)
                    throw new IOException("Conflicting character preparation.");
                return;
            }
            if(File.Exists(previous) || Directory.Exists(previous) || new FileInfo(pending).Length!=32 ||
               File.ReadAllText(pending)!=revision.visit || Characters.Id(revision.candidate)!=revision.identity ||
               Guard.Hash(Slot(revision.candidate))!=revision.candidateHash)
                throw new IOException("Changed or repeated return.");
        }
        internal void Publish() {
            Verify();
            retired=true;
            if(keep) return;
            File.Replace(pending,revision.Index,previous);
            if(Characters.Get(revision.store,null,false)!=revision.candidate ||
               Guard.Hash(Slot(revision.candidate))!=revision.candidateHash)
                throw new IOException("Review the saved selection before continuing.");
        }
        public void Dispose() { retired=true; writer.Dispose(); }
    }
    internal Selection Reserve() => new(this);
    internal void SelectAfterReturn() {
        using var selection=Reserve();
        selection.Publish();
    }
}
