using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
using System.Windows.Forms;

namespace HandRiot {
    // A premultiplied, per-pixel-alpha surface. No camera or screen pixels
    // are read here. Its only inputs are the pen points and the palette.
    sealed class InkWindow : Form {
        [StructLayout(LayoutKind.Sequential, Pack=1)]
        struct Blend { public byte op, flags, opacity, format; }
        [StructLayout(LayoutKind.Sequential)]
        struct Header {
            public uint size; public int width,height; public ushort planes,bits;
            public uint compression,bytes; public int xppm,yppm; public uint colors,important;
        }
        [DllImport("user32.dll",SetLastError=true)]
        static extern bool UpdateLayeredWindow(IntPtr win,IntPtr screen,ref Point pos,ref Size size,IntPtr dc,ref Point origin,uint key,ref Blend blend,uint flags);
        [DllImport("gdi32.dll")] static extern IntPtr CreateCompatibleDC(IntPtr device);
        [DllImport("gdi32.dll")] static extern IntPtr CreateDIBSection(IntPtr dc,ref Header info,uint usage,out IntPtr pixels,IntPtr section,uint offset);
        [DllImport("gdi32.dll")] static extern IntPtr SelectObject(IntPtr dc,IntPtr obj);
        [DllImport("gdi32.dll")] static extern bool DeleteObject(IntPtr obj);
        [DllImport("gdi32.dll")] static extern bool DeleteDC(IntPtr dc);

        sealed class Stroke {
            public Color color; public float width;
            public List<PointF> points=new List<PointF>();
            public bool arrow; public RectangleF circle; public long end;
            public string tool;
            public void Adjust(Command c,float scale){
                if(tool=="arrow"){
                    arrow=true;
                    if(points.Count==1)points.Add(points[0]);
                    points[0]=new PointF((float)c.w*scale,(float)c.h*scale);
                }else{
                    float r=(float)c.w*scale;var p=points[0];
                    circle=new RectangleF(p.X-r,p.Y-r,r*2,r*2);
                }
            }
            public void Paint(Graphics g,float alpha) {
                if(alpha<=0||points.Count==0)return;
                using(var path=new GraphicsPath()){
                    var a=points[0]; var b=points[points.Count-1];
                    bool dot=points.Count==1&&circle.IsEmpty;
                    if(tool=="square")path.AddRectangle(circle);
                    else if(!circle.IsEmpty)path.AddEllipse(circle);
                    else if(arrow&&!dot){
                        float x=b.X-a.X,y=b.Y-a.Y, d=(float)Math.Sqrt(x*x+y*y);
                        float scale=Math.Min(.39f,Math.Max(21,width*3.1f)/Math.Max(1,d));
                        x*=scale;y*=scale;
                        path.AddLine(a,b);path.StartFigure();
                        path.AddLines(new[]{new PointF(b.X-x-y*.62f,b.Y-y+x*.62f),b,
                                           new PointF(b.X-x+y*.62f,b.Y-y-x*.62f)});
                    }else if(points.Count>2)path.AddCurve(points.ToArray(),.32f);
                    else if(!dot)path.AddLine(a,b);
                    void Layer(Color tint,float w,int opacity){
                        var c=Color.FromArgb((int)(opacity*alpha),tint);
                        if(dot){using(var brush=new SolidBrush(c))g.FillEllipse(brush,a.X-w/2,a.Y-w/2,w,w);}
                        else using(var pen=new Pen(c,w){StartCap=LineCap.Round,EndCap=LineCap.Round,LineJoin=LineJoin.Round})
                            g.DrawPath(pen,path);
                    }
                    Layer(color,width*2.15f+3,25);Layer(color,width*1.55f+2,43);
                    Layer(Color.Black,width+2,87);Layer(color,width,255);
                    if(width>=5&&!arrow&&circle.IsEmpty)using(var grain=new SolidBrush(Color.FromArgb((int)(87*alpha),color))){
                        int n=0;
                        foreach(var q in points)for(int k=0;k<3;k++,n++){
                            double angle=n*2.39996, r=(.65+.55*Math.Abs(Math.Sin(n*53.7)))*width;
                            float d=.7f+.055f*width;
                            g.FillEllipse(grain,q.X+(float)(Math.Cos(angle)*r),q.Y+(float)(Math.Sin(angle)*r),d,d);
                        }
                    }
                }
            }
        }
        readonly Color[] palette={Color.FromArgb(206,255,57),Color.FromArgb(255,67,136),Color.FromArgb(43,234,255),Color.White};
        readonly Form hud;
        readonly List<Stroke> strokes=new List<Stroke>();
        readonly List<Stroke> erased=new List<Stroke>();
        readonly Stopwatch clock=Stopwatch.StartNew();
        readonly Timer timer=new Timer{Interval=40};
        Stroke current;
        PointF? tip;
        Color color;
        float width=8,scale;
        bool fade,dirty=true;
        Bitmap bitmap,paper;
        IntPtr dc,buffer,previous;
        Rectangle screen;
        public InkWindow(Form host) {
            hud=host; color=palette[0];
            FormBorderStyle=FormBorderStyle.None;ShowInTaskbar=false;TopMost=true;
            StartPosition=FormStartPosition.Manual;
            timer.Tick+=(s,e)=>{
                if(fade&&strokes.Count>0&&clock.ElapsedMilliseconds-strokes[0].end>=4200)Render();
            };
        }
        protected override bool ShowWithoutActivation=>true;
        protected override CreateParams CreateParams {
            get{var p=base.CreateParams;p.ExStyle|=0x08080020;return p;}
        }
        public void Begin() {
            screen=Screen.PrimaryScreen.Bounds;Bounds=screen;scale=hud.DeviceDpi/96f;
            dc=CreateCompatibleDC(IntPtr.Zero);
            var header=new Header{size=40,width=screen.Width,height=-screen.Height,planes=1,bits=32};
            buffer=CreateDIBSection(dc,ref header,0,out var pixels,IntPtr.Zero,0);
            if(buffer==IntPtr.Zero||dc==IntPtr.Zero)throw new InvalidOperationException("Cannot allocate ink surface");
            previous=SelectObject(dc,buffer);
            bitmap=new Bitmap(screen.Width,screen.Height,screen.Width*4,PixelFormat.Format32bppPArgb,pixels);
            paper=new Bitmap(screen.Width,screen.Height,PixelFormat.Format32bppPArgb);
            Render();Show(hud);timer.Start();
        }
        void Finish(bool keep){
            if(current!=null&&(keep||(current.tool==null&&current.points.Count>1))){
                erased.Clear();current.end=clock.ElapsedMilliseconds;strokes.Add(current);dirty=true;
                if(strokes.Count>100)strokes.RemoveAt(0);
            }
            current=null;
        }
        static float Bound(double x,int max)=>(float)Math.Max(0,Math.Min(max,x));
        public void Accept(Command c) {
            var p=new PointF(Bound(c.x*scale,screen.Width),Bound(c.y*scale,screen.Height));
            switch(c.type){
                case "inkStyle":
                    width=Bound(c.w,32);if(width<2)width=2;
                    color=palette[Math.Max(0,Math.Min(3,c.delta))];
                    fade=c.text=="fade";dirty=true;break;
                case "inkHover":tip=p;break;
                case "inkBegin":
                    tip=p;current=new Stroke{color=color,width=width*scale};current.points.Add(p);
                    if(c.text=="arrow"||c.text=="circle"||c.text=="square"){
                        current.tool=c.text;current.Adjust(c,scale);
                    }
                    break;
                case "inkMove":
                    if(current==null)return;
                    tip=p;
                    if(current.tool!=null){current.Adjust(c,scale);break;}
                    current.arrow=c.text=="arrow";
                    var last=current.points[current.points.Count-1];
                    if(Math.Pow(last.X-p.X,2)+Math.Pow(last.Y-p.Y,2)>=1.21*scale*scale){
                        if(current.points.Count>=4096)for(int i=current.points.Count-1;i>=1;i-=2)current.points.RemoveAt(i);
                        current.points.Add(p);
                    }
                    break;
                case "inkEnd":
                    if(current!=null&&c.text=="circle"){
                        float r=Bound(c.w*scale,screen.Height);
                        current.circle=new RectangleF(p.X-r,p.Y-r,r*2,r*2);
                    }
                    Finish(true);break;
                case "inkLost":Finish(false);tip=null;break;
                case "inkUndo":
                    if(strokes.Count>0)strokes.RemoveAt(strokes.Count-1);
                    else if(erased.Count>0){
                        foreach(var stroke in erased)stroke.end=clock.ElapsedMilliseconds;
                        strokes.AddRange(erased);erased.Clear();
                    }
                    dirty=true;break;
                case "inkClear":
                    if(strokes.Count>0){
                        erased.Clear();erased.AddRange(strokes);strokes.Clear();
                    }
                    current=null;dirty=true;break;
                default:return;
            }
            Render();
        }
        void Render(){
            long now=clock.ElapsedMilliseconds;
            if(fade&&strokes.RemoveAll(s=>now-s.end>=5000)>0)dirty=true;
            if(dirty||fade&&strokes.Count>0&&now-strokes[0].end>=4200){
                using(var layer=Graphics.FromImage(paper)){
                    layer.Clear(Color.Transparent);layer.SmoothingMode=SmoothingMode.AntiAlias;
                    foreach(var s in strokes)s.Paint(layer,fade?Math.Min(1,(5000-(now-s.end))/800f):1);
                }
                dirty=false;
            }
            var controls=hud.Bounds;controls.Offset(-screen.X,-screen.Y);
            using(var g=Graphics.FromImage(bitmap)){
                g.CompositingMode=CompositingMode.SourceCopy;
                g.DrawImageUnscaled(paper,0,0);
                g.FillRectangle(Brushes.Transparent,controls);
                g.CompositingMode=CompositingMode.SourceOver;g.SmoothingMode=SmoothingMode.AntiAlias;
                g.ExcludeClip(controls);current?.Paint(g,1);g.ResetClip();
                if(tip.HasValue){
                    var p=tip.Value;float d=(controls.Contains(Point.Round(p))?10:width)*scale;
                    var r=new RectangleF(p.X-d/2,p.Y-d/2,d,d);
                    using(var brush=new SolidBrush(Color.FromArgb(205,color)))g.FillEllipse(brush,r);
                    r.Inflate(3*scale,3*scale);
                    using(var pen=new Pen(Color.Black,3.7f*scale))g.DrawEllipse(pen,r);
                    using(var pen=new Pen(Color.White,1.4f*scale))g.DrawEllipse(pen,r);
                }
            }
            var pos=screen.Location;var size=screen.Size;var origin=Point.Empty;
            var blend=new Blend{opacity=255,format=1};
            if(!UpdateLayeredWindow(Handle,IntPtr.Zero,ref pos,ref size,dc,ref origin,0,ref blend,2))
                throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
        }
        protected override void Dispose(bool disposing){
            if(disposing){
                timer.Dispose();bitmap?.Dispose();paper?.Dispose();
                if(previous!=IntPtr.Zero)SelectObject(dc,previous);
                if(buffer!=IntPtr.Zero)DeleteObject(buffer);
                if(dc!=IntPtr.Zero)DeleteDC(dc);
                previous=buffer=dc=IntPtr.Zero;
            }
            base.Dispose(disposing);
        }
    }
}
