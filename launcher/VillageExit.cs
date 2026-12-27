using System;

namespace WitchfireCoop {
    // One instance per confirmed native visit, owned by the host. The entry
    // point is intentionally offline until the two games can return safely.
    // Use the arch bits from NativePortal. Only the server knows whether both
    // living characters are inside the real volume and whether it is safe.
    public sealed class VillageExit {
        public enum Result { Idle, Voting, Checking, Declined, Expired, Interrupted, Unsafe, Ready, Consumed }
        public enum Reply { None, Yes, No, Confirm }
        public readonly record struct World(int Active,int Site,bool BothInside,bool BothStanding,
                                            bool Clear,bool Open,bool Collapsing);
        public readonly record struct Answer(Guid Ballot,int Player,long Sequence,int Site,Reply Decision);

        readonly int partner;
        long lastTime=-1,deadline,confirmedSince=-1,lastReport=-1,lastSequence;
        public Guid Ballot { get; private set; }
        public int Site { get; private set; }
        public Result State { get; private set; }
        public VillageExit(int hostId,int partnerId) {
            if(hostId<=0 || partnerId<=0 || hostId==partnerId) throw new ArgumentException("Expected two players.");
            partner=partnerId;
        }

        // Read time and connection status from the local launcher. No peer
        // clock, position, level path, save name or inventory crosses here.
        static bool Usable(World w) {
            return w.Site>0 && (w.Site & (w.Site-1))==0 && w.Active>0 && w.Active<(1<<20) &&
                (w.Active & w.Site)!=0 && w.BothInside && w.BothStanding && w.Clear && w.Open && !w.Collapsing;
        }
        public bool Propose(long now,World host,bool connected) {
            if(State is Result.Voting or Result.Checking or Result.Ready or Result.Consumed ||
               now<0 || now<lastTime || now>long.MaxValue-25000 || !connected || !Usable(host)) return false;
            Ballot=Guid.NewGuid();
            Site=host.Site;
            State=Result.Voting;
            lastTime=now;
            deadline=now+20000;
            confirmedSince=lastReport=-1;
            lastSequence=0;
            return true;
        }

        public bool TakeReady(long now,World host,bool connected,Guid ballot) {
            if(State!=Result.Ready || ballot!=Ballot) return false;
            if(!connected || now<lastTime || now-lastTime>250 || host.Site!=Site || !Usable(host)) {
                State=Result.Interrupted;
                return false;
            }
            State=Result.Consumed;
            return true;
        }

        // Call on every host tick, even without a reply. Require another
        // affirmative observation after consent and two seconds of agreement.
        // This is a one-shot decision. It cannot initiate travel or save.
        public Result Tick(long now,World host,bool connected,bool cancel,Answer other) {
            if(State==Result.Ready && (cancel || !connected || now<lastTime || now-lastTime>250 ||
                host.Site!=Site || !Usable(host) || (other.Decision==Reply.No && other.Ballot==Ballot &&
                other.Player==partner && other.Sequence>lastSequence))) return State=Result.Interrupted;
            if(State!=Result.Voting && State!=Result.Checking) return State;
            if(!connected || now<lastTime) return State=Result.Interrupted;
            if(now>=deadline) return State=Result.Expired;
            if(now-lastTime>500) return State=Result.Interrupted;
            lastTime=now;
            if(cancel) return State=Result.Declined;
            if(host.Site!=Site || !Usable(host)) return State=Result.Unsafe;
            if(State==Result.Checking && now-lastReport>500) return State=Result.Interrupted;
            if(other.Ballot!=Ballot || other.Player!=partner || other.Sequence<=lastSequence) return State;
            if(other.Decision==Reply.No) return State=Result.Declined;
            if(other.Site!=Site) return State=Result.Unsafe;
            lastSequence=other.Sequence;
            if(State==Result.Voting && other.Decision==Reply.Yes) {
                deadline=now+5000;
                lastReport=now;
                State=Result.Checking;
            } else if(State==Result.Checking && other.Decision==Reply.Confirm) {
                lastReport=now;
                if(confirmedSince<0) confirmedSince=now;
                if(now-confirmedSince>=2000) State=Result.Ready;
            }
            return State;
        }
    }
}
