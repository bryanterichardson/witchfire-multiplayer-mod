using System;
using System.IO;
using System.Text.Json.Nodes;
using static System.IO.Path;
using WitchfireCoop;

public static class RevisionTests {
    static void Require(bool ok,string what) {
        if(!ok) throw new Exception("Revision test failed. "+what);
    }
    static void Reject(Action attempt,string what) {
        try { attempt(); }
        catch(IOException) { return; }
        catch(InvalidDataException) { return; }
        throw new Exception("Should have refused "+what);
    }
    static string Slot(string dir) => Combine(dir,"Slot_0.json");
    static string Selected(string store) => Characters.Get(store,null,false);
    static string Modified(string from,string to,int testValue,int gold=0,int tokens=0,int? wins=null,int fire=0) {
        Directory.CreateDirectory(to);
        var node=JsonNode.Parse(File.ReadAllText(Slot(from)));
        node["GameTime"]=testValue;
        if(wins.HasValue) node["Save"]["GameInstance"]["ProgressManager"]["IntegerMaps"]["Progression.Category.Levels.Extractions"]=
            new JsonObject { ["map"]=new JsonObject{["Level.Village"]=wins.Value} };
        var items=node["Save"]["PlayerController"]["ItemStorage"]["SaveLoadItemDataContainers"].AsArray();
        foreach(var (row,count) in new[]{("Gold",gold),("BoosterToken",tokens),("Witchfire.Volatile",fire)}) {
            if(count==0) continue;
            items.Add(new JsonObject {
                ["sourceHandle"]="/Game/Gameplay/Inventory/Data/CurrencyItemsData.CurrencyItemsData|Currency."+row,
                ["itemCount"]=count,["bStashed"]=false
            });
        }
        using(var output=new FileStream(Slot(to),FileMode.CreateNew,FileAccess.Write))
            System.Text.Json.JsonSerializer.Serialize(output,node);
        return to;
    }

    // A controlled test gave the guest one confirmed gold stack and one
    // token with no spending. Compare the actual closed slots read-only.
    public static void CheckUnbanked(string stage,int gold,int tokens) {
        var visit=Guid.ParseExact(GetFileName(stage),"N");
        Require(gold>0 && tokens>0,"missing exercise quantities");
        foreach(string side in new[]{"Host","Guest"}) {
            string folder=Combine(stage,side,"Witchfire","Saved","SaveGames");
            var zero=new CoopRevision.Receipt(visit,Characters.Id(folder),0,0);
            Require(CoopRevision.BalancesMatch(folder,zero),"unexpected saved rewards");
            Require(!CoopRevision.BalancesMatch(folder,zero with {Gold=gold}),"unearned saved gold");
            Require(!CoopRevision.BalancesMatch(folder,zero with {Tokens=tokens}),"unearned saved tokens");
        }
    }

    // Always start two brand-new characters under an empty synthetic tree.
    static void Equipment(string root,string preset,string kind,int code) {
        var store=Combine(root,kind);
        var original=Characters.Get(store,preset,true);
        var data=JsonNode.Parse(File.ReadAllText(Slot(original)));
        var bag=data["Save"]["PlayerController"]["ItemStorage"];
        const string prefix="/Game/Gameplay/Inventory/Data/";
        string row="|HandCannon."+kind+".Common";
        bag["SaveLoadItemDataContainers"].AsArray().Add(new JsonObject {
            ["slotId"]=20,["detailsId"]=21,["itemCount"]=1,["bStashed"]=false,
            ["sourceHandle"]=prefix+"Weapons/HandCannonsItemData.HandCannonsItemData"+row
        });
        bag["SaveLoadWeaponDataDetails"].AsArray().Add(new JsonObject {
            ["detailsId"]=21,["sourceHandle"]=prefix+"ItemDetails/WeaponDataDetails.WeaponDataDetails"+row
        });
        foreach(var slot in bag["SaveLoadEquippedSlotData"].AsArray())
            if((string)slot["equipSlotTag"]=="Type.Item.Weapon") slot["equippedSlotIds"][1]=20;
        File.WriteAllText(Slot(original),data.ToJsonString());
        var hash=Guard.Hash(Slot(original));
        var visit=Guid.NewGuid();
        string signature=visit.ToString("N")+" "+code+"!";
        var rev=new CoopRevision(store,visit);
        Require(Characters.Secondary(original)==code,"selected weapon");
        Reject(()=>Characters.DeferSecondary(original,original),"defer in place");
        var staged=Combine(root,kind+"Trip","SaveGames");
        Guard.Snapshot(original,staged);
        Characters.DeferSecondary(original,staged);
        Require(Characters.Secondary(staged)==0 && Characters.Secondary(original)==code,"private deferral");
        var deferred=Guard.Hash(Slot(staged));
        Reject(()=>rev.ConfirmEquipment(staged,true,false,null),"missing draw confirmation");
        Reject(()=>rev.ConfirmEquipment(staged,true,false,Guid.NewGuid().ToString("N")+" "+code+"!"),"foreign confirmation");
        Reject(()=>rev.ConfirmEquipment(staged,true,false,visit.ToString("N")+" 0!"),"unequip in field");
        Reject(()=>rev.ConfirmEquipment(staged,false,false,signature),"guest deferral");
        var altered=Modified(staged,Combine(root,kind+"Changed"),135);
        var bad=JsonNode.Parse(File.ReadAllText(Slot(altered)));
        foreach(var item in bad["Save"]["PlayerController"]["ItemStorage"]["SaveLoadItemDataContainers"].AsArray())
            if((int?)item["slotId"]==20) item["detailsId"]=55;
        File.WriteAllText(Slot(altered),bad.ToJsonString());
        Reject(()=>rev.ConfirmEquipment(altered,true,false,signature),"changed detail link");
        var restored=rev.ConfirmEquipment(staged,true,false,signature);
        Require(Characters.ReadyForParty(restored),"supported loadout");
        Characters.VerifyPersonalGear(original,restored,3-code);
        var fresh=Characters.Get(Combine(root,kind+"Other"),preset,true);
        Reject(()=>Characters.VerifyPersonalGear(fresh,restored,code),"transferred weapon");
        var injected=Modified(original,Combine(root,kind+"Research"),146);
        var grant=JsonNode.Parse(File.ReadAllText(Slot(injected)));
        string foreign=kind=="Light" ? "Heavy" : "Light";
        grant["Save"]["Subsystems"]["Research"]["SaveLoadResearchedProjects"]["Research.Weapon.HandCannon."+foreign]=1;
        File.WriteAllText(Slot(injected),grant.ToJsonString());
        Reject(()=>Characters.VerifyPersonalGear(original,injected,3-code),"transferred research");
        Characters.VerifyPersonalGear(original,restored,code);
        var shared=Modified(original,Combine(root,kind+"Same"),147);
        var same=JsonNode.Parse(File.ReadAllText(Slot(shared)));
        var copies=same["Save"]["PlayerController"]["ItemStorage"]["SaveLoadItemDataContainers"].AsArray();
        var own=copies[copies.Count-1];
        var extra=own.DeepClone();
        extra["slotId"]=22;
        extra["detailsId"]=23;
        copies.Add(extra);
        File.WriteAllText(Slot(shared),same.ToJsonString());
        Reject(()=>Characters.VerifyPersonalGear(original,shared,code),"duplicate visiting weapon if both already own it");
        copies.RemoveAt(copies.Count-1);
        own["itemCount"]=2;
        File.WriteAllText(Slot(shared),same.ToJsonString());
        Reject(()=>Characters.VerifyPersonalGear(original,shared,code),"stacked visiting weapon");
        Require(Characters.Secondary(restored)==code && Characters.Id(restored)==Characters.Id(original),"restore owner selection");
        Reject(()=>rev.ConfirmEquipment(staged,true,false,signature),"duplicate reconciliation");
        Require(Guard.Hash(Slot(original))==hash && Guard.Hash(Slot(staged))==deferred && Selected(store)==original,"source and selection unchanged");
    }

    static void FieldItems(string root,string preset) {
        var store=Combine(root,"Worn");
        var previous=Characters.Get(store,preset,true);
        var input=JsonNode.Parse(File.ReadAllText(Slot(previous)));
        var bag=input["Save"]["PlayerController"]["ItemStorage"];
        int index=50;
        foreach(var group in bag["SaveLoadEquippedSlotData"].AsArray()) {
            string tag=(string)group["equipSlotTag"];
            if(tag is not ("Type.Item.Ability.Spell.Light" or "Type.Item.Ability.Spell.Heavy" or "Type.Item.Ring" or "Type.Item.Relic" or "Type.Item.Fetish")) continue;
            group["equippedSlotIds"][0]=index;
            bag["SaveLoadItemDataContainers"].AsArray().Add(new JsonObject {
                ["slotId"]=index,["itemCount"]=1,["sourceHandle"]="Test|"+tag,["detailsId"]=index++
            });
        }
        Require(index==55,"five accessory and spell records");
        File.WriteAllText(Slot(previous),input.ToJsonString());
        var copy=Modified(previous,Combine(root,"WornNext"),88);
        Characters.VerifyFieldItems(previous,copy);
        foreach(int id in new[]{1,2,50,51,52,53,54}) {
            var changed=input.DeepClone();
            var rows=changed["Save"]["PlayerController"]["ItemStorage"]["SaveLoadItemDataContainers"].AsArray();
            foreach(var item in rows) if((int?)item["slotId"]==id) item["detailsId"]=200;
            File.WriteAllText(Slot(copy),changed.ToJsonString());
            Reject(()=>Characters.VerifyFieldItems(previous,copy),"substituted equipment "+id);
        }
        foreach(var group in bag["SaveLoadEquippedSlotData"].AsArray()) {
            if((int?)group["equippedSlotIds"][0] is not >=0) continue;
            string tag=(string)group["equipSlotTag"];
            var changed=input.DeepClone();
            var slots=changed["Save"]["PlayerController"]["ItemStorage"]["SaveLoadEquippedSlotData"].AsArray();
            var slotIndex=bag["SaveLoadEquippedSlotData"].AsArray().IndexOf(group);
            var item=slots[slotIndex];
            slots.Add(item.DeepClone());
            File.WriteAllText(Slot(copy),changed.ToJsonString());
            Reject(()=>Characters.VerifyFieldItems(previous,copy),"ambiguous slot "+tag);
            slots.RemoveAt(slots.Count-1);
            item["equippedSlotIds"][0]=-1;
            File.WriteAllText(Slot(copy),changed.ToJsonString());
            Reject(()=>Characters.VerifyFieldItems(previous,copy),"lost slot link "+tag);
            slots.RemoveAt(slotIndex);
            File.WriteAllText(Slot(copy),changed.ToJsonString());
            Reject(()=>Characters.VerifyFieldItems(previous,copy),"missing slot "+tag);
        }
        foreach(string table in new[]{"SaveLoadAbilityItemDataDetails","SaveLoadWeaponDataDetails","SaveLoadItemDataDetails"}) {
            var sample=input.DeepClone();
            var entries=sample["Save"]["PlayerController"]["ItemStorage"][table].AsArray();
            if(table=="SaveLoadItemDataDetails")
                entries.Add(new JsonObject { ["detailsId"]=52,["sourceHandle"]="Test|Accessory" });
            var detail=entries[entries.Count-1];
            File.WriteAllText(Slot(previous),sample.ToJsonString());
            detail["tierQuestId"]=17;
            File.WriteAllText(Slot(copy),sample.ToJsonString());
            Characters.VerifyFieldItems(previous,copy);
            entries.Add(detail.DeepClone());
            File.WriteAllText(Slot(copy),sample.ToJsonString());
            Reject(()=>Characters.VerifyFieldItems(previous,copy),"duplicated "+table);
            entries.RemoveAt(entries.Count-1);
            detail["sourceHandle"]="Test|Different";
            File.WriteAllText(Slot(copy),sample.ToJsonString());
            Reject(()=>Characters.VerifyFieldItems(previous,copy),"substituted "+table);
            entries.RemoveAt(entries.Count-1);
            File.WriteAllText(Slot(copy),sample.ToJsonString());
            Reject(()=>Characters.VerifyFieldItems(previous,copy),"lost "+table);
            File.WriteAllText(Slot(previous),input.ToJsonString());
        }
        var lost=Modified(previous,Combine(root,"LostRing"),89,0,0,1);
        var file=JsonNode.Parse(File.ReadAllText(Slot(lost)));
        var items=file["Save"]["PlayerController"]["ItemStorage"]["SaveLoadItemDataContainers"].AsArray();
        items.RemoveAt(items.Count-1);
        File.WriteAllText(Slot(lost),file.ToJsonString());
        var visit=new CoopRevision(store,Guid.NewGuid());
        Reject(()=>visit.StageExtraction(lost,1,0,0,0,0),"lost item at extraction");
        Reject(()=>visit.Reserve(),"selection after item loss");
        Require(Selected(store)==previous,"item loss did not replace original");
    }

    public static void Run(string work,string preset) {
        Guard.Direct(work);
        Guard.Direct(preset);
        string root=Combine(work,"revision-check-"+Guid.NewGuid().ToString("N"));
        if(Directory.Exists(root)) throw new IOException("Occupied test directory");
        Directory.CreateDirectory(root);
        FieldItems(root,preset);
        Equipment(root,preset,"Light",1);
        Equipment(root,preset,"Heavy",2);
        var host=Combine(root,"Host");
        var guest=Combine(root,"Guest");
        var a=Characters.Get(host,preset,true);
        var b=Characters.Get(guest,preset,true);
        var hashA=Guard.Hash(Slot(a));
        var hashB=Guard.Hash(Slot(b));
        Require(Characters.Id(a)!=Characters.Id(b),"same identity");
        var visit=Guid.NewGuid();
        var hostTotals=new CoopRevision.Receipt(visit,Characters.Id(a),1,0);
        var guestTotals=new CoopRevision.Receipt(visit,Characters.Id(b),3,1);
        var returnA=Modified(a,Combine(root,"ReturnA"),101,1,0);
        var returnB=Modified(b,Combine(root,"ReturnB"),202,3,1);
        var h=new CoopRevision(host,visit);
        var g=new CoopRevision(guest,visit);
        Reject(()=>h.Stage(returnB,hostTotals),"partner save");
        Reject(()=>g.Stage(a,guestTotals),"wrong owner");
        Reject(()=>g.Stage(b,guestTotals),"unchanged save");
        Reject(()=>h.SelectAfterReturn(),"absent return");
        Reject(()=>g.Stage(returnB,hostTotals),"other receipt");
        Reject(()=>h.Stage(returnA,hostTotals with {Visit=Guid.NewGuid()}),"other visit");
        Reject(()=>g.Stage(Modified(b,Combine(root,"Missing"),203),guestTotals),"elapsed time alone");
        Reject(()=>g.Stage(Modified(b,Combine(root,"Short"),204,3,0),guestTotals),"missing token");
        Reject(()=>g.Stage(Modified(b,Combine(root,"Double"),205,6,1),guestTotals),"duplicate reward");
        Reject(()=>g.Stage(Modified(b,Combine(root,"Negative"),206,-1,1),guestTotals),"negative quantity");
        var oldVisit=Guid.NewGuid();
        var stale=new CoopRevision(host,oldVisit);
        stale.Stage(Modified(a,Combine(root,"Stale"),303,1,0),hostTotals with {Visit=oldVisit});
        h.Stage(returnA,hostTotals);
        g.Stage(returnB,guestTotals);
        Require(Selected(host)==a && Selected(guest)==b,"staging changed selection");
        Reject(()=>h.Stage(returnA,hostTotals),"repeat staging");
        h.SelectAfterReturn();
        Require(Selected(guest)==b,"host selection changed guest");
        Reject(()=>stale.SelectAfterReturn(),"stale visit overwriting a newer revision");
        g.SelectAfterReturn();
        Reject(()=>g.SelectAfterReturn(),"repeated selection");
        Reject(()=>new CoopRevision(host,visit),"duplicate visit");
        foreach(var pair in new[]{(host,a,returnA,hashA),(guest,b,returnB,hashB)}) {
            var (store,old,expected,hash)=pair;
            string current=Selected(store);
            Require(CoopRevision.BalancesMatch(current,store==host ? hostTotals : guestTotals),"wrong totals after reopening");
            Require(Characters.Id(current)==Characters.Id(old) && Guard.Hash(Slot(current))==Guard.Hash(Slot(expected)),
                "wrong identity or contents after reopening");
            Require(Guard.Hash(Slot(old))==hash &&
                File.ReadAllText(Combine(store,visit.ToString("N")+".previous"))==GetFileName(old),"old selection lost");
        }
        var other=Guid.NewGuid();
        var candidate=new CoopRevision(guest,other);
        candidate.Stage(Modified(Selected(guest),Combine(root,"Edited"),404),guestTotals with {Visit=other});
        var prior=Selected(guest);
        File.AppendAllText(Slot(Combine(guest,other.ToString("N")))," ");
        Reject(()=>candidate.SelectAfterReturn(),"modified candidate");
        Require(Selected(guest)==prior,"tampering changed selection");

        var interruptedKey=Guid.NewGuid();
        var interrupted=new CoopRevision(guest,interruptedKey);
        interrupted.Stage(Modified(prior,Combine(root,"Interrupted"),405),guestTotals with {Visit=interruptedKey});
        using(var pointer=interrupted.Reserve()) {
            Require(Selected(guest)==prior,"reservation changed the selection");
            Reject(()=>candidate.Reserve(),"overlapping reservation");
            File.WriteAllText(Combine(guest,interruptedKey.ToString("N")+".pending"),Guid.NewGuid().ToString("N"));
            Reject(()=>pointer.Publish(),"changed pending pointer");
        }
        Reject(()=>interrupted.SelectAfterReturn(),"replay of an interrupted pointer");
        Require(Selected(guest)==prior,"interrupted return changed character");
        var retryKey=Guid.NewGuid();
        var retry=new CoopRevision(guest,retryKey);
        retry.Stage(Modified(prior,Combine(root,"Retry"),406),guestTotals with {Visit=retryKey});
        using(var pointer=retry.Reserve()){
            pointer.Verify();
            Require(Selected(guest)==prior,"retry applied before the peer confirmed");
        }
        Reject(()=>retry.SelectAfterReturn(),"interrupted return reused");
        Require(Selected(guest)==prior,"abandoned reserve changed selection");

        var initial=Selected(host);
        var keyTrip=new CoopRevision(host,Guid.NewGuid());
        Reject(()=>keyTrip.PrepareHome(initial,1,0,1,0,true),"charted departure without saved chart");
        var chart=Modified(initial,Combine(root,"Chart"),504);
        var page=JsonNode.Parse(File.ReadAllText(Slot(chart)));
        var contents=page["Save"]["PlayerController"]["ItemStorage"]["SaveLoadItemDataContainers"].AsArray();
        var chartItem=new JsonObject {
            ["sourceHandle"]="/Game/Gameplay/Inventory/Data/AdventureItemsData.AdventureItemsData|NavigationChart.Tower",
            ["itemCount"]=1,["bStashed"]=false,["slotId"]=20
        };
        contents.Add(chartItem);
        File.WriteAllText(Slot(chart),page.ToJsonString());
        Require(!CoopRevision.TowerChart(initial) && CoopRevision.TowerChart(chart),"one chart in the correct inventory");
        using(var reserved=keyTrip.PrepareHome(chart,1,0,1,0,true)) reserved.Verify();
        Require(Selected(host)==initial,"chart saved before peer agreement");
        contents.Add(chartItem.DeepClone());
        File.WriteAllText(Slot(chart),page.ToJsonString());
        Reject(()=>CoopRevision.TowerChart(chart),"duplicate chart");
        contents.RemoveAt(contents.Count-1);
        chartItem["itemCount"]=2;
        File.WriteAllText(Slot(chart),page.ToJsonString());
        Reject(()=>CoopRevision.TowerChart(chart),"stacked chart");
        chartItem["itemCount"]=1;
        chartItem["bStashed"]=true;
        File.WriteAllText(Slot(chart),page.ToJsonString());
        Reject(()=>CoopRevision.TowerChart(chart),"stashed chart");

        var trip=new CoopRevision(host,Guid.NewGuid());
        var one=Modified(initial,Combine(root,"One"),501,5,0,1,121);
        // The Outskirts passage is distinct from an ordinary extraction.
        // A repeat visit may legitimately leave a character unchanged.
        var passage=new CoopRevision(host,Guid.NewGuid());
        Reject(()=>passage.PreparePassage(one,0,6,1,121,0),"Coast win at tutorial passage");
        Reject(()=>passage.PreparePassage(initial,1,1,1,0,0),"invented tutorial win");
        Reject(()=>passage.PreparePassage(initial,0,1,1,100,0),"unbanked tutorial reward");
        using(var noChange=passage.PreparePassage(initial,0,1,1,0,0)) noChange.Verify();
        var newBalance=Modified(initial,Combine(root,"Passage"),507,0,0,null,121);
        var earned=new CoopRevision(host,Guid.NewGuid());
        using(var validReturn=earned.PreparePassage(newBalance,0,1,1,121,0)) validReturn.Verify();
        Require(Selected(host)==initial,"passage check published before peer confirmation");
        var skip=Modified(initial,Combine(root,"Skip"),502,5,0,2,121);
        Reject(()=>trip.StageExtraction(one,1,6,0,0,0),"wrong starting balance");
        Reject(()=>trip.StageExtraction(one,1,5,1,0,0),"unexpected earnings");
        Reject(()=>trip.StageExtraction(skip,2,6,1,0,0),"skipped return");
        Reject(()=>trip.StageExtraction(skip,1,6,1,0,0),"inconsistent counter");
        Reject(()=>trip.StageExtraction(initial,1,1,1,0,0),"missing native extraction");
        Reject(()=>trip.StageExtraction(one,1,0,1,0,0),"lost starting balance");
        Require(Selected(host)==initial,"failure changed character");
        Reject(()=>trip.StageExtraction(one,1,6,1,0,0),"unconfirmed Witchfire");
        Reject(()=>trip.StageExtraction(one,1,6,1,73,0),"partner Witchfire");
        Reject(()=>trip.StageExtraction(one,1,6,1,121,5),"wrong opening Witchfire");
        Reject(()=>trip.StageExtraction(Modified(initial,Combine(root,"NegativeFire"),503,5,0,1,-5),1,6,1,121,0),"negative Witchfire");
        var split=Modified(one,Combine(root,"Twice"),504,0,0,1,121);
        Reject(()=>trip.StageExtraction(split,1,6,1,242,0),"duplicate Witchfire stacks");
        Reject(()=>trip.StageExtraction(one,1,6,1,121,0,true),"wrong map for Island return");
        var both=Modified(one,Combine(root,"DoubleRoute"),520);
        var doubled=JsonNode.Parse(File.ReadAllText(Slot(both)));
        doubled["Save"]["GameInstance"]["ProgressManager"]["IntegerMaps"]["Progression.Category.Levels.Extractions"]["map"]["Level.Tower"]=1;
        File.WriteAllText(Slot(both),doubled.ToJsonString());
        Reject(()=>trip.StageExtraction(both,1,6,1,121,0),"second map progress during Village");
        Reject(()=>trip.StageExtraction(both,1,6,1,121,0,true),"second map progress during Island");
        trip.StageExtraction(one,1,6,1,121,0);
        trip.SelectAfterReturn();
        var next=new CoopRevision(host,Guid.NewGuid());
        Reject(()=>next.StageExtraction(one,1,6,6,121,121),"repeat extraction");
        Reject(()=>next.StageExtraction(skip,2,6,6,121,0),"missing retained Witchfire");
        Reject(()=>next.StageExtraction(skip,2,6,6,100,121),"lost starting Witchfire");
        next.StageExtraction(skip,2,6,6,121,121);
        next.SelectAfterReturn();
        Require(CoopRevision.Describe(Selected(host)).Contains("121 Witchfire, 6 gold and 2 successful Village returns"),"saved summary");
        Require(CoopRevision.Wins(Selected(host))==2 && Selected(guest)==prior,"second extraction");

        var prep=new CoopRevision(host,Guid.NewGuid());
        var currentHome=Selected(host);
        // A networked Base save can keep the old rank and the old
        // currency even though the game has committed the new level.
        var physical=Modified(currentHome,Combine(root,"Ascension"),620);
        var pending=JsonNode.Parse(File.ReadAllText(Slot(physical)));
        pending["PlayerLevel"]=2;
        File.WriteAllText(Slot(physical),pending.ToJsonString());
        var boughtRank=new Ranks(0,1,0,0,0,0);
        var receipt=new CoopRevision(host,Guid.NewGuid());
        var unchanged=Guard.Hash(Slot(physical));
        Reject(()=>receipt.Purchased(physical,boughtRank,121,21,99,0,1),"wrong rank charge");
        Reject(()=>receipt.Purchased(physical,boughtRank,121,21,100,1,1),"changed Gnosis");
        Reject(()=>receipt.Purchased(physical,boughtRank,121,21,100,0,2),"changed progress");
        Reject(()=>receipt.Purchased(physical,new Ranks(1,1,0,0,0,0),121,21,100,0,2),"unexpected player level");
        Reject(()=>receipt.Purchased(Selected(guest),boughtRank,121,21,100,0,1),"another character's purchase");
        var verified=receipt.Purchased(physical,boughtRank,121,21,100,0,1);
        Require(verified!=physical && Ranks.Read(verified)==boughtRank && Guard.Hash(Slot(physical))==unchanged,
            "rank correction touched the live save");
        using(var candidatePurchase=receipt.PrepareHome(verified,6,121,6,21)) candidatePurchase.Verify();
        Require(Selected(host)==currentHome,"staged rank visible without peer");
        Reject(()=>receipt.Purchased(physical,boughtRank,121,21,100,0,1),"purchase replay");
        var conflicting=JsonNode.Parse(File.ReadAllText(Slot(physical)));
        conflicting["Save"]["Player"]["AbilitySystem"]["SaveLoadPropertyValues"]["FleshLevel"]=1;
        File.WriteAllText(Slot(physical),conflicting.ToJsonString());
        Reject(()=>new CoopRevision(host,Guid.NewGuid()).Purchased(physical,boughtRank,121,21,100,0,1),"rank substitution");
        var repeat=new CoopRevision(host,Guid.NewGuid());
        Require(repeat.Purchased(verified,boughtRank,121,21,100,0,1)==verified,"already saved purchase");

        var prepared=Modified(currentHome,Combine(root,"Prepared"),601);
        var bought=JsonNode.Parse(File.ReadAllText(Slot(prepared)));
        bought["PlayerLevel"]=2;
        var stats=bought["Save"]["Player"]["AbilitySystem"]["SaveLoadPropertyValues"];
        stats["FleshLevel"]=1;
        stats["LevelPoints"]=1;
        var storage=bought["Save"]["PlayerController"]["ItemStorage"];
        foreach(var item in storage["SaveLoadItemDataContainers"].AsArray()) {
            if(((string)item["sourceHandle"]).EndsWith("|Currency.Witchfire.Volatile")) item["itemCount"]=21;
        }
        File.WriteAllText(Slot(prepared),bought.ToJsonString());
        Reject(()=>prep.StageBase(prepared,6,121,6,120,0),"missing expense");
        Reject(()=>prep.StageBase(prepared,6,120,6,21,0),"stale home balance");
        Reject(()=>prep.StageBase(prepared,6,121,6,122,0),"unexpected gain at home");
        Reject(()=>prep.StageBase(Modified(currentHome,Combine(root,"Travel"),602,0,0,3),6,121,6,121,0),"travel at home");
        storage["SaveLoadEquippedSlotData"][0]["equippedSlotIds"][0]=-1;
        var unequipped=Modified(prepared,Combine(root,"Unequipped"),603);
        File.WriteAllText(Slot(unequipped),bought.ToJsonString());
        Reject(()=>prep.StageBase(unequipped,6,121,6,21,0),"missing primary");
        Require(Selected(host)==currentHome,"failed preparation replaced character");
        Reject(()=>prep.StageBase(prepared,6,121,6,21,1),"unsaved second weapon");
        prep.StageBase(prepared,6,121,6,21,0);
        prep.SelectAfterReturn();
        Reject(()=>prep.SelectAfterReturn(),"replayed home purchase");
        Require(CoopRevision.Describe(Selected(host)).Contains("level 2 co-op character has 21 Witchfire, 6 gold and 2 successful Village returns")
            && Selected(guest)==prior,"independent preparation");
        var higher=Selected(host);
        var lost=Modified(higher,Combine(root,"LostLevel"),605);
        var lower=JsonNode.Parse(File.ReadAllText(Slot(lost)));
        lower["PlayerLevel"]=1;
        lower["Save"]["Player"]["AbilitySystem"]["SaveLoadPropertyValues"]["FleshLevel"]=0;
        File.WriteAllText(Slot(lost),lower.ToJsonString());
        var drop=new CoopRevision(host,Guid.NewGuid());
        Reject(()=>drop.StageBase(lost,6,21,6,21,0),"lost character level");
        Reject(()=>drop.SelectAfterReturn(),"publishing lost character level");
        Require(Selected(host)==higher,"level regression changed selection");
        var drift=Modified(higher,Combine(root,"Swapped"),606,0,0,3);
        var refund=JsonNode.Parse(File.ReadAllText(Slot(drift)));
        var values=refund["Save"]["Player"]["AbilitySystem"]["SaveLoadPropertyValues"];
        values["FleshLevel"]=0;
        values["MindLevel"]=1;
        File.WriteAllText(Slot(drift),refund.ToJsonString());
        Reject(()=>drop.StageExtraction(drift,3,6,6,21,21),"rank moved to another attribute");
        Reject(()=>drop.SelectAfterReturn(),"swapped rank publish");
        var reroll=Modified(higher,Combine(root,"Reroll"),607,0,0,3);
        var seed=JsonNode.Parse(File.ReadAllText(Slot(reroll)));
        seed["Save"]["GameInstance"]["ProgressManager"]["IntegerMaps"]["Progression.Category.Default"]["map"]
            ["Progression.Run.SavedSeed.Village"]=Characters.VillageSeed(higher)+1;
        File.WriteAllText(Slot(reroll),seed.ToJsonString());
        Reject(()=>drop.StageExtraction(reroll,3,6,6,21,21),"unexpected expedition seed");
        Reject(()=>drop.SelectAfterReturn(),"changed seed publish");
    }
}
