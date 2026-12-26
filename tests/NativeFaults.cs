using System;
using System.Collections.Concurrent;
using System.Diagnostics;
using System.Net;
using System.Net.Sockets;
using System.Threading;

namespace WitchfireCoop {
    // Synthetic Steam transport. A real loopback socket sits at each end.
    internal sealed class DelayedPeer : IPartyLink {
        internal DelayedPeer Other;
        internal volatile bool On=true;
        internal int Count;
        internal byte[] Last;
        public bool Ready { get { return On; } }
        readonly ConcurrentQueue<Tuple<long,byte[]>> incoming=new ConcurrentQueue<Tuple<long,byte[]>>();
        public void Send(byte[] message) {
            Last=(byte[])message.Clone();
            int seq=Interlocked.Increment(ref Count);
            if(seq==1 || seq%7==0) return;
            Other.incoming.Enqueue(Tuple.Create(Environment.TickCount64+40+seq%5*10,message));
        }
        public byte[] Read() {
            Tuple<long,byte[]> m;
            return incoming.TryPeek(out m) && m.Item1<=Environment.TickCount64 && incoming.TryDequeue(out m) ? m.Item2 : null;
        }
        internal void Inject(byte[] data) { incoming.Enqueue(Tuple.Create(0L,data)); }
    }

    public static class NativeFaults {
        static UdpClient Bind() {
            var udp=new UdpClient(new IPEndPoint(IPAddress.Loopback,0));
            udp.Client.ReceiveTimeout=1000;
            return udp;
        }
        static void Wait(Func<bool> check) {
            var timer=Stopwatch.StartNew();
            while(!check()) {
                if(timer.ElapsedMilliseconds>4500) throw new Exception("Delayed handshake timed out");
                Thread.Sleep(10);
            }
        }
        public static void Test() {
            using var h=Bind();
            using var g=Bind();
            var left=new DelayedPeer();
            var right=new DelayedPeer();
            left.Other=right; right.Other=left;
            int port=((IPEndPoint)h.Client.LocalEndPoint).Port;
            string session=Guid.NewGuid().ToString("N");
            using var host=new NativeLink(left,true,session,port);
            using var guest=new NativeLink(right,false,session,port);
            host.Attach(Environment.ProcessId);
            guest.Attach(Environment.ProcessId);
            Wait(()=>host.Peer.Phase==1 && guest.Peer.Phase==1);
            if(left.Count<3 || right.Count<3) throw new Exception("Missed initial packet loss");
            host.Publish(2,24461); guest.Publish(2,24461);
            Wait(()=>host.Peer.Phase==2 && guest.Peer.Phase==2);
            var old=(byte[])left.Last.Clone();
            host.Publish(3,24461);
            Wait(()=>guest.Peer.Phase==3);
            right.Inject(old);
            Thread.Sleep(200);
            if(guest.Peer.Phase!=3) throw new Exception("Stale travel notification");
            var destination=new IPEndPoint(IPAddress.Loopback,guest.Port);
            var reply=new IPEndPoint(IPAddress.Loopback,host.Port);
            IPEndPoint source=null;
            for(int i=0;i<12;i++) {
                g.Send(new byte[]{17,18},2,destination);
                Thread.Sleep(10);
            }
            Wait(()=>h.Available>0);
            if(h.Receive(ref source)[0]!=17 || source.Port!=host.Port) throw new Exception("Invalid guest message");
            for(int i=0;i<12;i++) {
                h.Send(new byte[]{27,28},2,reply);
                Thread.Sleep(10);
            }
            Wait(()=>g.Available>0);
            if(g.Receive(ref source)[0]!=27 || source.Port!=guest.Port) throw new Exception("Invalid host message");
            Thread.Sleep(400);
            if(host.Received<7 || host.Received>=12 || guest.Received<7 || guest.Received>=12)
                throw new Exception("Unexpected drop count");
            long start=host.Received;
            var frame=new byte[33];
            Array.Copy(Guid.ParseExact(session,"N").ToByteArray(),frame,16);
            frame[16]=1; frame[17]=2; frame[18]=5;
            left.Inject(Array.Empty<byte>());
            left.Inject(new byte[NativeLink.Maximum+1]);
            foreach(var index in new[]{0,16,17,18,19}) {
                var bad=(byte[])frame.Clone();
                bad[index]^=255;
                left.Inject(bad);
            }
            Thread.Sleep(230);
            if(host.Received!=start) throw new Exception("Foreign or malformed datagram accepted");
            left.On=false;
            Thread.Sleep(110);
            long before=host.Sent;
            h.Send(new byte[]{9},1,reply);
            Thread.Sleep(150);
            if(host.Sent!=before) throw new Exception("Forwarded without a ready partner");
            if(host.Failure!=null || guest.Failure!=null) throw new Exception("Unexpected relay failure");
        }
    }
}
