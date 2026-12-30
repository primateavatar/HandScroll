using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Runtime.InteropServices;
using System.Web.Script.Serialization;
using System.Windows.Forms;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;

namespace HandRiot {
    sealed class Program: Form {
        [DllImport("user32.dll")] static extern bool RegisterHotKey(IntPtr h,int id,uint modifiers,uint key);
        [DllImport("user32.dll")] static extern bool UnregisterHotKey(IntPtr h,int id);
        const string OriginUrl="https://app.handriot.example/";
        readonly WebView2 view=new WebView2 {Dock=DockStyle.Fill};
        readonly JavaScriptSerializer json=new JavaScriptSerializer{ MaxJsonLength=4096 };
        readonly Timer guard=new Timer{ Interval=160 };
        readonly Stopwatch pulse=new Stopwatch();
        readonly Desktop desktop;
        readonly NotifyIcon tray;
        readonly bool smoke;
        readonly Updates updates=new Updates();
        bool active,allowCamera,shortcut,closing;
        string url=>OriginUrl+"index.html"+(smoke?"?smoke":"");
        static string TestFile(string suffix)=>Path.Combine(Path.GetTempPath(),"Fingermouse-check"+suffix);
        [STAThread] static int Main(string[] args) {
            bool test=args.Length==1&&args[0]=="--smoke";
            Application.EnableVisualStyles(); Application.SetCompatibleTextRenderingDefault(false);
            Updates pending=null;
            using(var gate=new System.Threading.Mutex(true,"Local\\HandRiot"+(test?"Test":""),out var first)){
                if(!first){if(!test)MessageBox.Show("Fingermouse is running. Open the hand in the system tray.");return 1;}
                using(var form=new Program(test)){
                    Application.Run(form);
                    if(!test)pending=form.updates;
                }
            }
            pending?.InstallOnExit();
            return Environment.ExitCode;
        }
        Program(bool test){
            smoke=test;
            desktop=new Desktop(this);
            Text="Fingermouse"; MaximizeBox=false; MinimizeBox=false;
            BackColor=Color.FromArgb(16,17,15); Icon=Icon.ExtractAssociatedIcon(Application.ExecutablePath);
            StartPosition=FormStartPosition.Manual;
            Controls.Add(view);
            var menu=new ContextMenuStrip();
            menu.Items.Add("Settings",null,(s,e)=>Settings());
            menu.Items.Add("Pause / resume",null,(s,e)=>Toggle());
            menu.Items.Add(new ToolStripSeparator());
            menu.Items.Add("Open Screenshots Folder",null,(s,e)=>{
                try {Process.Start(new ProcessStartInfo(Desktop.ScreenshotFolder()){UseShellExecute=true});}
                catch {MessageBox.Show("Couldn’t open your Windows screenshots folder.","Fingermouse");}
            });
            menu.Items.Add("Send feedback…",null,(s,e)=>Support(false));
            menu.Items.Add("Check for updates…",null,(s,e)=>Support(true));
            if(!test&&Updates.CanInstall){
                var auto=new ToolStripMenuItem("Automatic updates"){Checked=updates.Automatic};
                auto.Click+=(s,e)=>{updates.SetAutomatic(!auto.Checked);auto.Checked=updates.Automatic;};
                menu.Items.Add(auto);
            }
            menu.Items.Add(new ToolStripSeparator());
            menu.Items.Add("Quit Fingermouse",null,(s,e)=>Close());
            tray=new NotifyIcon{Text=Text,Icon=Icon,ContextMenuStrip=menu,Visible=!test};
            tray.DoubleClick+=(s,e)=>Settings();
            guard.Tick+=(s,e)=>{
                if(active&&pulse.ElapsedMilliseconds>950){Disarm();Tell("paused");}
            };
            Shown+=(s,e)=>{Init();if(!test)updates.Start();};
            Resize+=(s,e)=>{if(WindowState==FormWindowState.Minimized){Disarm();Tell("stop");}};
            LayoutApp(false);
        }
        static string SupportURL(bool updates) {
            string version=typeof(Program).Assembly.GetName().Version.ToString(3);
            return "https://fingermouse.app/support.html#"+(updates?"updates":"feedback")+"/win/"+version;
        }
        void Support(bool updates) {
            if(smoke)return;
            if(updates&&Updates.CanInstall){this.updates.Check(true);return;}
            try {Process.Start(new ProcessStartInfo(SupportURL(updates)){UseShellExecute=true});}
            catch {MessageBox.Show("Open "+SupportURL(updates)+" in your browser.","Fingermouse");}
        }
        void LayoutApp(bool hud,bool draw=false){
            var a=Screen.PrimaryScreen.WorkingArea;
            float scale=DeviceDpi/96f;
            FormBorderStyle=hud?FormBorderStyle.None:FormBorderStyle.FixedSingle;
            TopMost=hud;
            ClientSize=new Size(Math.Min((int)((draw?300:hud?234:780)*scale),a.Width-12),
                Math.Min((int)((draw?194:hud?136:590)*scale),a.Height-52));
            Location=hud?new Point(a.Right-Width-14,a.Bottom-Height-14):
                new Point(a.Left+(a.Width-Width)/2,a.Top+(a.Height-Height)/2);
        }
        void Error(string reason){
            Disarm();
            if(smoke){Environment.ExitCode=1;File.WriteAllText(TestFile(".txt"),reason);}
            else MessageBox.Show("Fingermouse couldn’t start. Check Microsoft Edge WebView2 Runtime and reopen the app. Report a problem at fingermouse.vercel.app/support.html.\n\n"+reason,"Fingermouse");
            Close();
        }
        async void Init(){
            try {
                view.AllowExternalDrop=false;
                var data=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),smoke?"HandRiot-Test":"HandRiot","Profile");
                var env=await CoreWebView2Environment.CreateAsync(null,data);
                await view.EnsureCoreWebView2Async(env);
                var web=view.CoreWebView2;
                web.Settings.AreDevToolsEnabled=false;web.Settings.AreDefaultContextMenusEnabled=false;
                web.Settings.AreBrowserAcceleratorKeysEnabled=false;web.Settings.IsZoomControlEnabled=false;
                web.Settings.AreHostObjectsAllowed=false;web.Settings.IsStatusBarEnabled=false;
                web.SetVirtualHostNameToFolderMapping("app.handriot.example",Path.Combine(AppContext.BaseDirectory,"app"),CoreWebView2HostResourceAccessKind.DenyCors);
                web.NavigationStarting+=(s,e)=>{e.Cancel=e.Uri!=url;Disarm();allowCamera=false;};
                web.Settings.IsPasswordAutosaveEnabled=false;
                web.Settings.IsGeneralAutofillEnabled=false;
                web.FrameNavigationStarting+=(s,e)=>e.Cancel=true;
                web.AddWebResourceRequestedFilter("*",CoreWebView2WebResourceContext.All);
                web.WebResourceRequested+=(s,e)=>{
                    if(Uri.TryCreate(e.Request.Uri,UriKind.Absolute,out var uri)&&
                       (uri.Scheme=="https"||uri.Scheme=="http")&&uri.GetLeftPart(UriPartial.Authority)+"/"!=OriginUrl)
                        e.Response=env.CreateWebResourceResponse(null,403,"Forbidden","");
                };
                web.NewWindowRequested+=(s,e)=>e.Handled=true;
                web.DownloadStarting+=(s,e)=>e.Cancel=true;
                web.PermissionRequested+=(s,e)=>{
                    bool ok=!smoke&&allowCamera&&(e.Uri==url||e.Uri==OriginUrl||e.Uri==OriginUrl.TrimEnd('/'))&&e.PermissionKind==CoreWebView2PermissionKind.Camera;
                    e.SavesInProfile=false;
                    e.State=ok?CoreWebView2PermissionState.Allow:CoreWebView2PermissionState.Deny;
                };
                web.ProcessFailed+=(s,e)=>{if(!closing)Error("The local tracker stopped. "+e.ProcessFailedKind);};
                web.WebMessageReceived+=Receive;
                web.NavigationCompleted+=(s,e)=>{if(!e.IsSuccess&&!closing)Error("Local interface unavailable. "+e.WebErrorStatus);};
                if(!smoke){shortcut=RegisterHotKey(Handle,1,0x4003,0x50);guard.Start();}
                // Render the genuine setup UI at 2x for the desktop Store listing.
                if(smoke){
                    // A hosted runner can have a 1024x768 desktop. Keep the form in
                    // bounds and render the full child surface at the target DPI.
                    view.Dock=DockStyle.None;
                    view.Size=new Size(1560,1180);
                    view.ZoomFactor=192.0/DeviceDpi;
                }
                web.Navigate(url);
            }catch(Exception e){Error(e.Message);}
        }
        void Tell(string type,string message=""){
            if(closing||view.CoreWebView2==null)return;
            var r=Screen.PrimaryScreen.Bounds;
            double scale=DeviceDpi/96.0;
            var display=new {width=r.Width/scale,height=r.Height/scale,left=(Left-r.X)/scale,top=(Top-r.Y)/scale};
            view.CoreWebView2.PostWebMessageAsJson(json.Serialize(new {type,message,aspect=(double)r.Width/r.Height,shortcut,display}));
        }
        bool drawing;
        void Disarm(){
            active=false;pulse.Reset();desktop.Reset();
            if(drawing&&!closing){drawing=false;LayoutApp(true);}
        }
        void DrawMode(bool enabled){
            desktop.Reset();drawing=enabled;
            LayoutApp(true,enabled);
            if(enabled)desktop.StartInk();
            Tell(enabled?"inkReady":"inkStopped");
        }
        void Toggle(){
            if(active){Disarm();Tell("paused");}
            else Tell("resume");
        }
        void Settings(){
            Disarm();allowCamera=false;
            WindowState=FormWindowState.Normal;LayoutApp(false);Activate();Tell("stop");
        }
        protected override void WndProc(ref Message m){
            if(m.Msg==0x0312&&m.WParam.ToInt32()==1){Toggle();return;}
            base.WndProc(ref m);
        }
        async void Receive(object s,CoreWebView2WebMessageReceivedEventArgs e){
            if(closing||e.Source!=url)return;
            try {
                var c=json.Deserialize<Command>(e.WebMessageAsJson);
                if(c==null)return;
                if(smoke){
                    if(c.type=="failure"){Error(c.text);return;}
                    if(c.type=="check-setup"){
                        using(var file=File.Create(TestFile(".png")))
                            await view.CoreWebView2.CapturePreviewAsync(CoreWebView2CapturePreviewImageFormat.Png,file);
                        view.ZoomFactor=1;
                        view.Dock=DockStyle.Fill;
                        Tell("check-calibration");
                    }
                    if(c.type=="start"){LayoutApp(true);Tell("started");}
                    if(c.type=="inkStart")DrawMode(true);
                    if(c.type=="inkDone")DrawMode(false);
                    if(drawing&&c.type.StartsWith("ink")&&c.type!="inkStart")desktop.Act(c);
                    if(c.type=="passed"){
                        Release.Test();
                        if(!Updates.CanInstall)throw new InvalidOperationException("Installer detection");
                        if(!SupportURL(false).Contains("#feedback/win/")||!SupportURL(true).Contains("#updates/win/"))throw new InvalidOperationException("Support routes");
                        File.WriteAllText(TestFile(".txt"),"PASS - installed UI, offline model, video inference, four-corner calibration, HUD and pause");
                        Close();
                    }
                    return;
                }
                switch(c.type){
                    case "ready": Tell("config");return;
                    case "feedback": Support(false);return;
                    case "updates": Support(true);return;
                    case "settings": Settings();return;
                    case "allow": allowCamera=true;Tell("allowed");return;
                    case "stop": Disarm();allowCamera=false;LayoutApp(false);return;
                    case "start":
                        if(allowCamera){Disarm();LayoutApp(true);pulse.Restart();active=true;Tell("started");}
                        return;
                    case "inkStart": if(active&&!drawing)DrawMode(true);return;
                    case "inkDone": if(active&&drawing)DrawMode(false);return;
                    case "pause": Disarm();return;
                    case "heartbeat": if(active)pulse.Restart();return;
                    case "quit": Close();return;
                    case "failure": Settings();return;
                }
                if(active&&pulse.ElapsedMilliseconds<900){
                    string result=desktop.Act(c);
                    if(result!=null)Tell("notice",result);
                }
            }catch(Exception ex){
                if(smoke)Error(ex.ToString());
                else {Disarm();Tell("paused","Action failed. Check permissions.");}
            }
        }
        protected override void OnFormClosing(FormClosingEventArgs e){
            closing=true; updates.Stop();guard.Dispose();tray.Dispose();
            if(shortcut)UnregisterHotKey(Handle,1);
            desktop.Dispose();view.Dispose();
            base.OnFormClosing(e);
        }
    }
}
