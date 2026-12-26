using System;
using System.IO;
using System.Globalization;
using System.Runtime.InteropServices;

namespace WitchfireCoop {
    // Per-window focus loss only. Never activate a window or forward input.
    public sealed class WindowWatch {
        [DllImport("user32.dll")]
        static extern IntPtr GetForegroundWindow();
        [DllImport("user32.dll")]
        static extern uint GetWindowThreadProcessId(IntPtr hwnd, out uint processId);

        delegate bool Visit(IntPtr window,IntPtr data);
        [DllImport("user32.dll")] static extern bool EnumWindows(Visit visit,IntPtr data);
        [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr window);
        [DllImport("user32.dll",CharSet=CharSet.Unicode)]
        static extern int GetClassName(IntPtr window,System.Text.StringBuilder text,int size);
        [DllImport("user32.dll")] static extern bool PostMessage(IntPtr window,uint msg,IntPtr w,IntPtr l);
        public static IntPtr GameHandle(int pid) {
            IntPtr result=IntPtr.Zero;
            int count=0;
            EnumWindows((window,data)=>{
                uint owner;
                if(GetWindowThreadProcessId(window,out owner)!=0 && owner==(uint)pid && IsWindowVisible(window)) {
                    var name=new System.Text.StringBuilder(96);
                    if(GetClassName(window,name,name.Capacity)>0 && name.ToString()=="UnrealWindow") {
                        result=window;
                        count++;
                    }
                }
                return true;
            },IntPtr.Zero);
            return count==1 ? result : IntPtr.Zero;
        }
        public static bool RequestClose(int pid) {
            var window=GameHandle(pid);
            uint owner;
            return window!=IntPtr.Zero && GetWindowThreadProcessId(window,out owner)!=0 && owner==(uint)pid &&
                PostMessage(window,0x10,IntPtr.Zero,IntPtr.Zero);
        }
        readonly string file;
        readonly uint game;
        bool here;
        int count;
        string pending;

        public WindowWatch(string folder,int pid) {
            if(pid<=0) throw new ArgumentException("Invalid game PID");
            game=(uint)pid;
            Guard.Direct(folder);
            file=Path.Combine(folder,"focus.local");
            Guard.Direct(file);
        }
        public void Tick() {
            uint pid;
            IntPtr handle=GetForegroundWindow();
            if(handle==IntPtr.Zero || GetWindowThreadProcessId(handle,out pid)==0) return;
            Observe(pid==game,DateTimeOffset.UtcNow.ToUnixTimeSeconds());
        }
        internal void Observe(bool focused,long now) {
            if(here && !focused)
                pending=(++count).ToString(CultureInfo.InvariantCulture)+"."+now.ToString(CultureInfo.InvariantCulture)+"!";
            here=focused;
            if(pending==null) return;
            try{
                Guard.Direct(file);
                File.WriteAllText(file,pending);
                pending=null;
            }catch(IOException){ /* Retry while the game has the file open. */ }
        }
    }
}
