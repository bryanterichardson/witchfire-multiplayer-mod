using System;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;

// Compiled for local test windows only. Never switch the input desktop.
// The name is created here, never inherited from an unrelated program.
public sealed class TrialWindow : IDisposable {
    readonly IntPtr handle;
    public readonly string Name="VillageTrial_"+Guid.NewGuid().ToString("N");
    [DllImport("user32.dll",SetLastError=true,CharSet=CharSet.Unicode)]
    static extern IntPtr CreateDesktop(string name,IntPtr device,IntPtr mode,uint flags,uint rights,IntPtr security);
    [DllImport("user32.dll")] static extern bool CloseDesktop(IntPtr desktop);
    [DllImport("user32.dll")] static extern IntPtr GetThreadDesktop(uint tid);
    [DllImport("kernel32.dll")] static extern uint GetCurrentThreadId();
    [DllImport("user32.dll",CharSet=CharSet.Unicode,SetLastError=true)]
    static extern bool GetUserObjectInformation(IntPtr obj,int which,StringBuilder buf,uint len,out uint needed);
    [StructLayout(LayoutKind.Sequential,CharSet=CharSet.Unicode)]
    struct Startup {
        public int size;
        public string reserved,desktop,title;
        public int x,y,cx,cy,cols,rows,fill,flags;
        public short show,count;
        public IntPtr bytes,input,output,error;
    }
    [StructLayout(LayoutKind.Sequential)]
    struct Info { public IntPtr process,thread; public int pid,tid; }
    [DllImport("kernel32.dll",SetLastError=true,CharSet=CharSet.Unicode)]
    static extern bool CreateProcess(string app,StringBuilder line,IntPtr a,IntPtr b,bool inherit,uint flags,
        IntPtr environment,string folder,ref Startup start,out Info info);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
    public TrialWindow() {
        handle=CreateDesktop(Name,IntPtr.Zero,IntPtr.Zero,0,0xcf,IntPtr.Zero);
        if(handle==IntPtr.Zero) throw new Win32Exception();
    }
    public void Dispose(){CloseDesktop(handle);}
    public static string Current() {
        var name=new StringBuilder(256);
        if(!GetUserObjectInformation(GetThreadDesktop(GetCurrentThreadId()),2,name,512,out uint size))
            throw new Win32Exception();
        return name.ToString();
    }
    public static Process Start(ProcessStartInfo s,string desktop,string output) {
        if(!Regex.IsMatch(desktop,"^VillageTrial_[a-f0-9]{32}$") || !Path.IsPathFullyQualified(s.FileName) ||
           s.ArgumentList.Count!=0 || s.FileName.Contains('"')) throw new InvalidDataException();
        var start=new Startup { size=Marshal.SizeOf<Startup>(),desktop=desktop };
        using var log=output==null ? null : new FileStream(output,FileMode.CreateNew,FileAccess.Write,FileShare.ReadWrite|FileShare.Inheritable);
        if(log!=null) {
            start.flags=0x101;
            start.input=(IntPtr)(-1);
            start.output=start.error=log.SafeFileHandle.DangerousGetHandle();
        }
        var cmd=new StringBuilder("\""+s.FileName+"\" "+s.Arguments);
        string vars=string.Join("\0",s.Environment.OrderBy(e=>e.Key,StringComparer.OrdinalIgnoreCase)
            .Select(e=>e.Key+"="+e.Value))+"\0\0";
        var block=Marshal.StringToHGlobalUni(vars);
        try {
            if(!CreateProcess(s.FileName,cmd,IntPtr.Zero,IntPtr.Zero,log!=null,0x08000400,block,
                s.WorkingDirectory,ref start,out Info pi)) throw new Win32Exception();
            try {
                var child=Process.GetProcessById(pi.pid);
                _=child.Handle;
                return child;
            } finally { CloseHandle(pi.thread); CloseHandle(pi.process); }
        } finally { Marshal.FreeHGlobal(block); }
    }
}
