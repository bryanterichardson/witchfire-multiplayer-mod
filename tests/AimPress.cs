using System;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

namespace WitchfireCoop {
    public static class AimPress {
        [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h,out uint owner);
        [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr h,StringBuilder name,int length);
        [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern bool PostMessage(IntPtr h,uint id,IntPtr code,IntPtr data);
        static bool Matches(Process game,IntPtr window) {
            var name=new StringBuilder(100);
            return !game.HasExited && window!=IntPtr.Zero && GetWindowThreadProcessId(window,out uint id)!=0 &&
                id==(uint)game.Id && GetClassName(window,name,name.Capacity)>0 && name.ToString()=="UnrealWindow";
        }
        [DllImport("user32.dll")] static extern bool GetClientRect(IntPtr window,[Out] int[] rect);
        public static void Action(Process game,string path,string action) {
            var window=WindowWatch.GameHandle(game.Id);
            var bounds=new int[4];
            if(!Matches(game,window) || !string.Equals(game.MainModule.FileName,path,StringComparison.OrdinalIgnoreCase)
                || !GetClientRect(window,bounds) || bounds[2]<320 || bounds[3]<180)
                throw new InvalidDataException("Expected one live local test window");
            if(action=="Primary") { Tap(game,window,0x31,0x02); return; }
            if(action=="Secondary") { Tap(game,window,0x32,0x03); return; }
            if(action=="InteractionE" || action=="InteractionF") {
                bool e=action=="InteractionE";
                Tap(game,window,e ? 0x45 : 0x46,e ? 0x12 : 0x21,840);
                return;
            }
            if(action=="StartExpedition") { Tap(game,window,0x20,0x39,2300); return; }
            if(action=="Character") { Tap(game,window,0x73,0x3e); return; }
            if(action=="Destination") { Tap(game,window,0x74,0x3f); return; }
            bool shot=action=="Single" || action=="HoldFire",walk=action=="Walk";
            if(!shot && !walk && action!="Reload") throw new ArgumentException("Unknown test input");
            int data=shot ? ((bounds[2]/2)|((bounds[3]/2)<<16)) : walk ? 0x110001 : 0x130001;
            var key=(IntPtr)(walk ? 0x57 : 0x52);
            if(!PostMessage(window,shot ? 0x201u : 0x100u,shot ? (IntPtr)1 : key,(IntPtr)data))
                throw new IOException("Test action unavailable");
            try { Thread.Sleep(action=="HoldFire" ? 1550 : shot ? 220 : walk ? 620 : 310); }
            finally {
                var up=shot ? data : data|unchecked((int)0xc0000000);
                if(!Matches(game,window) || !PostMessage(window,shot ? 0x202u : 0x101u,shot ? IntPtr.Zero : key,(IntPtr)up))
                    throw new IOException("Test release unavailable");
            }
        }
        public static void Melee(Process game,string path) {
            var window=WindowWatch.GameHandle(game.Id);
            if(!Matches(game,window) || !string.Equals(game.MainModule.FileName,path,StringComparison.OrdinalIgnoreCase))
                throw new InvalidDataException("Expected a verified rehearsal window");
            var point=(IntPtr)(420|(240<<16));
            if(!PostMessage(window,0x207,(IntPtr)16,point)) throw new IOException("Melee unavailable");
            try { Thread.Sleep(160); }
            finally {
                if(!Matches(game,window) || !PostMessage(window,0x208,IntPtr.Zero,point))
                    throw new IOException("Melee release unavailable");
            }
        }
        public static void Pause(Process game,string path) {
            var window=WindowWatch.GameHandle(game.Id);
            if(!Matches(game,window) || !string.Equals(game.MainModule.FileName,path,StringComparison.OrdinalIgnoreCase))
                throw new InvalidDataException("Expected a verified rehearsal window");
            Tap(game,window,0x1b,0x01);
        }
        public static void Jump(Process game,string path) {
            game.Refresh();
            var window=WindowWatch.GameHandle(game.Id);
            if(!Matches(game,window) || !string.Equals(game.MainModule.FileName,path,StringComparison.OrdinalIgnoreCase))
                throw new InvalidDataException("Expected an active training window");
            Tap(game,window,32,0x39);
        }
        public static void ExitVote(Process game,string path,bool cancel) {
            game.Refresh();
            var window=WindowWatch.GameHandle(game.Id);
            if(!Matches(game,window) || !string.Equals(game.MainModule.FileName,path,StringComparison.OrdinalIgnoreCase))
                throw new InvalidDataException("Expected an active training window");
            Tap(game,window,cancel?0x77:0x76,cancel?0x42:0x41);
        }
        public static void Arcana(Process game,string path) {
            var window=WindowWatch.GameHandle(game.Id);
            if(!Matches(game,window) || !string.Equals(game.MainModule.FileName,path,StringComparison.OrdinalIgnoreCase))
                throw new InvalidDataException("Expected an active training window");
            Tap(game,window,0x75,0x40);
        }
        public static void Collect(Process game,string path) {
            var window=WindowWatch.GameHandle(game.Id);
            if(!Matches(game,window) || !string.Equals(game.MainModule.FileName,path,StringComparison.OrdinalIgnoreCase))
                throw new InvalidDataException("Expected an active training window");
            Tap(game,window,0x45,0x12);
        }
        static void Tap(Process game,IntPtr window,int key,int scan,int duration=180) {
            var button=(IntPtr)key;
            if(!PostMessage(window,0x100,button,(IntPtr)((scan<<16)|1))) throw new IOException("Key unavailable");
            try { Thread.Sleep(duration); }
            finally {
                if(!Matches(game,window) || !PostMessage(window,0x101,button,(IntPtr)(unchecked((int)0xc0000001)|(scan<<16))))
                    throw new IOException("Key release unavailable");
            }
        }
        public static void Help(Process game,string path,bool tap) {
            game.Refresh();
            var window=WindowWatch.GameHandle(game.Id);
            if(!Matches(game,window) || !string.Equals(game.MainModule.FileName,path,StringComparison.OrdinalIgnoreCase))
                throw new InvalidDataException("Expected an active training window");
            var h=(IntPtr)0x48;
            if(!PostMessage(window,0x100,h,(IntPtr)0x230001)) throw new IOException("Hold unavailable");
            try { Thread.Sleep(tap ? 950 : 5250); }
            finally {
                if(!Matches(game,window) || !PostMessage(window,0x101,h,(IntPtr)unchecked((int)0xc0230001)))
                    throw new IOException("Hold release unavailable");
            }
        }
        // Right button on a verified local training window. No global input.
        public static void Hold(Process game,string path) {
            game.Refresh();
            var window=WindowWatch.GameHandle(game.Id);
            if(!Matches(game,window) || !string.Equals(game.MainModule.FileName,path,StringComparison.OrdinalIgnoreCase))
                throw new InvalidDataException("Expected Witchfire training process");
            IntPtr point=(IntPtr)(420|(240<<16));
            if(!PostMessage(window,0x204,(IntPtr)2,point)) throw new IOException("Aim unavailable");
            try { Thread.Sleep(3400); }
            finally {
                if(!Matches(game,window) || !PostMessage(window,0x205,IntPtr.Zero,point))
                    throw new IOException("Aim release unavailable");
            }
        }
    }
}
