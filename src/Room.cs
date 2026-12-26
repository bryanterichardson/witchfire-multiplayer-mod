using System;
using System.Linq;

namespace WitchfireCoop {
    // A short locator for a friends-only lobby. Access is checked separately.
    public static class PartyCode {
        const ulong LobbyPrefix=0x0186000000000000UL;
        const string Letters="ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
        public static string Format(ulong lobby) {
            if((lobby>>32)!=(LobbyPrefix>>32) || (uint)lobby==0) return "";
            uint n=(uint)lobby;
            var result=new char[7];
            for(int i=6;i>=0;i--) { result[i]=Letters[(int)(n&31)]; n>>=5; }
            return new string(result).Insert(3,"-");
        }
        public static ulong Lookup(string code) {
            if(code==null || code.Length>24) return 0;
            string s=code.Trim().Replace("-","").Replace(" ","").ToUpperInvariant();
            if(s.Length!=7) return 0;
            ulong n=0;
            foreach(char c in s) {
                int v=Letters.IndexOf(c);
                if(v<0) return 0;
                n=n*32+(uint)v;
            }
            return n==0 || n>uint.MaxValue ? 0 : LobbyPrefix|n;
        }
    }

    public sealed class Room {
#if NATIVE
        public const string Version="WFN1-"+Guard.Build+"-Village";
#else
        public const string Version="WF3-"+Guard.Build+"-patrol9";
#endif
        public readonly string ExpectedVersion;
        public static string ClientVersion(string revision) {
            if(revision==null || revision.Length!=64 || revision.Any(c=>"0123456789ABCDEF".IndexOf(c)<0))
                throw new ArgumentException("Invalid co-op client revision");
            return Version+"-"+revision;
        }
        public readonly ulong Lobby, Owner, Self;
        public readonly string Session;
        public readonly bool Host;
        public readonly string Code;
        public ulong Partner { get; private set; }
        public bool Together { get; private set; }
        public bool Closed { get; private set; }

        public Room(ulong lobby,ulong owner,ulong self,string session,string revision=null) {
            ExpectedVersion=revision==null ? Version : ClientVersion(revision);
            Code=PartyCode.Format(lobby);
            if(owner==0 || self==0 || Code=="" || session==null || session.Length!=32 ||
                session.Any(c=>"0123456789abcdef".IndexOf(c)<0))
                throw new ArgumentException("Invalid lobby");
            Lobby=lobby;
            Owner=owner;
            Self=self;
            Session=session;
            Host=self==owner;
            if(!Host) Partner=owner;
        }

        // A Steam lobby may migrate to a different owner. The Witchfire world cannot.
        public void Refresh(ulong owner,string version,string session,ulong[] members,
                            Func<ulong,bool> isFriend,Func<ulong,bool> ready) {
            Together=false;
            if(Closed) return;
            if((owner!=0 && owner!=Owner) || (!string.IsNullOrEmpty(version) && version!=ExpectedVersion) ||
                (!string.IsNullOrEmpty(session) && session!=Session) || (members!=null && members.Length>2)) {
                Closed=true;
                return;
            }
            // An empty Steam cache may be temporary. Keep the seat but send nothing.
            if(owner==0 || string.IsNullOrEmpty(version) || string.IsNullOrEmpty(session) ||
                members==null || members.Length!=2 || !members.Contains(Self) || !members.Contains(Owner) ||
                members[0]==members[1]) return;
            ulong other=members[0]==Self ? members[1] : members[0];
            if(other==0 || (Partner!=0 && Partner!=other) || !isFriend(other) ||
                !ready(other) || !ready(Self)) return;
            Partner=other;
            Together=true;
        }

        public bool Accepts(ulong peer) { return !Closed && Together && peer==Partner && peer!=0; }
    }
}
