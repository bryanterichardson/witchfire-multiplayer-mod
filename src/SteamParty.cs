using System;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading;
using static WitchfireCoop.SteamApi;

namespace WitchfireCoop {
#if NATIVE
    public interface IPartyLink {
        bool Ready { get; }
        void Send(byte[] message);
        byte[] Read();
    }
#endif
    public sealed class SteamParty : IPartyLink,IDisposable {
#if NATIVE
        const int Channel=31568, Limit=NativeLink.Maximum;
#else
        const int Channel=31567, Limit=Pose.PacketBytes;
#endif
        const string Prefix="wf.coop.";
        readonly IntPtr mm,utils,friends,messages;
        readonly ulong self;
        bool initialized,session;
        ulong lobby;
        Identity partner;
        public Room Party {get;private set;}
        public PartyRules Rules {get;private set;}
        public bool Ready { get { return initialized && Party!=null && Party.Together; } }

        // Construct only in the explicit friend launcher. Local tests do not start Steam.
        readonly string revision,version;
        public SteamParty(string apps,string clientRevision) {
            revision=clientRevision;
            version=Room.ClientVersion(clientRevision);
            Bind(apps);
            if(!Init()) throw new IOException("Witchfire Steam session unavailable");
            initialized=true;
            try {
                utils=SteamUtils_v010();
                mm=SteamMatchmaking_v009();
                friends=SteamFriends_v017();
                messages=SteamNetworkingMessages_SteamAPI_v002();
                var user=SteamUser_v021();
                if(mm==IntPtr.Zero || utils==IntPtr.Zero || friends==IntPtr.Zero ||
                    messages==IntPtr.Zero || user==IntPtr.Zero || GetAppID(utils)!=3156770)
                    throw new IOException("Wrong Steam game or unavailable service");
                self=GetSteamID(user);
                if(self==0) throw new IOException("Steam is offline");
            } catch { Dispose(); throw; }
        }

        byte[] WaitResult(ulong call,int type,int size) {
            if(call==0) throw new IOException("Steam declined the room request");
            var timer=Stopwatch.StartNew();
            while(timer.ElapsedMilliseconds<15000) {
                byte failed;
                if(IsAPICallCompleted(utils,call,out failed)) {
                    byte[] result=new byte[size];
                    if(failed!=0 || !GetAPICallResult(utils,call,result,size,type,out failed) || failed!=0)
                        throw new IOException("Steam room request failed");
                    return result;
                }
                Thread.Sleep(40);
            }
            throw new TimeoutException("Steam room did not respond");
        }

        string Data(ulong id,string key) {
            return Marshal.PtrToStringUTF8(GetLobbyData(mm,id,Prefix+key))??"";
        }
        bool IsFriend(ulong id) { return GetFriendRelationship(friends,id)==3; }
        bool IsReady(ulong id) {
            return Marshal.PtrToStringUTF8(GetLobbyMemberData(mm,lobby,id,Prefix+"ready"))==Party.Session;
        }
        public string Host(PartyRules rules) {
            if(rules==null) throw new ArgumentNullException("rules");
            Rules=rules;
            if(lobby!=0 || !initialized) throw new InvalidOperationException();
            // Friends only, two players. LobbyCreated_t on Win64.
            var info=WaitResult(CreateLobby(mm,1,2),513,16);
            if(BitConverter.ToInt32(info,0)!=1) throw new IOException("Could not host a private party");
            lobby=BitConverter.ToUInt64(info,8);
            Party=new Room(lobby,self,self,Guid.NewGuid().ToString("N"),revision);
            if(!SetLobbyData(mm,lobby,Prefix+"version",version) ||
               !SetLobbyData(mm,lobby,Prefix+"session",Party.Session) ||
               !SetLobbyData(mm,lobby,Prefix+"rules",Rules.Settings) ||
               !SetLobbyData(mm,lobby,Prefix+"host",self.ToString()))
                throw new IOException("Failed to set party version");
            return Party.Code;
        }

        public void Join(string code,PartyRules rules) {
            if(rules==null) throw new ArgumentNullException("rules");
            if(lobby!=0 || !initialized) throw new InvalidOperationException();
            ulong id=PartyCode.Lookup(code);
            if(id==0 || !RequestLobbyData(mm,id)) throw new IOException("Invalid party code");
            var timer=Stopwatch.StartNew();
            while(timer.ElapsedMilliseconds<8000) {
                RunCallbacks();
                if(Data(id,"host")!="" && Data(id,"version")!="" && Data(id,"session")!="" && Data(id,"rules")!="") break;
                Thread.Sleep(50);
            }
            ulong host;
            if(!ulong.TryParse(Data(id,"host"),out host) || self==host || !IsFriend(host))
                throw new IOException("No compatible friend party found");
            if(Data(id,"version")!=version)
                throw new IOException("Different co-op clients. Use the same ZIP and compare the client IDs in Check installation.");
            Rules=rules.WithHostSettings(Data(id,"rules"));
            var room=new Room(id,host,self,Data(id,"session"),revision);
            // LobbyEnter_t on Win64.
            var info=WaitResult(JoinLobby(mm,id),504,24);
            if(BitConverter.ToUInt32(info,16)!=1 || BitConverter.ToUInt64(info,0)!=id)
                throw new IOException("Party full or no longer available");
            lobby=id;
            if(GetLobbyOwner(mm,id)!=host || Data(id,"session")!=room.Session || Data(id,"rules")!=Rules.Settings ||
               Data(id,"version")!=version) throw new IOException("Party changed during join");
            Party=room;
        }

        public void MarkReady() {
            if(!initialized || Party==null || Party.Closed) throw new InvalidOperationException();
            SetLobbyMemberData(mm,lobby,Prefix+"ready",Party.Session);
        }
        public void Pump() {
            if(!initialized || Party==null) throw new InvalidOperationException();
            RunCallbacks();
            int count=GetNumLobbyMembers(mm,lobby);
            var ids=new ulong[count>=1 && count<=2 ? count : 0];
            for(int i=0;i<ids.Length;i++) ids[i]=GetLobbyMemberByIndex(mm,lobby,i);
            bool wasReady=Ready;
            string received=Data(lobby,"rules");
            if(received!="" && received!=Rules.Settings) throw new IOException("Host changed party settings");
            Party.Refresh(GetLobbyOwner(mm,lobby),received=="" ? "" : Data(lobby,"version"),Data(lobby,"session"),
                ids,IsFriend,IsReady);
            if(Ready && !wasReady) {
                SetSteamID64(ref partner,Party.Partner);
                session=true;
            }
            if(!Ready && wasReady) ClosePeer();
        }

        // Each side sends to the one approved identity, implicitly accepting
        // that peer's session. Never accept arbitrary incoming session requests.
        public void Send(byte[] data) {
            if(!Ready || data==null || data.Length<1 || data.Length>Limit) return;
            const int restartBrokenSession=32;
#if NATIVE
            const int flags=restartBrokenSession | 1; // Unreliable, no Nagle. Unreal handles retries.
#else
            const int flags=restartBrokenSession;
#endif
            int result=SendMessageToUser(messages,ref partner,data,(uint)data.Length,flags,Channel);
            if(result!=1) Dropped++;
        }
        public int Dropped {get;private set;}
        public byte[] Read() {
            if(!Ready) return null;
            IntPtr msg;
            if(ReceiveMessagesOnChannel(messages,Channel,out msg,1)!=1 || msg==IntPtr.Zero) return null;
            try {
                // SteamNetworkingMessage_t, Windows x64. Data pointer, size,
                // connection handle, then SteamNetworkingIdentity at byte 16.
                int size=Marshal.ReadInt32(msg,8);
                IntPtr data=Marshal.ReadIntPtr(msg);
                if(size<1 || size>Limit || data==IntPtr.Zero ||
                   !Party.Accepts(GetSteamID64(IntPtr.Add(msg,16)))) return Array.Empty<byte>();
                byte[] result=new byte[size];
                Marshal.Copy(data,result,0,size);
                return result;
            } finally {Release(msg);}
        }
        void ClosePeer() {
            if(!session) return;
            session=false;
#if NATIVE
            // This launcher owns just one peer, in its own process.
            CloseSessionWithUser(messages,ref partner);
#else
            CloseChannelWithUser(messages,ref partner,Channel);
#endif
        }
        internal static void Finish(Action close,Action leave,Action pump,Action wait,Action shutdown) {
            try {
                try { close(); } finally { leave(); }
                // Give final connection-state notifications a live Steam pipe.
                for(int i=0;i<12;i++) { wait(); pump(); }
            } finally { shutdown(); }
        }
        public void Dispose() {
            if(!initialized) return;
            initialized=false;
            Finish(ClosePeer,()=>{ if(lobby!=0) LeaveLobby(mm,lobby); },
                RunCallbacks,()=>Thread.Sleep(25),Shutdown);
        }
    }
}
