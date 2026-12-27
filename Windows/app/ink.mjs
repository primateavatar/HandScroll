// A separate gesture path with no key or mouse commands. Units are display
// points (DIPs), so a circular movement is circular on wide displays too.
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
    this.contact=null;this.openAt=null;this.palm=null;this.cleared=false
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
    }else h=eligible.find(h=>h.aim)||eligible.find(h=>h.spread)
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
    if(this.contact){
      if(h.gap>.48||h.spread){
        if(this.openAt===null)this.openAt=t
        if(t-this.openAt>=23){this.reset();return {type:'lift'}}
        return {type:'move',p:this.point}
      }
      if(h.peace||h.shaka||h.bird){this.reset();return {type:'lost'}}
      this.openAt=null
      this.point=smooth({x:clamp(p.x+this.contact.x,display.width-1),y:clamp(p.y+this.contact.y,display.height-1)})
      return {type:'move',p:this.point}
    }
    if(h.spread&&!h.peace){
      this.point=null
      if(!this.palm||distance(this.palm.p,h.palm)>.055)this.palm={t,p:h.palm}
      const part=clamp((t-this.palm.t)/800,1)
      if(part===1&&!this.cleared){this.cleared=true;return {type:'clear'}}
      return {type:'clearing',part}
    }
    this.palm=null;this.cleared=false
    if(h.pinch&&!h.menu&&!h.bird&&!h.shaka&&!h.peace&&this.point&&t-this.aimTime<220){
      this.contact={x:this.point.x-p.x,y:this.point.y-p.y}
      return {type:'begin',p:this.point}
    }
    if(h.aim){this.point=smooth(p);this.aimTime=t}
    if(this.point&&t-this.aimTime<220)return {type:'hover',p:this.point}
    this.reset();return {type:'lost'}
  }
}

// Own a HUD grab until release. A line crossing a control can never tap it.
export class DrawSession {
  constructor(send,tools){this.send=send;this.tools=tools;this.pen=new Pen()}
  frame(hands,t,settings,display,project){
    const event=this.pen.step(hands,t,settings,display,project)
    const {p,type}=event
    if(type==='lost'||type==='clearing'||type==='clear'||type==='hover'&&(this.line||this.control)){
      if(!this.hidden)this.send('inkLost')
      this.hidden=true;this.control=null;this.line=null
      if(type==='clear'){this.send('inkClear');return 'Cleared'}
      if(type==='clearing')return 'Clear '+Math.floor(event.part*100)+'%'
      if(type==='lost')return 'Aim to draw'
    }
    this.hidden=false
    if(p)this.tip=p
    if(type==='begin'){
      this.control=this.tools.hit(p)
      if(!this.control){
        this.line=new InkLine(p,t,this.tools.width())
        this.send('inkBegin',p)
      }
    }
    if(type==='move'&&this.line){
      this.line.add(p,t)
      this.send('inkMove',{...p,text:this.line.arrow?'arrow':''})
    }
    if(p&&!this.line){
      if(this.control==='width')this.tools.slide(p)
      this.send('inkHover',p)
    }
    if(type==='lift'){
      if(this.line)this.send('inkEnd',this.line.result())
      const tool=this.control
      this.line=null;this.control=null
      if(tool&&tool!=='width'&&tool===this.tools.hit(this.tip))this.tools.activate(tool)
    }
    return this.line?.arrow?'Release for arrow':this.line?'Drawing':'Pinch to draw'
  }
}
