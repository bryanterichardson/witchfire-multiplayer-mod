using System;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

namespace WitchfireCoop {
    // Private native test only. Aim is set by the training pawn. A single
    // press and release go to the verified test window, with no focus or
    // system pointer change and no targeting of the active desktop.
    public static class RangePress {
        [StructLayout(LayoutKind.Sequential)]
        struct Bounds { public int left,top,right,bottom; }
        [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h,out uint owner);
        [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr h,StringBuilder name,int length);
        [DllImport("user32.dll")] static extern bool GetClientRect(IntPtr h,out Bounds r);
        [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern bool PostMessage(IntPtr h,uint id,IntPtr code,IntPtr data);
        static bool Matches(Process game,IntPtr window) {
            uint owner;
            var name=new StringBuilder(100);
            return !game.HasExited && window!=IntPtr.Zero && GetWindowThreadProcessId(window,out owner)!=0 &&
                owner==(uint)game.Id && GetClassName(window,name,name.Capacity)>0 && name.ToString()=="UnrealWindow";
        }
        enum Action { Walk, Reload, Single }
        public static void Walk(Process game,string path) { Press(game,path,Action.Walk); }
        public static void Reload(Process game,string path) { Press(game,path,Action.Reload); }
        public static void Single(Process game,string path) { Press(game,path,Action.Single); }
        static void Press(Process game,string path,Action action) {
            if(game.HasExited || !string.Equals(game.MainModule.FileName,path,StringComparison.OrdinalIgnoreCase))
                throw new InvalidDataException("Expected Witchfire training process");
            game.Refresh();
            IntPtr window=game.MainWindowHandle;
            Bounds b;
            if(!Matches(game,window) || !GetClientRect(window,out b) || b.right<320 || b.bottom<180 ||
                b.right>32767 || b.bottom>32767) throw new InvalidDataException("Expected valid training window");
            var p=(IntPtr)((b.right/2)|((b.bottom/2)<<16));
            if(action==Action.Walk || action==Action.Reload) {
                bool walk=action==Action.Walk;
                var code=(IntPtr)(walk ? 0x57 : 0x52);
                int down=walk ? 0x110001 : 0x130001;
                if(!PostMessage(window,0x100,code,(IntPtr)down)) throw new InvalidOperationException(action+" unavailable");
                try { Thread.Sleep(walk ? 620 : 310); }
                finally {
                    if(!Matches(game,window) || !PostMessage(window,0x101,code,(IntPtr)(down|unchecked((int)0xc0000000))))
                        throw new InvalidOperationException(action+" release unavailable");
                }
                return;
            }
            if(!PostMessage(window,0x201,(IntPtr)1,p)) throw new InvalidOperationException("Training trigger unavailable");
            try { Thread.Sleep(220); }
            finally {
                if(!Matches(game,window) || !PostMessage(window,0x202,IntPtr.Zero,p))
                    throw new InvalidOperationException("Training trigger release unavailable");
            }
        }
    }
}
