// Ink uses display points (DIPs) so circles stay round on wide displays.
// Desktop actions are routed separately by the gesture controller.
const distance=(p,q)=>Math.hypot(q.x-p.x,q.y-p.y)
const clamp=(v,hi)=>Math.max(0,Math.min(hi,v))
export const thickness=f=>2+Math.round(clamp(f,1)*30)
export class InkLine {
  constructor(p,t,width){
    this.points=[p];this.stationary=p;this.since=t;this.width=width
    this.length=0;this.arrow=false
  }
  add(p,t){
    if(distance(p,this.stationary)>Math.max(9,this.width*.6)){
      this.since=t;this.stationary=p;this.arrow=false
    }
    const pts=this.points,step=distance(p,pts.at(-1))
    if(step>=1.1){
      this.length+=step
      if(pts.length>=4096)this.points=pts.filter((v,i)=>i%2===0)
      this.points.push(p)
    }
    if(this.arrow||t-this.since<420)return
    const a=pts[0],d=distance(p,a)
    this.arrow=d>=Math.max(62,this.width*3)&&this.length<d*1.32&&
      pts.every(q=>Math.abs((q.x-a.x)*(p.y-a.y)-(q.y-a.y)*(p.x-a.x))/d<Math.max(12,d*.085))
  }
  result(){
    if(this.arrow)return {text:'arrow'}
    const pts=this.points
    if(pts.length<7)return {}
    const xs=pts.map(p=>p.x),ys=pts.map(p=>p.y)
    const a=(Math.max(...xs)-Math.min(...xs))/2,b=(Math.max(...ys)-Math.min(...ys))/2
    const center={x:Math.min(...xs)+a,y:Math.min(...ys)+b},r=(a+b)/2
    if(r<16||Math.min(a,b)<.64*Math.max(a,b)||this.length<r*4.65||this.length>r*8.2)return {}
    // Correct modest camera stretch and fit by distance, independent of
    // drawing speed. Keep sharp corners and multiple loops freehand.
    const unit=p=>({x:(p.x-center.x)/a,y:(p.y-center.y)/b})
    if(distance(unit(pts[0]),unit(pts.at(-1)))>1.03)return {}
    const count=48,samples=[unit(pts[0])]
    let edge=1,walked=0
    for(let i=1;i<=count;i++){
      const at=this.length*i/count
      while(edge<pts.length-1){
        const d=distance(pts[edge-1],pts[edge])
        if(walked+d>=at)break
        walked+=d;edge++
      }
      const p=pts[edge-1],q=pts[edge],f=clamp((at-walked)/Math.max(.001,distance(p,q)),1)
      samples.push(unit({x:p.x+(q.x-p.x)*f,y:p.y+(q.y-p.y)*f}))
    }
    const angle=(u,v)=>Math.atan2(u.x*v.y-u.y*v.x,u.x*v.x+u.y*v.y)
    const diff=(u,v)=>({x:u.x-v.x,y:u.y-v.y})
    let turn=0,sweep=0,error=0,corners=0,lastCorner=-4
    for(let i=1;i<=count;i++){
      const p=samples[i],step=angle(samples[i-1],p)
      turn+=step;sweep+=Math.abs(step);error+=(Math.hypot(p.x,p.y)-1)**2
      if(i>=2&&i<=count-2&&i-lastCorner>=3&&
        Math.abs(angle(diff(p,samples[i-2]),diff(samples[i+2],p)))>1.19){
        lastCorner=i;corners++
      }
    }
    return Math.abs(turn)>=5.2&&Math.abs(turn)<=7.38&&sweep-Math.abs(turn)<1&&
      error/count<.14**2&&corners<2?{text:'circle',...center,w:r}:{}
  }
}
export class Pen {
  constructor(){this.reset()}
  reset(){
    this.last=-Infinity;this.aimTime=-Infinity;this.owner=null;this.point=null
    this.contact=null;this.rearm=null;this.rotation=0
  }
  step(hands,t,settings,display,project,onControl=false){
    const dt=t-this.last
    if(dt>200||dt<=0)this.reset()
    const writing=this.contact&&!onControl
    const prior=this.owner
    let h
    if(prior){
      const reach=Math.min(.23,Math.max(.12,prior.scale))
      const radius=writing?Math.min(.44,reach+.0034*dt):reach
      const near=hands.filter(h=>(h.side===prior.side||(writing&&h.side==='unknown'&&hands.length===1))&&
        distance(h.palm,prior.palm)<radius&&Number.isFinite(h.gap)&&h.grip)
      if(near.length===1)h=near[0].side==='unknown'?{...near[0],side:prior.side}:near[0]
      if(!h&&writing){
        // Expiry is measured from the last matched frame. Never transfer
        // the pen to a different hand or draw through an unknown sample.
        this.contact.opening=null
        return {type:'hold'}
      }
    }else h=hands.find(h=>h.aim&&['both','either',h.side].includes(settings.hand))
    if(!h){this.reset();return {type:'lost'}}
    this.last=t;this.owner=h
    const mapped=project(h.palm,settings.fit,settings.speed)
    const p={x:mapped.x*(display.width-1),y:mapped.y*(display.height-1)}
    const smooth=q=>{
      const step=this.point?distance(this.point,q):Infinity
      if(!this.point||step>200)return q
      const noise=clamp(settings.fit.noise*display.height,5)
      if(step<Math.max(1,noise*.65))return this.point
      const k=1-Math.exp(-dt/(10+48/(1+(step/14)**2)))
      return {x:this.point.x+(q.x-this.point.x)*k,y:this.point.y+(q.y-this.point.y)*k}
    }
    const angle=h.j?Math.atan2(h.j[9].y-h.j[0].y,(h.j[9].x-h.j[0].x)*(settings.cameraAspect||1)):0
    if(this.contact){
      // A tilted palm looks shorter. Use the original scale as a bounded
      // reference and confirm an ambiguous opening before lifting.
      const gap=h.gap*Math.min(1,Math.max(.74,h.scale/this.contact.scale))
      this.contact.min=Math.min(this.contact.min,gap)
      const base=Math.max(.12,this.contact.min)
      const lift=Math.min(.535,Math.max(.395,base+.205))
      const clear=h.spread||h.peace||h.shaka||h.bird||h.aim&&gap>=.65
      if(clear||gap>=lift){
        if(!clear){
          this.contact.opening??=t
          if(t-this.contact.opening<24)return {type:'hold'}
        }
        this.contact=null;this.aimTime=t;this.rearm=Math.min(.34,base+.115)
        return {type:'lift'}
      }
      this.contact.opening=null
      const da=angle-this.contact.angle
      this.rotation=Math.atan2(Math.sin(da),Math.cos(da))
      this.point=smooth({x:clamp(p.x+this.contact.x,display.width-1),y:clamp(p.y+this.contact.y,display.height-1)})
      return {type:'move',p:this.point}
    }
    if(h.spread||h.peace||h.menu||h.bird||h.shaka){this.reset();return {type:'lost'}}
    if(h.pinch&&h.gap<(this.rearm??.34)&&this.point&&t-this.aimTime<220){
      this.contact={x:this.point.x-p.x,y:this.point.y-p.y,min:h.gap,scale:h.scale,angle}
      this.rearm=null;this.rotation=0
      return {type:'begin',p:this.point}
    }
    if(h.aim||this.rearm!=null&&h.reach){
      if(h.aim)this.rearm=null
      else if(h.gap>.385)this.rearm=.34
      this.point=smooth(p);this.aimTime=t
    }
    if(this.point&&t-this.aimTime<220)return {type:'hover',p:this.point}
    this.reset();return {type:'lost'}
  }
}

// One pinch creates a usable mark. Dragging adjusts the radius or the tail.
// The arrowhead and the centre of each shape stay on the original target.
export class Mark {
  constructor(tool,p,width,display){
    this.tool=tool;this.origin=p;this.width=width
    this.dx=p.x<display.width/2?80:-80;this.dy=p.y<display.height/2?64:-64
  }
  at(p,rotation=0){
    const a=this.origin,dx=p.x-a.x,dy=p.y-a.y,d=Math.hypot(dx,dy)
    if(d>18)this.adjusting=true
    if(this.tool!=='arrow'){
      const size=this.tool==='square'?Math.max(Math.abs(dx),Math.abs(dy)):d
      return {...p,text:this.tool,w:this.adjusting?Math.max(10,size):48}
    }
    if(this.adjusting){
      if(d>1){
        const length=Math.max(d,36,this.width*3)
        this.dx=length*dx/d;this.dy=length*dy/d
      }
      rotation=0
    }
    const angle=Math.abs(rotation)<.1?0:rotation,c=Math.cos(angle),s=Math.sin(angle)
    return {...p,text:'arrow',w:a.x+this.dx*c-this.dy*s,h:a.y+this.dx*s+this.dy*c}
  }
}

// Track the distance back from each peak, along the last direction of
// travel. Camera-height units keep the same threshold on wide webcams.
class ScrubMotion {
  constructor(){this.passes=0;this.turning=false}
  step(point,t,travel,fromCentre=false){
    if(!this.peak||t<=this.last||t-this.last>300||(this.passes&&t-this.began>1600)){
      this.passes=0;this.turning=false;this.peak=point;this.began=this.last=t
      return false
    }
    this.last=t
    const x=point.x-this.peak.x,y=point.y-this.peak.y,d=Math.hypot(x,y)
    if(!this.passes){
      // A wrist wave can start between its extremes. Only the first
      // leg can be short. Both reversals must still span the full distance.
      if(d<travel*(fromCentre ? .62 : 1)){
        if(t-this.began>500){this.peak=point;this.began=t}
        return false
      }
      this.peak=point;this.ax=x/d;this.ay=y/d;this.passes=1
      this.began=Math.max(this.began,t-200)
      return false
    }
    const forward=x*this.ax+y*this.ay
    if(forward>0)this.peak=point
    else if(-forward>=travel&&Math.abs(x*this.ay-y*this.ax)<=-forward*1.6){
      this.passes++;this.turning=true;this.peak=point;this.ax=x/d;this.ay=y/d
    }else if(-forward>travel*.5)this.turning=true
    return this.passes>=3&&t-this.began>=95
  }
}
const scaled=(p,aspect)=>({x:p.x*aspect,y:p.y})
function canScrub(h,aspect){
  if(h.peace||h.aim||h.pinch||h.menu||h.bird||h.shaka||h.gap<=.39)return false
  if(h.spread)return true
  if(!h.j)return false
  const wrist=scaled(h.j[0],aspect)
  return [8,12,16,20].filter(i=>distance(wrist,scaled(h.j[i],aspect))>1.32*h.scale).length>=3
}

export class Palm {
  constructor(){this.reset()}
  reset(quiet=0){
    this.palm=new ScrubMotion();this.fingers=new ScrubMotion()
    this.prev=this.pending=null;this.quiet=quiet;this.progress=0;this.last=-Infinity
  }
  step(hands,t,cam,swipe,side){
    if(t<this.quiet)return
    if(this.quiet)this.reset()
    const open=hands.filter(h=>canScrub(h,cam))
    const score=h=>distance(scaled(h.palm,cam),this.prev)+(h.side===this.side?0:.06)
    const hand=this.prev?open.sort((a,b)=>score(a)-score(b))[0]:open.find(h=>h.side===side)||open[0]
    if(hand){
      const p=scaled(hand.palm,cam),jump=this.prev?distance(p,this.prev):0
      if(t<=this.last||t-this.last>300||jump>Math.min(.55,Math.max(.34,2.8*this.scale))||
         (hands.length>1&&this.side!==hand.side&&jump>.15))this.reset()
      if(!this.prev){this.from=p;this.began=t}
      const travel=Math.min(.07,Math.max(.034,hand.scale*.255))
      const wave=this.palm.step(p,t,travel)
      const m=hand.j?.[12],r=hand.j?.[16]
      const flick=m&&r&&this.fingers.step({x:(m.x+r.x)*cam/2,y:(m.y+r.y)/2},t,travel*1.12,true)
      if(wave||flick){this.reset(t+800);this.progress=1;return 'inkClear'}
      this.progress=Math.min(2,Math.max(this.palm.passes,this.fingers.passes))/3
      // A swipe only belongs to the configured pointer hand. Wait for
      // it to settle so a return trip can cancel the desktop change.
      const dx=p.x-this.from.x
      if(this.palm.turning||this.fingers.turning||!swipe||!['either','both',hand.side].includes(side)){
        this.pending=null
      }else if(!this.pending&&hand.spread&&Math.abs(dx)>.143*cam&&Math.abs(p.y-this.from.y)<Math.abs(dx)*.68&&
               t-this.began>=65&&t-this.began<=480)this.pending={action:dx<0?'next':'previous',at:t}
      else if(this.pending&&Math.abs(p.x-this.prev.x)>.012)this.pending.at=t
      if(!this.pending&&t-this.began>480){this.began=t;this.from=p}
      this.prev=p;this.side=hand.side;this.scale=hand.scale;this.last=t
    }else if(hands.some(h=>h.aim||h.pinch||h.menu||h.peace||h.shaka||h.bird))this.pending=null
    if(this.pending&&t-this.pending.at>=320){
      const {action,at}=this.pending
      this.reset(t-at<600?t+500:0)
      if(t-at<600)return action
    }
    if(!this.pending&&this.prev&&t-this.last>300)this.reset()
  }
}

// Own a HUD grab until release. A line crossing a control can never tap it.
export class DrawSession {
  constructor(send,tools){
    this.send=send;this.tools=tools;this.pen=new Pen();this.palm=new Palm();this.mode='pen'
  }
  interrupt(){
    this.pen.reset();this.palm=new Palm();this.control=this.line=this.focus=null
    if(!this.hidden)this.send('inkLost')
    this.hidden=true
  }
  select(mode){
    this.interrupt();this.mode=mode;this.send('inkMode',{text:mode})
  }
  get hint(){
    return {pen:'Pinch to draw',arrow:'Pinch the target and pull the tail',
      circle:'Pinch the centre and pull to resize',square:'Pinch the centre and pull to resize',
      mouse:'Mouse · click and drag'}[this.mode]
  }
  frame(hands,t,settings,display,project){
    const event=this.pen.step(hands,t,settings,display,project,!!this.control)
    const {p,type}=event
    if(type==='lost'||type==='hover'&&(this.line||this.control)){
      if(!this.hidden)this.send('inkLost')
      this.hidden=true;this.control=null;this.line=null
      if(type==='lost')return this.hint
    }
    this.hidden=false
    if(p){
      this.tip=p
      if(!this.control&&!this.tools.hit(p))this.focus={x:p.x/(display.width-1),y:p.y/(display.height-1)}
    }
    if(type==='begin'){
      this.control=this.tools.hit(p)
      if(!this.control){
        this.line=this.mode==='pen'?new InkLine(p,t,this.tools.width()):new Mark(this.mode,p,this.tools.width(),display)
        this.send('inkBegin',this.line instanceof Mark?this.line.at(p):p)
      }
    }
    if(type==='move'&&this.line){
      if(this.line instanceof Mark)this.send('inkMove',this.line.at(p,this.pen.rotation))
      else{
        this.line.add(p,t)
        this.send('inkMove',{...p,text:this.line.arrow?'arrow':''})
      }
    }
    if(p&&!this.line){
      if(this.control==='width')this.tools.slide(p)
      this.send('inkHover',p)
    }
    if(type==='lift'){
      if(this.line)this.send('inkEnd',this.line.result?.()??{})
      const tool=this.control
      this.line=null;this.control=null
      if(tool&&tool!=='width'&&tool===this.tools.hit(this.tip))this.tools.activate(tool)
    }
    return this.line?.arrow?'Release for arrow':this.line?'Release to place':this.hint
  }
}
