using System;
using System.IO;
using System.Runtime.InteropServices;

namespace WitchfireCoop {
    // The helper runs in its own 64-bit PowerShell 7 process. Load only
    // Witchfire's checked copy, without adding anything to the game directory.
    public static class SteamApi {
        const string Library="WitchfirePartySteam";
        const string Expected="CA1FA9A7609AB10B7926400559CF073E5888423CC156AF72C6027D72A89EEA73";
        static IntPtr module;
        public static string CheckLibrary(string apps) {
            if(!Environment.Is64BitProcess) throw new PlatformNotSupportedException("Use 64-bit PowerShell 7.");
            string path=Path.Join(apps,@"common\Witchfire\Engine\Binaries\ThirdParty\Steamworks\Steamv151\Win64\steam_api64.dll");
            Guard.Direct(path);
            if(Guard.Hash(path)!=Expected) throw new IOException("Unsupported Witchfire Steam library");
            return Path.GetFullPath(path);
        }
        internal static void Bind(string apps) {
            if(module!=IntPtr.Zero) return;
            Guard.Check(apps);
            module=NativeLibrary.Load(CheckLibrary(apps));
            NativeLibrary.SetDllImportResolver(typeof(SteamApi).Assembly,
                (name,assembly,search)=>name==Library ? module : IntPtr.Zero);
        }
        [StructLayout(LayoutKind.Sequential,Size=136)]
        internal struct Identity { internal int Kind,Size; }
        [DllImport(Library,EntryPoint="SteamAPI_Init",ExactSpelling=true)]
        [return: MarshalAs(UnmanagedType.I1)]
        internal static extern bool Init();
        [DllImport(Library,EntryPoint="SteamAPI_RunCallbacks",ExactSpelling=true)]
        internal static extern void RunCallbacks();
        [DllImport(Library,EntryPoint="SteamAPI_Shutdown",ExactSpelling=true)]
        internal static extern void Shutdown();
        [DllImport(Library,EntryPoint="SteamAPI_SteamMatchmaking_v009",ExactSpelling=true)]
        internal static extern IntPtr SteamMatchmaking_v009();
        [DllImport(Library,EntryPoint="SteamAPI_SteamFriends_v017",ExactSpelling=true)]
        internal static extern IntPtr SteamFriends_v017();
        [DllImport(Library,EntryPoint="SteamAPI_SteamUser_v021",ExactSpelling=true)]
        internal static extern IntPtr SteamUser_v021();
        [DllImport(Library,EntryPoint="SteamAPI_SteamUtils_v010",ExactSpelling=true)]
        internal static extern IntPtr SteamUtils_v010();
        [DllImport(Library,EntryPoint="SteamAPI_SteamNetworkingMessages_SteamAPI_v002",ExactSpelling=true)]
        internal static extern IntPtr SteamNetworkingMessages_SteamAPI_v002();
        [DllImport(Library,EntryPoint="SteamAPI_ISteamUser_GetSteamID",ExactSpelling=true)]
        internal static extern ulong GetSteamID(IntPtr u);
        [DllImport(Library,EntryPoint="SteamAPI_ISteamUtils_GetAppID",ExactSpelling=true)]
        internal static extern uint GetAppID(IntPtr utils);
        [DllImport(Library,EntryPoint="SteamAPI_ISteamUtils_IsAPICallCompleted",ExactSpelling=true)]
        [return: MarshalAs(UnmanagedType.I1)]
        internal static extern bool IsAPICallCompleted(IntPtr utils,ulong call,out byte failed);
        [DllImport(Library,EntryPoint="SteamAPI_ISteamUtils_GetAPICallResult",ExactSpelling=true)]
        [return: MarshalAs(UnmanagedType.I1)]
        internal static extern bool GetAPICallResult(IntPtr utils,ulong call,[Out] byte[] data,int length,int type,out byte failed);
        [DllImport(Library,EntryPoint="SteamAPI_ISteamFriends_GetFriendRelationship",ExactSpelling=true)]
        internal static extern int GetFriendRelationship(IntPtr f,ulong user);
        [DllImport(Library,EntryPoint="SteamAPI_ISteamMatchmaking_CreateLobby",ExactSpelling=true)]
        internal static extern ulong CreateLobby(IntPtr mm,int visibility,int capacity);
        [DllImport(Library,EntryPoint="SteamAPI_ISteamMatchmaking_JoinLobby",ExactSpelling=true)]
        internal static extern ulong JoinLobby(IntPtr mm,ulong lobby);
        [DllImport(Library,EntryPoint="SteamAPI_ISteamMatchmaking_LeaveLobby",ExactSpelling=true)]
        internal static extern void LeaveLobby(IntPtr mm,ulong lobby);
        [DllImport(Library,EntryPoint="SteamAPI_ISteamMatchmaking_RequestLobbyData",ExactSpelling=true)]
        [return: MarshalAs(UnmanagedType.I1)]
        internal static extern bool RequestLobbyData(IntPtr mm,ulong lobby);
        [DllImport(Library,EntryPoint="SteamAPI_ISteamMatchmaking_GetLobbyOwner",ExactSpelling=true)]
        internal static extern ulong GetLobbyOwner(IntPtr mm,ulong lobby);
        [DllImport(Library,EntryPoint="SteamAPI_ISteamMatchmaking_GetNumLobbyMembers",ExactSpelling=true)]
        internal static extern int GetNumLobbyMembers(IntPtr mm,ulong lobby);
        [DllImport(Library,EntryPoint="SteamAPI_ISteamMatchmaking_GetLobbyMemberByIndex",ExactSpelling=true)]
        internal static extern ulong GetLobbyMemberByIndex(IntPtr mm,ulong lobby,int i);
        [DllImport(Library,EntryPoint="SteamAPI_ISteamMatchmaking_GetLobbyData",ExactSpelling=true)]
        internal static extern IntPtr GetLobbyData(IntPtr mm,ulong lobby,string key);
        [DllImport(Library,EntryPoint="SteamAPI_ISteamMatchmaking_SetLobbyData",ExactSpelling=true)]
        [return: MarshalAs(UnmanagedType.I1)]
        internal static extern bool SetLobbyData(IntPtr mm,ulong lobby,string key,string value);
        [DllImport(Library,EntryPoint="SteamAPI_ISteamMatchmaking_GetLobbyMemberData",ExactSpelling=true)]
        internal static extern IntPtr GetLobbyMemberData(IntPtr mm,ulong lobby,ulong user,string key);
        [DllImport(Library,EntryPoint="SteamAPI_ISteamMatchmaking_SetLobbyMemberData",ExactSpelling=true)]
        internal static extern void SetLobbyMemberData(IntPtr mm,ulong lobby,string key,string value);
        [DllImport(Library,EntryPoint="SteamAPI_SteamNetworkingIdentity_SetSteamID64",ExactSpelling=true)]
        internal static extern void SetSteamID64(ref Identity id,ulong steamId);
        [DllImport(Library,EntryPoint="SteamAPI_SteamNetworkingIdentity_GetSteamID64",ExactSpelling=true)]
        internal static extern ulong GetSteamID64(IntPtr identity);
        [DllImport(Library,EntryPoint="SteamAPI_ISteamNetworkingMessages_SendMessageToUser",ExactSpelling=true)]
        internal static extern int SendMessageToUser(IntPtr channel,ref Identity id,byte[] data,uint size,int flags,int port);
        [DllImport(Library,EntryPoint="SteamAPI_ISteamNetworkingMessages_ReceiveMessagesOnChannel",ExactSpelling=true)]
        internal static extern int ReceiveMessagesOnChannel(IntPtr channel,int port,out IntPtr packet,int max);
        [DllImport(Library,EntryPoint="SteamAPI_ISteamNetworkingMessages_CloseSessionWithUser",ExactSpelling=true)]
        [return: MarshalAs(UnmanagedType.I1)]
        internal static extern bool CloseSessionWithUser(IntPtr channel,ref Identity id);
        [DllImport(Library,EntryPoint="SteamAPI_ISteamNetworkingMessages_CloseChannelWithUser",ExactSpelling=true)]
        [return: MarshalAs(UnmanagedType.I1)]
        internal static extern bool CloseChannelWithUser(IntPtr channel,ref Identity id,int port);
        [DllImport(Library,EntryPoint="SteamAPI_SteamNetworkingMessage_t_Release",ExactSpelling=true)]
        internal static extern void Release(IntPtr message);
    }
}
