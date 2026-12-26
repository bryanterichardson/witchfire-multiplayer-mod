using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;

namespace WitchfireCoop {
    // One locked copy per host expedition. Changes apply next time.
    public sealed class PartyRules {
        public readonly string ReviveKey;
        public readonly int Players, BonusPerPlayer, GatherSeconds, VoteSeconds;
        public readonly int HoldMilliseconds, RestorePercent, ReachCm;
        public static readonly PartyRules Default = new PartyRules(4,60,5,20,4000,35,200);
        public PartyRules(int players,int bonus,int gather,int vote,int hold,int restore,int reach,string reviveKey="H") {
            if(reviveKey==null || reviveKey.Length!=1 || !"HBJNTUYP".Contains(reviveKey))
                throw new InvalidDataException("Choose an available revive key from party.ini");
            ReviveKey=reviveKey;
            Players=Limit(players,2,4);
            BonusPerPlayer=Limit(bonus,0,200);
            GatherSeconds=Limit(gather,1,30);
            VoteSeconds=Limit(vote,5,120);
            HoldMilliseconds=Limit(hold,1000,15000);
            RestorePercent=Limit(restore,1,100);
            ReachCm=Limit(reach,50,400);
        }
        static int Limit(int value,int min,int max) {
            if(value<min || value>max) throw new InvalidDataException("Rule outside valid range");
            return value;
        }
        // Session settings are owned by the host. The input binding always
        // belongs to the local player, regardless of which side started it.
        public string Settings {
            get {
                return string.Join(",",new[]{Players,BonusPerPlayer,GatherSeconds,VoteSeconds,
                    HoldMilliseconds,RestorePercent,ReachCm}.Select(v=>v.ToString(CultureInfo.InvariantCulture)));
            }
        }
        public PartyRules WithHostSettings(string value) {
            if(value==null || value.Length>32) throw new InvalidDataException("Missing party settings");
            string[] fields=value.Split(',');
            int[] n=new int[7];
            if(fields.Length!=n.Length) throw new InvalidDataException("Incomplete party settings");
            for(int i=0;i<n.Length;i++)
                if(!int.TryParse(fields[i],NumberStyles.None,CultureInfo.InvariantCulture,out n[i]))
                    throw new InvalidDataException("Invalid party setting");
            var result=new PartyRules(n[0],n[1],n[2],n[3],n[4],n[5],n[6],ReviveKey);
            if(result.Settings!=value) throw new InvalidDataException("Unexpected party settings");
            return result;
        }
        public static PartyRules Load(string path) {
            string[] keys={"players","extraBossHpPercent","gatherSeconds","voteSeconds",
                "reviveMilliseconds","reviveHpPercent","reviveDistanceCm"};
            string key=null;
            var fields=new Dictionary<string,int>();
            foreach(string line in File.ReadAllLines(path)) {
                var text=line.Trim();
                if(text=="" || text.StartsWith("#")) continue;
                var pair=text.Split('=');
                if(pair.Length==2 && pair[0]=="reviveKey" && key==null) {
                    key=pair[1].ToUpperInvariant();
                    continue;
                }
                int v;
                if(pair.Length!=2 || !keys.Contains(pair[0]) || fields.ContainsKey(pair[0]) ||
                    !int.TryParse(pair[1],NumberStyles.None,CultureInfo.InvariantCulture,out v))
                    throw new InvalidDataException("Invalid or duplicate rule: "+text);
                fields.Add(pair[0],v);
            }
            if(fields.Count!=keys.Length) throw new InvalidDataException("Incomplete party rules");
            return new PartyRules(fields[keys[0]],fields[keys[1]],fields[keys[2]],fields[keys[3]],
                fields[keys[4]],fields[keys[5]],fields[keys[6]],key??"H");
        }
    }
}
