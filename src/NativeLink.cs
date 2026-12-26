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
                if(string.IsNullOrEmpty(text) || text.Length>100) return null;
                string[] fields=text.Split(',');
                if(fields.Length!=12) return null;
                Span<int> v=stackalloc int[12];
                for(int i=0;i<v.Length;i++)
                    if(!int.TryParse(fields[i],System.Globalization.NumberStyles.None,
                        System.Globalization.CultureInfo.InvariantCulture,out v[i])) return null;
                // sample, shot, yaw, pitch+90, portal, fall, patient, progress,
                // held key for this fall, release counter, Village story mask,
                // guest's latest item request. The server chooses any reward.
                if(v[10]>2047 || v[11]>65535 || (fromHost && v[11]!=0)) return null;
                if(v[0]==0 || v[0]>9999999 || v[1]>999999 || v[2]>=3600 || v[3]>1800 ||
                    v[4]>1 || v[5]>99999 || v[6]>3 || v[7]>100 || v[8]>1 || v[9]>999999) return null;
                if(fromHost ? (v[8]!=0 || v[9]!=0) : (v[4]!=0 || v[6]!=0 || v[7]!=0)) return null;
                return new Cue(v[0],text);
            }
        }
        volatile Cue outgoingCue,incomingCue;
        public Cue LatestCue => incomingCue;
        public void PublishCue(string text) {
            var cue=Cue.Parse(text,host);
            if(cue!=null && (outgoingCue==null || cue.Serial>outgoingCue.Serial)) outgoingCue=cue;
        }
        bool Playing => local.Phase==4 && remote.Phase==4 && local.Seed==remote.Seed &&
            local.Self==remote.Other && local.Other==remote.Self;
        byte[] CueFrame(Cue cue) {
            byte[] m=new byte[Header+cue.Value.Length];
            Array.Copy(session,m,16);
            m[16]=1; m[17]=(byte)(host ? 1 : 2); m[18]=6;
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
        public void Publish(int phase,int seed=0,int self=0,int other=0) {
            if(phase<2 || phase>4 || phase<local.Phase || (phase==3 && !host) ||
               (phase==4 && (self<=0 || other<=0 || self==other)))
                throw new InvalidOperationException("Invalid expedition status");
            local=new State(phase,seed,self,other);
        }

        public NativeLink(SteamParty party) : this(party,party.Party.Host,party.Party.Session,17777) { }
        internal NativeLink(IPartyLink channel,bool isHost,string key,int hostPort) {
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
            public void Send(byte[] m) { if(Other.q.Count<2048) Other.q.Enqueue(m); }
        }
        public static NativeLink[] LocalPair(int hostPort=17777) {
            var a=new Pipe(); var b=new Pipe(); a.Other=b; b.Other=a;
            string key=Guid.NewGuid().ToString("N");
            var first=new NativeLink(a,true,key,hostPort);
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
        bool Open { get { return gamePid>0 && (host ? local.Phase>=3 && remote.Phase>=2 :
                                                     local.Phase>=2 && remote.Phase>=3); } }
        void Inbound(byte[] data,long now) {
            if(data.Length<Header || data.Length>Maximum || data[16]!=1 ||
               data[17]!=(host ? 2 : 1) || data[19]!=0 || !data.AsSpan(0,16).SequenceEqual(session)) return;
            int phase=data[18];
            if(phase==6 && data.Length>Header && data.Length<=Header+100 && Playing) {
                var cue=Cue.Parse(System.Text.Encoding.ASCII.GetString(data,Header,data.Length-Header),!host);
                if(cue!=null && (incomingCue==null || cue.Serial>incomingCue.Serial)) incomingCue=cue;
                return;
            }
            if(phase==5 && data.Length>Header && Open && game!=null) {
                socket.SendTo(data,Header,data.Length-Header,SocketFlags.None,game);
                Interlocked.Increment(ref received);
            } else if(phase<=4 && data.Length==Header && phase>=remote.Phase && !(host && phase==3)) {
                remote=new State(phase,BitConverter.ToInt32(data,20),BitConverter.ToInt32(data,24),BitConverter.ToInt32(data,28));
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
                long nextPulse=0,nextCheck=0,nextLobby=0,nextCue=0;
                while(!stopped) {
                    long now=clock.ElapsedMilliseconds;
                    if(steam!=null && now>=nextLobby) {
                        steam.Pump();
                        if(steam.Party.Closed) throw new IOException("Steam lobby closed or changed");
                        nextLobby=now+100;
                    }
                    if(link.Ready) {
                        if(now>=nextCheck && Open && game!=null) {
                            if(!Owned(game.Port,gamePid)) throw new IOException("Lost local game socket");
                            nextCheck=now+1500;
                        }
                        var cue=outgoingCue;
                        if(Playing && cue!=null && now>=nextCue) {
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
