using System;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Net.Http;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading.Tasks;
using System.Windows.Forms;

namespace HandRiot {
    // The signature authenticates the platform, version, length, chunk count and exact file hash.
    // The feed cannot supply a URL, command, destination or installer arguments.
    sealed class Release {
        const string Key="68Slau0ibzs0fEpS8rTSwVnWtoaHMmABlDpSK+EXFDommCMVXO8LNtSMXx4fS0obMWix1CCyRT9UPjjn8sClRw==";
        public Version Version;
        public string Hash;
        public int Bytes, Parts;
        public static string Digest(Stream stream){
            using(var sha=SHA256.Create())return BitConverter.ToString(sha.ComputeHash(stream)).Replace("-","").ToLowerInvariant();
        }
        public static string Digest(string path){using(var f=File.OpenRead(path))return Digest(f);}
        public static Release Read(string record){
            if(record.Length>512)throw new InvalidDataException();
            var fields=record.Split('|');
            if(fields.Length!=7||fields[0]!="Fingermouse/1"||fields[1]!="win"||
               !Regex.IsMatch(fields[2],@"\A[0-9]{1,5}(\.[0-9]{1,5}){2}\z")||
               !Regex.IsMatch(fields[5],@"\A[0-9a-f]{64}\z"))throw new InvalidDataException();
            byte[] publicBlob=new byte[]{69,67,83,49,32,0,0,0}.Concat(Convert.FromBase64String(Key)).ToArray();
            byte[] data=Encoding.ASCII.GetBytes(string.Join("|",fields.Take(6)));
            using(var k=CngKey.Import(publicBlob,CngKeyBlobFormat.EccPublicBlob))
            using(var verifier=new ECDsaCng(k){HashAlgorithm=CngAlgorithm.Sha256})
                if(!verifier.VerifyData(data,Convert.FromBase64String(fields[6])))throw new CryptographicException();
            var release=new Release{Version=new Version(fields[2]),Bytes=int.Parse(fields[3]),Parts=int.Parse(fields[4]),Hash=fields[5]};
            if(release.Bytes<1||release.Bytes>96000000||release.Parts<1||release.Parts>100)throw new InvalidDataException();
            return release;
        }
        public bool Matches(Stream stream)=>stream.Length==Bytes&&Digest(stream)==Hash;
        public static void Test(){
            const string sample="Fingermouse/1|win|2.9.0|4|1|9f86d081884c7d659a2feaa0c55ad015a3bf4f1b2b0b822cd15d6c15b0f00a08|8n08fZ4p0RL4V2OC1gJB6eZAbQGaisOQGx3SCOWOVRvjfIskrj5Tdr9FjA9Jg8UrvjvGsKNhiV+7j4GAW7j3lg==";
            var release=Read(sample);
            if(!release.Matches(new MemoryStream(Encoding.ASCII.GetBytes("test")))||
                release.Matches(new MemoryStream(Encoding.ASCII.GetBytes("tEst")))||
                release.Version<=new Version("2.8.3")||release.Version>new Version("2.9.0"))throw new Exception("Payload integrity");
            foreach(string bad in new[]{sample.Replace("2.9.0","3.0.0"),sample.Replace("|win|","|mac|"),sample+"|x"}){
                try { Read(bad); } catch { continue; }
                throw new Exception("Invalid signature accepted");
            }
        }
    }

    sealed class Updates {
        const string Endpoint="https://fingermouse.app/api/account?updates=win";
        static readonly Version Current=new Version(typeof(Program).Assembly.GetName().Version.ToString(3));
        static readonly string Folder=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"HandRiot","Updates");
        static readonly string Disabled=Path.Combine(Folder,"manual");
        [DllImport("kernel32.dll")] static extern int GetCurrentPackageFullName(ref int size,IntPtr name);
        // Packaged copies are maintained by the Store. Development copies never self-install.
        public static bool CanInstall {
            get { int size=0;return GetCurrentPackageFullName(ref size,IntPtr.Zero)==15700 &&
                File.Exists(Path.Combine(Application.StartupPath,"unins000.exe")); }
        }
        public bool Automatic=>!File.Exists(Disabled);
        readonly Timer timer=new Timer{Interval=12000};
        bool checking,exiting,interactive;
        int generation;
        string staged;
        Release next;
        public void Start(){
            if(!CanInstall)return;
            try {
                Directory.CreateDirectory(Folder);
                foreach(var path in Directory.EnumerateFiles(Folder,"fm-*.exe"))
                    if(File.GetLastWriteTimeUtc(path)<DateTime.UtcNow.AddDays(-2))File.Delete(path);
            }catch(IOException){}catch(UnauthorizedAccessException){}
            timer.Tick+=(s,e)=>{timer.Interval=24*60*60*1000;if(Automatic)Check(false);};
            timer.Start();
        }
        public void SetAutomatic(bool enable){
            try {
                Directory.CreateDirectory(Folder);
                if(enable){File.Delete(Disabled);Check(false);}
                else {File.WriteAllText(Disabled,"");generation++;Discard();}
            } catch {MessageBox.Show("Couldn’t save your update preference.","Fingermouse");}
        }
        static void Remove(string file){try{if(file!=null)File.Delete(file);}catch{}}
        void Discard(){Remove(staged);staged=null;next=null;}
        async Task<string> Download(HttpClient http,Release release){
            Directory.CreateDirectory(Folder);
            string file=Path.Combine(Folder,"fm-"+Guid.NewGuid().ToString("N")+".exe");
            try{
                http.DefaultRequestHeaders.Add("X-Fingermouse-Build",Release.Digest(Application.ExecutablePath));
                using(var stream=new FileStream(file,FileMode.CreateNew,FileAccess.ReadWrite,FileShare.None)){
                    for(int i=0;i<release.Parts;i++){
                        byte[] bytes=await http.GetByteArrayAsync(Endpoint+"&digest="+release.Hash+"&chunk="+i).ConfigureAwait(false);
                        if(bytes.Length==0||stream.Length+bytes.Length>release.Bytes)throw new InvalidDataException();
                        stream.Write(bytes,0,bytes.Length);
                    }
                    stream.Position=0;
                    if(!release.Matches(stream))throw new CryptographicException();
                }
                return file;
            }catch{Remove(file);throw;}
        }
        public async void Check(bool manual){
            if(exiting)return;
            if(checking){interactive|=manual;return;}
            if(staged!=null){if(manual)Ready();return;}
            checking=true;interactive=manual;
            int ticket=generation;
            string status;
            try{
                using(var http=new HttpClient(new HttpClientHandler{AllowAutoRedirect=false,UseCookies=false})){
                    http.Timeout=TimeSpan.FromSeconds(45);
                    http.MaxResponseContentBufferSize=4000000;
                    var release=Release.Read(await http.GetStringAsync(Endpoint));
                    if(release.Version>Current){
                        var path=await Download(http,release);
                        if(exiting||ticket!=generation){Remove(path);return;}
                        staged=path;next=release;
                        if(interactive)Ready();
                        return;
                    }
                    status="You’re up to date. Fingermouse "+Current;
                }
            }catch{status="Couldn't verify an update. Your copy is unchanged. Try again later.";}
            finally{checking=false;}
            if(!exiting&&interactive&&ticket==generation)MessageBox.Show(status,"Fingermouse");
        }
        void Ready(){MessageBox.Show("Fingermouse "+next.Version+" is ready. It will install when you quit.","Fingermouse");}
        public void Stop(){exiting=true;timer.Dispose();}
        public void InstallOnExit(){
            if(staged==null||next==null||!CanInstall||next.Version<=Current)return;
            try {
                // Keep write/delete sharing off across the final verification and process creation.
                using(var file=File.Open(staged,FileMode.Open,FileAccess.Read,FileShare.Read)){
                    if(!next.Matches(file))throw new CryptographicException();
                    string dir=Application.StartupPath;
                    Process.Start(new ProcessStartInfo(staged,
                        "/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /NOCLOSEAPPLICATIONS /DIR=\""+dir+"\""){
                        UseShellExecute=false,WorkingDirectory=Path.GetDirectoryName(staged)
                    });
                }
            } catch { Discard(); } // Retry on next launch, never ask for elevation.
        }
    }
}
