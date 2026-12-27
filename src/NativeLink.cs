using System;
using System.Collections.Concurrent;
using System.Diagnostics;
using System.IO;
using System.Net;
using System.Net.Sockets;
using System.Runtime.InteropServices;
using System.Threading;

namespace WitchfireCoop {
    // Never take an address or a port from a peer. Unreal sees just one local
    // UDP endpoint. Steam validates the sender before we parse the message.
    public sealed class NativeLink : IDisposable {
        const int Header=32;
        public const int Maximum=Header+4096;
        readonly IPartyLink link;
        readonly SteamParty steam;
        readonly bool host;
        readonly byte[] session;
        readonly Socket socket;
        readonly Thread thread;
        readonly Stopwatch clock=Stopwatch.StartNew();
        readonly byte[] buffer=new byte[65536];
        readonly int listener;
        // One Steam party can own several independent Unreal worlds. Each
        // world gets a new socket and generation, even after a team wipe.
        readonly byte generation;
        internal enum Transition : byte { None, Island, Coast, Extracted, Defeated, Outskirts }
        internal enum World { Coast, Island, Outskirts, Home }
        internal static World Destination(Transition result) => result switch {
            Transition.Island => World.Island,
            Transition.Coast => World.Coast,
            Transition.Outskirts => World.Outskirts,
            Transition.Extracted or Transition.Defeated => World.Home,
            _ => throw new IOException("Missing campaign destination.")
        };

        // At a new connection the legacy coast and the campaign hub both
        // advertise zero. The first field is never inferred from this byte.
        internal static int Route(World world) => world switch {
            World.Home or World.Coast => 0, World.Island => 1, World.Outskirts => 2,
            _ => throw new IOException("Unsupported world.")
        };
        volatile Transition departing,partner;
        volatile bool partnerConfirmed;
        long acknowledgedAt=-1;
        int rotated;

        internal void Regroup(Transition result) {
            if(result is <Transition.Island or >Transition.Outskirts || !Playing || stopped ||
               (departing!=Transition.None && departing!=result))
                throw new InvalidOperationException("Unconfirmed campaign transition.");
            EndGameTraffic();
            departing=result;
        }
        internal bool Agreed {
            get {
                long start=Interlocked.Read(ref acknowledgedAt);
                return !stopped && failure==null && departing!=Transition.None && partner==departing &&
                    partnerConfirmed && start>=0 && clock.ElapsedMilliseconds-start>=1200 && Silence<1500;
            }
        }
        internal NativeLink ContinueParty() {
            if(!Agreed || generation==byte.MaxValue || Interlocked.Exchange(ref rotated,1)!=0)
                throw new IOException("The party did not agree on the next visit.");
            Dispose();
            if(failure!=null || !link.Ready) throw new IOException("The party closed between visits.");
            return new NativeLink(link,host,new Guid(session).ToString("N"),listener,Route(Destination(departing)),(byte)(generation+1));
        }
        byte[] TransitionFrame() {
            var m=Frame(0,local);
            m[18]=8;
            Array.Clear(m,20,12);
            m[20]=(byte)departing;
            m[21]=(byte)(partner==departing ? 1 : 0);
            return m;
        }
        IPEndPoint game;
        volatile int gamePid;
        volatile bool stopped;
        volatile string failure;
        volatile State local=new State(0), remote=new State(-1);
        long received,sent,lastSeen=-1;
        // A latest-value snapshot for the two presentation and rescue loops.
        // The owning game assigns a new sequence at each sample. A transport
        // retry never extends a held key. No position, damage or health here.
        public sealed class Cue {
            public readonly int Serial;
            public readonly string Value;
            Cue(int serial,string value) { Serial=serial; Value=value; }
            public static Cue Parse(string text,bool fromHost) {
                if(string.IsNullOrEmpty(text) || text.Length>160) return null;
                string[] fields=text.Split(',');
                if(fields.Length!=22) return null;
                Span<int> v=stackalloc int[22];
                for(int i=0;i<v.Length;i++)
                    if(!int.TryParse(fields[i],System.Globalization.NumberStyles.None,
                        System.Globalization.CultureInfo.InvariantCulture,out v[i])) return null;
                // sample, shot, yaw, pitch+90, portal, fall, patient, progress,
                // held key for this fall, release counter, Village story mask,
                // guest's latest item request. The server chooses any reward.
                if(v[10]>2047 || v[11]>65535 || (fromHost && v[11]!=0)) return null;
                if(v[0]==0 || v[0]>9999999 || v[1]>999999 || v[2]>=3600 || v[3]>1800 ||
                    v[4]>1048575 || v[5]>99999 || v[6]>3 || v[7]>100 || v[8]>1 || v[9]>999999) return null;
                if(fromHost ? (v[8]!=0 || v[9]!=0) : (v[4]!=0 || v[6]!=0 || v[7]!=0)) return null;
                // Host-only Village effect masks, one bit per named arch.
                for(int i=12;i<19;i++)
                    if(v[i]>1048575 || (!fromHost && v[i]!=0) || (v[i] & ~v[4])!=0) return null;
                // Local visible weapon and host-confirmed guest weapon.
                // 0 is transitioning, 1 is Medium, 2 Light, 3 Heavy, 4 Medium Shotgun, 5 Heavy Auto Rifle.
                // Neither field carries an item to grant or ammunition.
                if(v[19]>5 || v[20]>5 || (!fromHost && v[20]!=0)) return null;
                // Seven Arcana rows, four bits per row. The guest reports
                // selections. The host only echoes confirmed local effects.
                // No gameplay values, tags or asset names come from the peer.
                if(v[21]>0x0fffffff) return null;
                return new Cue(v[0],text);
            }
        }
        // Extraction status is separate from ephemeral effects. Retransmit
        // the latest immutable report, never refresh a repeated sequence.
        public sealed class Passage {
            public enum Step { Idle, Offer, Yes, Checking, Confirm, Decline, Depart, Travelling, Returned, Complete }
            public readonly int Serial, Site, GuestGold, GuestFire;
            public readonly Guid Ballot;
            public readonly Step Action;
            internal Passage(int serial,Guid ballot,int site,Step action,int guestGold=0,int guestFire=0) {
                Serial=serial; Ballot=ballot; Site=site; Action=action; GuestGold=guestGold; GuestFire=guestFire;
            }
            internal bool Valid(bool owner) {
                if(Serial<=0 || GuestGold<0 || GuestGold>99999999 ||
                    GuestFire<0 || GuestFire>99999999 ||
                    ((GuestGold!=0 || GuestFire!=0) && Action!=Step.Returned && Action!=Step.Complete)) return false;
                if(Action==Step.Idle) return Site==0 && Ballot==Guid.Empty;
                if(Ballot==Guid.Empty || Site<=0 || Site>=1048576 || (Site&(Site-1))!=0) return false;
                switch(Action) {
                    case Step.Offer: case Step.Checking: case Step.Depart: return owner;
                    case Step.Yes: case Step.Confirm: case Step.Decline: return !owner;
                    case Step.Travelling: case Step.Returned: case Step.Complete: return true;
                    default: return false;
                }
            }
            internal static Passage Decode(byte[] bytes,bool owner) {
                if(bytes.Length!=Header+36) return null;
                var p=new Passage(BitConverter.ToInt32(bytes,Header),new Guid(bytes.AsSpan(Header+4,16)),
                    BitConverter.ToInt32(bytes,Header+20),(Step)BitConverter.ToInt32(bytes,Header+24),BitConverter.ToInt32(bytes,Header+28),
                    BitConverter.ToInt32(bytes,Header+32));
                return p.Valid(owner) ? p : null;
            }
        }
        volatile Passage latestPassage;
        volatile byte[] passageFrame;
        public Passage LatestPassage => latestPassage;
        int passageCount;
        public void Report(Guid vote,int site,Passage.Step step,int guestGold=0,int guestFire=0) {
            var p=new Passage(++passageCount,vote,site,step,guestGold,guestFire);
            if(!Playing || !p.Valid(host)) throw new InvalidOperationException("Invalid extraction report.");
            var m=new byte[Header+36];
            Array.Copy(session,m,16);
            m[19]=generation;
            m[16]=1; m[17]=(byte)(host ? 1 : 2); m[18]=7;
            BitConverter.TryWriteBytes(m.AsSpan(Header),p.Serial);
            vote.TryWriteBytes(m.AsSpan(Header+4,16));
            BitConverter.TryWriteBytes(m.AsSpan(Header+20),site);
            BitConverter.TryWriteBytes(m.AsSpan(Header+24),(int)step);
            BitConverter.TryWriteBytes(m.AsSpan(Header+28),guestGold);
            BitConverter.TryWriteBytes(m.AsSpan(Header+32),guestFire);
            passageFrame=m;
        }
        volatile Cue outgoingCue,incomingCue;
        int acknowledged;
        long advanced=-1;
        public Cue LatestCue => incomingCue;
        // A one-way outage can keep fresh-looking commands flowing to a
        // player whose own updates never arrive. Require progress in the
        // acknowledgments too, after establishing the first two-way sample.
        public bool CuesStalled {
            get {
                long last=Interlocked.Read(ref advanced);
                return last>=0 && clock.ElapsedMilliseconds-last>900;
            }
        }
        public void PublishCue(string text) {
            var cue=Cue.Parse(text,host);
            if(cue!=null && (outgoingCue==null || cue.Serial>outgoingCue.Serial)) outgoingCue=cue;
        }
        bool Playing => local.Phase==4 && remote.Phase==4 && local.Seed==remote.Seed &&
            local.Self==remote.Other && local.Other==remote.Self;
        byte[] CueFrame(Cue cue) {
            byte[] m=new byte[Header+cue.Value.Length];
            Array.Copy(session,m,16);
            m[19]=generation;
            m[16]=1; m[17]=(byte)(host ? 1 : 2); m[18]=6;
            BitConverter.TryWriteBytes(m.AsSpan(20),incomingCue?.Serial ?? 0);
            System.Text.Encoding.ASCII.GetBytes(cue.Value,0,cue.Value.Length,m,Header);
            return m;
        }
        public sealed class State {
            public readonly int Phase,Seed,Self,Other;
            public State(int phase,int seed=0,int self=0,int other=0) {
                Phase=phase; Seed=seed; Self=self; Other=other;
            }
        }
        public State Peer { get { return remote; } }
        public int Port { get; private set; }
        public long Received { get { return Interlocked.Read(ref received); } }
        public long Sent { get { return Interlocked.Read(ref sent); } }
        public string Failure { get { return failure; } }
        public long Silence {
            get { return clock.ElapsedMilliseconds-Math.Max(0,Interlocked.Read(ref lastSeen)); }
        }
        public void Attach(int pid) {
            if(pid<=0 || gamePid!=0) throw new InvalidOperationException("Invalid game process");
            gamePid=pid;
        }
        // Advertise only the bounded equipment choice, before either game
        // starts. A zero status is an uninitialized guest, not an empty slot.
        internal void AnnounceLoadout(int secondary) {
            if(host || local.Phase!=0 || local.Self!=0 || secondary is <0 or >4)
                throw new InvalidOperationException("Unexpected weapon announcement.");
            local=new State(0,0,secondary+1,0);
        }
        internal static int? JoiningLoadout(State s) {
            if(s.Phase<1 || (s.Phase==1 && s.Self==0)) return null;
            // A fast guest may already be advertising the loaded character.
            if(s.Phase==2 && (s.Self>>24) is >=0 and <=4) return s.Self>>24;
            if(s.Phase!=1 || s.Self is <1 or >5 || s.Other!=0 || s.Seed!=0)
                throw new InvalidDataException("Invalid guest equipment.");
            return s.Self-1;
        }
        public void Publish(int phase,int seed=0,int self=0,int other=0) {
            if(phase<2 || phase>4 || phase<local.Phase || (phase==3 && !host) ||
               (phase==4 && (self<=0 || other<=0 || self==other)))
                throw new InvalidOperationException("Invalid expedition status");
            local=new State(phase,seed,self,other);
        }

        public NativeLink(SteamParty party,bool island=false) : this(party,party.Party.Host,party.Party.Session,17777,island) { }
        internal NativeLink(IPartyLink channel,bool isHost,string key,int hostPort,bool island=false)
            : this(channel,isHost,key,hostPort,island ? 1 : 0,0) { }
        NativeLink(IPartyLink channel,bool isHost,string key,int hostPort,int route,byte generation) {
            this.generation=generation;
            if(isHost) local=new State(0,0,0,route);
            if(!channel.Ready) throw new InvalidOperationException("Missing partner");
            link=channel; steam=link as SteamParty; host=isHost;
            session=Guid.ParseExact(key,"N").ToByteArray();
            listener=hostPort;
            socket=new Socket(AddressFamily.InterNetwork,SocketType.Dgram,ProtocolType.Udp);
            try {
                socket.ExclusiveAddressUse=true;
                socket.ReceiveBufferSize=1024*1024;
                socket.Bind(new IPEndPoint(IPAddress.Loopback,0));
                Port=((IPEndPoint)socket.LocalEndPoint).Port;
                if(host) game=new IPEndPoint(IPAddress.Loopback,listener);
                thread=new Thread(Run){IsBackground=true,Name="Witchfire native session"};
                thread.Start();
            } catch { socket.Dispose(); throw; }
        }

        // A local rehearsal substitutes a pair of queues only for Steam.
        // Both games still use real sockets, packet framing and travel gates.
        sealed class Pipe : IPartyLink {
            public Pipe Other;
            readonly ConcurrentQueue<byte[]> q=new ConcurrentQueue<byte[]>();
            public bool Ready { get { return true; } }
            public byte[] Read() { byte[] m; return q.TryDequeue(out m) ? m : null; }
#if TRIAL_WINDOWS
            public long DropUntil;
#endif
            public void Send(byte[] m) {
#if TRIAL_WINDOWS
                if(Environment.TickCount64<Interlocked.Read(ref DropUntil)) return;
#endif
                if(Other.q.Count<2048) Other.q.Enqueue(m);
            }
        }
#if TRIAL_WINDOWS
        internal void InterruptPipe(int milliseconds=3000) {
            if(!(link is Pipe p) || !Playing) throw new InvalidOperationException("Requires the verified local pair.");
            Interlocked.Exchange(ref p.DropUntil,Environment.TickCount64+milliseconds);
        }
#endif
        public static NativeLink[] LocalPair(int hostPort=17777,bool island=false) {
            var a=new Pipe(); var b=new Pipe(); a.Other=b; b.Other=a;
            string key=Guid.NewGuid().ToString("N");
            var first=new NativeLink(a,true,key,hostPort,island);
            try { return new[]{first,new NativeLink(b,false,key,hostPort)}; }
            catch { first.Dispose(); throw; }
        }

        [DllImport("iphlpapi.dll")]
        static extern uint GetExtendedUdpTable(IntPtr table,ref int length,bool sort,int family,int type,int reserved);
        // Windows MIB_UDPTABLE_OWNER_PID, IPv4 only. Check the port before
        // connecting and reject wildcard or shared binds on the same port.
        public static bool Owned(int port,int pid) {
            int bytes=0;
            for(int i=0;i<4;i++) {
                int capacity=bytes;
                if(capacity<0 || capacity>16777216) break;
                IntPtr table=capacity==0 ? IntPtr.Zero : Marshal.AllocHGlobal(capacity);
                try {
                    uint rc=GetExtendedUdpTable(table,ref bytes,false,2,1,0);
                    if(rc==122) continue;
                    if(rc!=0 || capacity<4) break;
                    int count=Marshal.ReadInt32(table),found=0;
                    if(count<0 || count>(capacity-4)/12) break;
                    for(int row=4;row<4+12*count;row+=12) {
                        if((Marshal.ReadByte(table,row+4)*256+Marshal.ReadByte(table,row+5))!=port) continue;
                        found++;
                        if(Marshal.ReadInt32(table,row)!=0x0100007f || Marshal.ReadInt32(table,row+8)!=pid)
                            return false;
                    }
                    return found==1;
                } finally { if(table!=IntPtr.Zero) Marshal.FreeHGlobal(table); }
            }
            throw new IOException("Cannot verify local game port ownership");
        }

        byte[] Frame(int length,State state) {
            byte[] m=new byte[length+Header];
            Array.Copy(session,m,16);
            m[19]=generation;
            m[16]=1; m[17]=(byte)(host ? 1 : 2);
            m[18]=(byte)(length==0 ? Math.Max(state.Phase,remote.Phase<0 ? 0 : 1) : 5);
            if(length>0) Buffer.BlockCopy(buffer,0,m,Header,length);
            else {
                BitConverter.TryWriteBytes(m.AsSpan(20),state.Seed);
                BitConverter.TryWriteBytes(m.AsSpan(24),state.Self);
                BitConverter.TryWriteBytes(m.AsSpan(28),state.Other);
            }
            return m;
        }
        // Keep the verified party control channel alive while each local
        // game closes its Village socket and travels back to its own base.
        volatile bool returning;
        public void EndGameTraffic() {
            if(!Playing) throw new InvalidOperationException("Return requires a confirmed visit.");
            returning=true;
        }
        bool Open { get { return !returning && gamePid>0 && (host ? local.Phase>=3 && remote.Phase>=2 :
                                                     local.Phase>=2 && remote.Phase>=3); } }
        void Inbound(byte[] data,long now) {
            if(data.Length<Header || data.Length>Maximum || data[16]!=1 ||
               data[17]!=(host ? 2 : 1) || data[19]!=generation || !data.AsSpan(0,16).SequenceEqual(session)) return;
            int phase=data[18];
            if(phase==8 && data.Length==Header && Playing) {
                var result=(Transition)data[20];
                if(result is <Transition.Island or >Transition.Outskirts || data[21]>1 ||
                    BitConverter.ToInt16(data,22)!=0 || BitConverter.ToInt64(data,24)!=0) return;
                if(partner!=Transition.None && partner!=result || departing!=Transition.None && departing!=result)
                    throw new IOException("Different results for the same visit. The campaign stopped.");
                partner=result;
                if(data[21]==1 && departing==result) partnerConfirmed=true;
                return;
            }
            if(phase==7 && Playing) {
                var next=Passage.Decode(data,!host);
                if(next!=null && (latestPassage==null || next.Serial>latestPassage.Serial)) latestPassage=next;
                return;
            }
            if(phase==6 && data.Length>Header && data.Length<=Header+160 && Playing) {
                var cue=Cue.Parse(System.Text.Encoding.ASCII.GetString(data,Header,data.Length-Header),!host);
                if(cue==null) return;
                if(incomingCue==null || cue.Serial>incomingCue.Serial) incomingCue=cue;
                int ack=BitConverter.ToInt32(data,20);
                if(ack>acknowledged && ack<=(outgoingCue?.Serial ?? 0)){
                    acknowledged=ack;
                    Interlocked.Exchange(ref advanced,now);
                }
                return;
            }
            if(phase==5 && data.Length>Header && Open && game!=null) {
                socket.SendTo(data,Header,data.Length-Header,SocketFlags.None,game);
                Interlocked.Increment(ref received);
            } else if(phase<=4 && data.Length==Header && phase>=remote.Phase && !(host && phase==3)) {
                var state=new State(phase,BitConverter.ToInt32(data,20),BitConverter.ToInt32(data,24),BitConverter.ToInt32(data,28));
                if(remote.Phase==4 && (state.Seed!=remote.Seed || state.Self!=remote.Self || state.Other!=remote.Other))
                    throw new InvalidOperationException("Active Village identity changed. Ending this visit.");
                remote=state;
            } else return;
            Interlocked.Exchange(ref lastSeen,now);
        }
        void Outbound() {
            EndPoint ep=new IPEndPoint(IPAddress.Any,0);
            int size=socket.ReceiveFrom(buffer,ref ep);
            var from=(IPEndPoint)ep;
            if(!Open || size<=0 || !IPAddress.Loopback.Equals(from.Address)) return;
            if(game==null) {
                if(!Owned(from.Port,gamePid)) return;
                game=from;
            }
            if(!game.Equals(from)) return;
            if(size>Maximum-Header) throw new IOException("Unexpected Unreal datagram size");
            link.Send(Frame(size,local));
            Interlocked.Increment(ref sent);
        }
        void Run() {
            try {
                long nextPulse=0,nextCheck=0,nextLobby=0,nextCue=0,nextReport=0,nextTransition=0;
                while(!stopped) {
                    long now=clock.ElapsedMilliseconds;
                    if(steam!=null && now>=nextLobby) {
                        steam.Pump();
                        if(steam.Party.Closed) throw new IOException("Steam lobby closed or changed");
                        nextLobby=now+100;
                    }
                    if(link.Ready) {
                        if(now>=nextCheck && Open && game!=null) {
                            if(!Owned(game.Port,gamePid) && !returning) throw new IOException("Lost local game socket");
                            nextCheck=now+1500;
                        }
                        if(departing!=Transition.None && now>=nextTransition) {
                            if(partner!=Transition.None && partner!=departing)
                                throw new IOException("Campaign results differ.");
                            link.Send(TransitionFrame());
                            if(partnerConfirmed) Interlocked.CompareExchange(ref acknowledgedAt,now,-1);
                            nextTransition=now+60;
                        }
                        var report=passageFrame;
                        if(Playing && report!=null && now>=nextReport) {
                            link.Send(report);
                            nextReport=now+80;
                        }
                        var cue=outgoingCue;
                        if(!returning && Playing && cue!=null && now>=nextCue) {
                            link.Send(CueFrame(cue));
                            nextCue=now+50;
                        }
                        if(now>=nextPulse) {
                            link.Send(Frame(0,local));
                            nextPulse=now+250;
                        }
                        for(int i=0;i<128 && socket.Poll(0,SelectMode.SelectRead);i++) Outbound();
                        for(int i=0;i<128;i++) {
                            var m=link.Read();
                            if(m==null) break;
                            Inbound(m,now);
                        }
                    }
                    Thread.Sleep(3);
                }
            } catch(Exception ex) { failure=ex.Message; }
        }
        public void Dispose() {
            stopped=true;
            thread.Join();
            socket.Dispose();
        }
    }
}
