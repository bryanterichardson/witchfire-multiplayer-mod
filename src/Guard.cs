using System;
using System.IO;
using System.Security.Cryptography;
using System.Text.RegularExpressions;

namespace WitchfireCoop {
    public static class Guard {
        public const string Build = "24222647";
        public const string Expected = "09023AC7FA536A2040B885D573D62A6C0EA2BA7BA7648A23BBD5D97E56B0A990";
        public const string GameExe = "Witchfire-Win64-Shipping.exe";

        public static string Hash(string path) {
            using (var input = File.OpenRead(path))
            using (var sha = SHA256.Create())
                return BitConverter.ToString(sha.ComputeHash(input)).Replace("-", "");
        }

        // Include file boundaries and names. Do not include local settings,
        // saves, account identifiers, install locations or generated files.
        public static string Revision(string root,string[] files) {
            var entries=(string[])files.Clone();
            Array.Sort(entries,StringComparer.Ordinal);
            if(entries.Length==0) throw new IOException("Missing client inventory");
            var list=new System.Text.StringBuilder();
            string prior=null;
            foreach(string file in entries) {
                if(string.IsNullOrEmpty(file) || !Regex.IsMatch(file,@"\A(?:src/)?[A-Za-z0-9_-]+\.(cs|lua|ps1)\z")
                    || file==prior) throw new IOException("Invalid runtime entry");
                string path=Path.Combine(root,file);
                Direct(path);
                if(!File.Exists(path)) throw new IOException("Incomplete co-op client. Extract the full ZIP. Missing " + file);
                // Git archives use LF. Compare equivalent Windows text
                // identically without changing any installed file.
                var contents=File.ReadAllText(path,new System.Text.UTF8Encoding(false,true)).Replace("\r\n","\n");
                if(contents.Length==0) throw new IOException("Empty runtime file: "+file);
                list.Append(file).Append(' ').Append(contents.Length).Append('\n').Append(contents);
                prior=file;
            }
            using(var sha=SHA256.Create())
                return BitConverter.ToString(sha.ComputeHash(System.Text.Encoding.UTF8.GetBytes(list.ToString()))).Replace("-","");
        }

        public static void CheckLoaderSpace(string folder) {
            foreach(string name in new[] {"dwmapi.dll","ue4ss"}) {
                string path=Path.Combine(folder,name);
                Direct(path);
                if(File.Exists(path) || Directory.Exists(path))
                    throw new IOException("Existing loader preserved. Check for another mod before hosting or joining. " + path);
            }
        }

        public static void Direct(string path) {
            for (string x = Path.GetFullPath(path); x != null; x = Path.GetDirectoryName(x)) {
                try {
                    if ((File.GetAttributes(x) & FileAttributes.ReparsePoint) != 0)
                        throw new IOException("Linked paths are unsupported. Check " + x);
                } catch (FileNotFoundException) { }
                  catch (DirectoryNotFoundException) { }
            }
        }

        public static string Check(string apps) {
            string manifest = Path.Combine(apps, "appmanifest_3156770.acf");
            Direct(manifest);
            string data = File.ReadAllText(manifest);
            foreach (string field in new [] {"appid 3156770","buildid " + Build,"StateFlags 4","installdir Witchfire"}) {
                string[] pair = field.Split(' ');
                if (!Regex.IsMatch(data, "(?im)^\\s*\"" + pair[0] + "\"\\s+\"" + pair[1] + "\"\\s*$"))
                    throw new IOException("Requires fully installed Steam build " + Build + ". Check " + pair[0]);
            }
            string exe = Path.Combine(apps, "common", "Witchfire", "Witchfire", "Binaries", "Win64", GameExe);
            Direct(exe);
            if (Hash(exe) != Expected) throw new IOException("Unsupported game executable. Do not launch co-op.");
            return exe;
        }

        // Copy without following directories out of a profile. Never overwrite a previous backup.
        public static void Snapshot(string source, string backup) {
            Direct(source);
            Direct(backup);
            if (!Directory.Exists(source)) return;
            if (Directory.Exists(backup) || Path.GetFullPath(backup).StartsWith(
                    Path.GetFullPath(source).TrimEnd('\\') + "\\", StringComparison.OrdinalIgnoreCase))
                throw new IOException("Backup destination is unsafe or already exists.");
            Directory.CreateDirectory(backup);
            foreach (string path in Directory.GetFileSystemEntries(source)) {
                Direct(path);
                string target = Path.Combine(backup, Path.GetFileName(path));
                if (Directory.Exists(path)) Snapshot(path, target);
                else {
                    File.Copy(path, target, false);
                    if (Hash(target) != Hash(path)) throw new IOException("Backup check failed.");
                }
            }
        }

        public static void VerifySnapshot(string source, string backup) {
            Direct(source);
            Direct(backup);
            if (!Directory.Exists(source) && !Directory.Exists(backup)) return;
            if (!Directory.Exists(source) || !Directory.Exists(backup) ||
                Directory.GetFileSystemEntries(source).Length != Directory.GetFileSystemEntries(backup).Length)
                throw new IOException("Profile contents changed. Inspect backup " + backup);
            foreach (string path in Directory.GetFileSystemEntries(source)) {
                string previous = Path.Combine(backup, Path.GetFileName(path));
                Direct(path); Direct(previous);
                if (Directory.Exists(path)) VerifySnapshot(path, previous);
                else if (!File.Exists(previous) || Hash(path) != Hash(previous))
                    throw new IOException("Profile file changed. Inspect backup " + previous);
            }
        }

        // Create the receipt before copying. A crash can leave a receipt without a DLL.
        public static void Stage(string payload, string expected, string target, string receipt) {
            Direct(payload); Direct(target); Direct(receipt);
            if (File.Exists(target) || Directory.Exists(target)) throw new IOException("Existing mod preserved. Check " + target);
            if (Hash(payload) != expected) throw new IOException("Mod checksum mismatch.");
            using (var s = new StreamWriter(new FileStream(receipt, FileMode.CreateNew, FileAccess.Write)))
                s.WriteLine(expected);
            try { File.Copy(payload, target, false); }
            catch { File.Delete(receipt); throw; }
            if (Hash(target) != expected) throw new IOException("Staging check failed. Inspect " + target);
        }

        public static void Cleanup(string target, string receipt) {
            Direct(receipt); Direct(target);
            if (!File.Exists(receipt)) return;
            string expected = File.ReadAllText(receipt).Trim();
            if (File.Exists(target)) {
                if (Hash(target) != expected) throw new IOException("Changed DLL preserved. Check " + target);
                File.Delete(target);
            }
            File.Delete(receipt);
        }
    }
}
