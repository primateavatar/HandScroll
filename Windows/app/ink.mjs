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
    if(pts.length<12)return {}
    const xs=pts.map(p=>p.x),ys=pts.map(p=>p.y)
    const w=Math.max(...xs)-Math.min(...xs),h=Math.max(...ys)-Math.min(...ys)
    const center={x:Math.min(...xs)+w/2,y:Math.min(...ys)+h/2},r=(w+h)/4
    if(r<=22||Math.min(w,h)<.72*Math.max(w,h)||this.length<r*4.95||this.length>r*8||
      distance(pts[0],pts.at(-1))>r*.52)return {}
    let turn=0,error=0,a=pts[0]
    for(const p of pts){
      const ax=a.x-center.x,ay=a.y-center.y,bx=p.x-center.x,by=p.y-center.y
      turn+=Math.atan2(ax*by-ay*bx,ax*bx+ay*by)
      error+=Math.abs(distance(center,p)-r)*distance(a,p)
      a=p
    }
    return Math.abs(turn)>5.6&&error/this.length<r*.115?{text:'circle',...center,w:r}:{}
  }
}
export class Pen {
  constructor(){this.reset()}
  reset(){
    this.last=-Infinity;this.aimTime=-Infinity;this.owner=null;this.point=null
    this.contact=null;this.rearm=null;this.rotation=0
  }
  step(hands,t,settings,display,project){
    const dt=t-this.last
    if(dt>180||dt<=0)this.reset()
    this.last=t
    const eligible=hands.filter(h=>['both','either',h.side].includes(settings.hand))
    const prior=this.owner
    let h
    if(prior){
      const near=eligible.filter(h=>h.side===prior.side&&distance(h.palm,prior.palm)<Math.min(.23,Math.max(.12,prior.scale)))
      if(near.length===1)h=near[0]
    }else h=eligible.find(h=>h.aim)
    if(!h){this.reset();return {type:'lost'}}
    this.owner=h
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
      this.contact.min=Math.min(this.contact.min,h.gap)
      const lift=Math.min(.375,Math.max(.12,this.contact.min)+.095)
      if(h.gap>=lift||h.spread){
        this.contact=null;this.aimTime=t;this.rearm=Math.min(.34,lift-.05)
        return {type:'lift'}
      }
      if(h.peace||h.shaka||h.bird){this.reset();return {type:'lost'}}
      const da=angle-this.contact.angle
      this.rotation=Math.atan2(Math.sin(da),Math.cos(da))
      this.point=smooth({x:clamp(p.x+this.contact.x,display.width-1),y:clamp(p.y+this.contact.y,display.height-1)})
      return {type:'move',p:this.point}
    }
    if(h.spread||h.peace||h.menu||h.bird||h.shaka){this.reset();return {type:'lost'}}
    if(h.pinch&&h.gap<(this.rearm??.34)&&this.point&&t-this.aimTime<220){
      this.contact={x:this.point.x-p.x,y:this.point.y-p.y,min:h.gap,angle}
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

// Defer single swipes until the palm stops travelling. Two clear reversals
// in one short motion scrub the overlay even when desktop swipes are off.
export class Palm {
  step(hand,t,cam,swipe){
    if(t<this.quiet)return
    if(hand?.spread&&!hand.peace&&!hand.bird&&!hand.shaka){
      const p={x:hand.palm.x*cam,y:hand.palm.y}
      if(!this.prev||hand.side!==this.side||t-this.last>160||t<=this.last||t-this.began>1250||
         distance(p,this.prev)>Math.max(.16,hand.scale*1.35)){
        Object.assign(this,{side:hand.side,extreme:p,from:p,began:t,passes:0,dir:0,pending:null,reversed:false})
      }
      this.last=t;this.prev=p
      const dx=p.x-this.extreme.x,sign=Math.sign(dx),width=Math.min(.14,Math.max(.065,hand.scale*.5))
      if(sign&&sign===this.dir){
        this.extreme=p
        if(this.pending&&Math.abs(dx)>.012)this.pending.at=t
      }else if(Math.abs(dx)>=width&&Math.abs(dx)>=1.3*Math.abs(p.y-this.extreme.y)){
        this.dir=sign;this.extreme=p;this.passes++
        if(this.passes>=3){this.prev=this.pending=null;this.quiet=t+700;return 'inkClear'}
      }else if(this.dir&&Math.abs(dx)>width*.44)this.reversed=true
      const travel=p.x-this.from.x
      if(this.reversed||this.passes>=2)this.pending=null
      else if(!this.pending&&swipe&&Math.abs(travel)>.143*cam&&Math.abs(p.y-this.from.y)<Math.abs(travel)*.68&&
              t-this.began>=65&&t-this.began<=480)this.pending={action:travel<0?'next':'previous',at:t}
      if(!this.passes&&t-this.began>480){this.began=t;this.from=p;this.extreme=p}
    }else if(!this.pending)this.prev=null
    if(this.pending&&t-this.pending.at>=260){
      const {action,at}=this.pending
      this.prev=this.pending=null
      if(t-at<480){this.quiet=t+650;return action}
    }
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
    const event=this.pen.step(hands,t,settings,display,project)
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
