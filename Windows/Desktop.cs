using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.IO;
using System.Runtime.InteropServices;
using System.Windows.Forms;

namespace HandRiot {
    sealed class Command {
        public string type {get;set;}
        public string text {get;set;}
        public double x {get;set;}
        public double y {get;set;}
        public double w {get;set;}
        public double h {get;set;}
        public int delta {get;set;}
    }

    // Only known actions cross the local UI boundary. No arbitrary keys, paths or commands.
    sealed class Desktop : IDisposable {
        [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
        [DllImport("user32.dll")] static extern IntPtr GetShellWindow();
        [DllImport("user32.dll")] static extern bool ShowWindowAsync(IntPtr h, int cmd);
        [DllImport("user32.dll")] static extern short GetAsyncKeyState(int key);
        [DllImport("user32.dll")] static extern uint SendInput(uint count, Input[] data, int size);
        [DllImport("dwmapi.dll")] static extern int DwmFlush();
        [StructLayout(LayoutKind.Explicit, Size=40)] // INPUT, x64
        struct Input {
            [FieldOffset(0)] public uint kind;
            [FieldOffset(8)] public ushort vk;
            [FieldOffset(12)] public uint keyFlags;
            [FieldOffset(16)] public int wheel;
            [FieldOffset(20)] public uint mouseFlags;
        }
        static Input Mouse(uint flags,int delta=0)=>new Input{mouseFlags=flags,wheel=delta};
        static bool Send(params Input[] events)=>SendInput((uint)events.Length,events,40)==events.Length;
        static void Chord(params int[] keys) {
            var events=new Input[keys.Length*2];
            for(int i=0;i<keys.Length;i++){
                if(GetAsyncKeyState(keys[i])<0)return;
                events[i]=new Input{kind=1,vk=(ushort)keys[i]};
                events[events.Length-i-1]=new Input{kind=1,vk=(ushort)keys[i],keyFlags=2};
            }
            Send(events);
        }

        bool held;
        readonly Frame outline=new Frame();
        Rectangle selected;
        IntPtr minimiseTarget;
        readonly System.Diagnostics.Stopwatch minimiseTimer=new System.Diagnostics.Stopwatch();
        readonly Form host;
        InkWindow ink;
        bool inkMouse;
        public Desktop(Form window){ host=window; }
        static int Pixel(double v,int size)=>(int)Math.Round(Math.Min(1,Math.Max(0,v))*size);
        void Release(){ if(held)held=!Send(Mouse(4)); }
        void EndSelection(){
            Release(); selected=Rectangle.Empty; outline.Hide();
        }
        public void Reset(){
            EndSelection();inkMouse=false;minimiseTarget=IntPtr.Zero;
            ink?.Dispose();ink=null;
        }
        public void StartInk(){
            Reset();
            if(held)throw new InvalidOperationException("Mouse is still down");
            ink=new InkWindow(host);
            ink.Begin();
        }
        // Use the Windows known folder so moves and redirects are respected.
        [DllImport("shell32.dll",ExactSpelling=true)]
        static extern int SHGetKnownFolderPath(ref Guid folder,uint flags,IntPtr token,out IntPtr path);
        internal static string ScreenshotFolder(){
            var id=new Guid("b7bede81-df94-4682-a7d8-57a52620b86f");
            IntPtr path;
            int hr=SHGetKnownFolderPath(ref id,0x4000,IntPtr.Zero,out path); // KF_FLAG_DONT_VERIFY
            string folder=null;
            try {
                if(hr==0&&path!=IntPtr.Zero)folder=Marshal.PtrToStringUni(path);
            } finally {Marshal.FreeCoTaskMem(path);}
            if(string.IsNullOrWhiteSpace(folder)){
                var pictures=Environment.GetFolderPath(Environment.SpecialFolder.MyPictures);
                if(string.IsNullOrWhiteSpace(pictures))throw new IOException("No Pictures folder");
                folder=Path.Combine(pictures,"Screenshots");
            }
            return Directory.CreateDirectory(folder).FullName;
        }
        void Preview(Command c, Rectangle s){
            int l=s.Left+Pixel(c.x,s.Width), t=s.Top+Pixel(c.y,s.Height);
            selected=Rectangle.FromLTRB(l,t,s.Left+Pixel(c.x+c.w,s.Width),s.Top+Pixel(c.y+c.h,s.Height));
            outline.Bounds=selected.Width<8&&selected.Height<8 ? new Rectangle(l-10,t-10,20,20) :
                new Rectangle(l,t,Math.Max(8,selected.Width),Math.Max(8,selected.Height));
            outline.Show();
        }
        string Capture(Rectangle s) {
            var r=Rectangle.Intersect(s,selected);
            EndSelection();
            if(r.Width<32||r.Height<32)return "Selection too small";
            var folder=ScreenshotFolder();
            string name=Path.Combine(folder,"Screenshot "+DateTime.Now.ToString("yyyy-MM-dd HH.mm.ss")+" Fingermouse "+Guid.NewGuid().ToString("N").Substring(0,8)+".png");
            double old=host.Opacity;
            try {
                ink?.Hide();
                host.Opacity=0;
                DwmFlush();
                using(var picture=new Bitmap(r.Width,r.Height,PixelFormat.Format24bppRgb)){
                    using(var g=Graphics.FromImage(picture))g.CopyFromScreen(r.Location,Point.Empty,r.Size);
                    using(var output=new FileStream(name,FileMode.CreateNew,FileAccess.Write,FileShare.None))picture.Save(output,ImageFormat.Png);
                }
            } finally {host.Opacity=old;ink?.Show();}
            return "Saved · "+new DirectoryInfo(folder).Name;
        }
        public string Act(Command c) {
            // Native guard as well as gesture arbitration. Only Mouse can
            // depress the primary button, even if a stale tap arrives.
            if(ink!=null){
                if(c.type=="inkMode"){Release();inkMouse=c.text=="mouse";return null;}
                if(c.type.StartsWith("ink")){ink.Accept(c);return null;}
                if(!inkMouse&&(c.type=="click"||c.type=="down"))return null;
            }
            var s=Screen.PrimaryScreen.Bounds;
            var front=GetForegroundWindow();
            switch(c.type){
                case "move": case "down": case "click":
                    Cursor.Position=new Point(s.Left+Pixel(c.x,s.Width-1),s.Top+Pixel(c.y,s.Height-1));
                    if(!held&&GetAsyncKeyState(1)>=0){
                        if(c.type=="down")held=Send(Mouse(2));
                        if(c.type=="click")Send(Mouse(2),Mouse(4));
                    }
                    break;
                case "up": Release(); break;
                case "right": Release(); Send(Mouse(8),Mouse(16)); break;
                case "wheel": Send(Mouse(0x800,Math.Max(-720,Math.Min(720,c.delta)))); break;
                case "minimiseBegin":
                    minimiseTarget=front;
                    minimiseTimer.Restart();
                    break;
                case "minimise":
                    var original=minimiseTarget;
                    minimiseTarget=IntPtr.Zero;
                    if(front==original&&front!=IntPtr.Zero&&front!=host.Handle&&front!=GetShellWindow()&&
                        minimiseTimer.ElapsedMilliseconds<900)ShowWindowAsync(front,6);
                    break;
                case "next": Chord(0x11,0x5B,0x27);break;
                case "previous": Chord(0x11,0x5B,0x25);break;
                case "in": Chord(0x11,0xBB);break;
                case "out": Chord(0x11,0xBD);break;
                case "voice": Chord(0x11,0x12,0x53);break;
                case "frame": Preview(c,s);break;
                case "cancel": EndSelection();break;
                case "capture": return Capture(s);
            }
            return null;
        }
        public void Dispose(){Reset();outline.Dispose();}
    }

    sealed class Frame: Form {
        public Frame(){
            FormBorderStyle=FormBorderStyle.None; ShowInTaskbar=false;
            TopMost=true; StartPosition=FormStartPosition.Manual; DoubleBuffered=true;
            BackColor=TransparencyKey=Color.Fuchsia;
            SetStyle(ControlStyles.ResizeRedraw,true);
        }
        protected override bool ShowWithoutActivation=>true;
        protected override CreateParams CreateParams {
            get{var p=base.CreateParams;p.ExStyle|=0x08000020;return p;}
        }
        protected override void OnPaint(PaintEventArgs e){
            using(var pen=new Pen(Color.FromArgb(214,255,72),3))
                e.Graphics.DrawRectangle(pen,2,2,Width-5,Height-5);
        }
    }
}
