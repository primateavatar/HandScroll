// Camera points have top-left origin, mirrored X and normalized Y. Times in ms.
const limit=(v,min=0,max=1)=>Math.min(max,Math.max(min,v))
const mix=(p,q,t)=>({x:p.x+(q.x-p.x)*t,y:p.y+(q.y-p.y)*t})
const dist=(a,b,aspect=1)=>Math.hypot((b.x-a.x)*aspect,b.y-a.y)
const diff=(a,b)=>({x:a.x-b.x,y:a.y-b.y})
const cross=(a,b)=>a.x*b.y-a.y*b.x
export function readHand(raw,category,aspect=4/3) {
  if(raw?.length!==21||raw.some(p=>!Number.isFinite(p.x+p.y)))return null
  const j=raw.map(({x,y})=>({x:1-x,y}))
  const d=(i,k)=>dist(j[i],j[k],aspect)
  const scale=Math.max(d(0,9),d(5,17)*.96)
  if(scale<.053||scale>.62)return null
  const palm=mix(j[0],mix(j[9],j[13],.44),.62)
  const grip=mix(j[4],j[8],.5),gap=d(4,8)/scale
  const [i,m,r,l]=[5,9,13,17].map(b=>d(0,b+3)>d(0,b+1)+.135*scale &&
    d(b,b+3)>.84*(d(b,b+1)+d(b+1,b+3)) && d(b,b+3)>.38*scale)
  const reach=dist(j[0],grip,aspect)>.85*scale && dist(grip,palm,aspect)>.28*scale
  const pinch=gap<.34&&reach
  const peace=i&&m&&!r&&!l&&gap>.44&&d(8,12)>.31*scale
  const bird=m&&!i&&!r&&!l&&j[0].y-j[12].y>.6*scale&&
    j[9].y-j[12].y>.25*scale&&d(9,12)>.54*scale&&j[12].y+.22*scale<Math.min(j[8].y,j[16].y)
  const shaka=!i&&!m&&!r&&l&&d(4,20)>1.15*scale&&d(4,17)>d(3,17)+.065*scale&&
    dist(j[4],palm,aspect)>.69*scale&&d(4,5)>.38*scale
  // MediaPipe labels assume selfie input. The webcam is unmirrored at inference.
  const side=category==='Left'?'right':category==='Right'?'left':'unknown'
  return {j,palm,grip,scale,side,gap,reach,pinch,peace,bird,shaka,
    menu:m&&r&&l&&reach&&gap<.39&&d(4,12)/scale>gap+.1,
    spread:i&&m&&r&&l&&gap>.58,aim:i&&!m&&!r&&!l&&gap>.44}
}
export const defaultFit=()=>({corners:[{x:.23,y:.24},{x:.77,y:.24},{x:.77,y:.74},{x:.23,y:.74}],noise:.003})
export function goodFit(f){
  const a=f?.corners
  return Array.isArray(a)&&a.length===4&&Number.isFinite(f.noise)&&f.noise>=0&&f.noise<=.02&&
    a.every((p,i)=>p&&p.x>=0&&p.x<=1&&p.y>=0&&p.y<=1&&
      cross(diff(a[(i+1)%4],p),diff(a[(i+2)%4],a[(i+1)%4]))>.015)&&
    a[1].x-a[0].x>.11&&a[2].x-a[3].x>.11&&a[2].y-a[1].y>.09&&a[3].y-a[0].y>.09
}
// Invert the bilinear reach patch. A comfortable quadrilateral need not be rectangular.
export function project(p,f,gain=1){
  const [a,b,c,d]=f.corners
  let u=.5,v=.5
  for(let i=0;i<6;i++){
    const top=mix(a,b,u),bottom=mix(d,c,u),gap=diff(p,mix(top,bottom,v))
    const du=diff(mix(b,c,v),mix(a,d,v)),dv=diff(bottom,top),det=cross(du,dv)
    if(Math.abs(det)<1e-7)break
    u=limit(u+cross(gap,dv)/det,-.2,1.2)
    v=limit(v+cross(du,gap)/det,-.2,1.2)
  }
  // Preserve access to every corner even at the lowest speed.
  const axis=t=>.5+.5*Math.sign(t-.5)*Math.pow(limit(Math.abs(2*t-1)),1/gain)
  return {x:axis(u),y:axis(v)}
}
export function choose(hands,side,prior){
  const possible=hands.filter(h=>side==='either'||side==='both'||h.side===side)
  return prior?possible.sort((a,b)=>dist(a.palm,prior)-dist(b.palm,prior))[0]:possible[0]
}
function region(a,b,origin){
  const cx=origin.x+(a.x+b.x)*.78,cy=origin.y+(a.y+b.y)*.95
  const w=limit(Math.abs(b.x-a.x)*1.56),h=limit(Math.abs(b.y-a.y)*1.9)
  return {x:limit(cx-w/2,0,1-w),y:limit(cy-h/2,0,1-h),w,h}
}
// Reduce local inference work during a sustained absence, not during active use.
export class TrackingCadence {
  last=-Infinity
  emptySince=null
  shouldProcess(t){
    if(this.emptySince!==null&&t-this.emptySince>=1250&&t-this.last<78)return false
    this.last=t
    return true
  }
  detected(present,t){
    if(present)this.emptySince=null
    else this.emptySince??=t
  }
}

export class Controller {
  constructor(emit) {
    this.emit=emit
    this.settings={hand:'either',speed:1,scroll:1,shots:true,minimise:true,swipe:true,voice:false,fit:defaultFit(),aspect:16/9}
    this.clear()
  }
  clear(){
    if(this.drag)this.emit('up')
    if(this.shot)this.emit('cancel')
    Object.assign(this,{cursor:null,prior:null,tap:null,drag:false,block:false,shot:null,zoom:null,hold:null,
      pan:null,scroll:null,velocity:0,last:-Infinity,seen:-Infinity,lastClick:null,stopUntil:0,latched:this.latched==='minimise'?this.latched:null,lowered:null})
  }
  resetAction(){
    if(this.drag)this.emit('up')
    this.drag=false;this.tap=null;this.scroll=null;this.velocity=0;this.pan=null;this.hold=null
  }
  once(name,t,delay,hand){
    if(this.latched===name)return 'Relax your hand'
    const minimise=name==='minimise',prev=this.hold
    if(prev?.name!==name||minimise&&(prev.side!==hand.side||t-prev.last>135||
       dist(hand.palm,prev.palm,1)>.135)){
      this.hold={name,since:t,last:t,side:hand?.side,palm:hand?.palm,frames:1,observed:0}
      if(minimise)this.emit('minimiseBegin')
    }else{
      prev.frames++
      prev.observed+=Math.min(68,t-prev.last)
      prev.last=t
    }
    const elapsed=minimise?this.hold.observed:t-this.hold.since
    if(elapsed+1e-6>=delay&&(!minimise||this.hold.frames>=4)){
      this.latched=name;this.emit(name);this.stopUntil=t+400
      return name==='minimise'?'Window gesture':name==='voice'?'Skydive':'Right click'
    }
    return (name==='minimise'?'Minimise':name==='voice'?'Skydive':'Right click')+'  '+Math.round(100*elapsed/delay)+'%'
  }
  finish(command){
    const rect=this.shot?.rect
    this.shot=null; this.zoom=null; this.block=true; this.cursor=null; this.resetAction()
    this.emit(command,rect)
    return command==='capture'?'Saving…':'Cancelled'
  }
  two(hands,t,cam){
    const opt=this.settings
    if(this.shot){
      const s=this.shot
      if(t-s.start>30000||t-s.last>420||!opt.shots)return this.finish('cancel')
      const pair=[...hands].sort((a,b)=>a.palm.x-b.palm.x)
      if(pair.length!==2){
        if(pair.length===1&&s.open.includes(true)){
          const n=s.open[0]?1:0
          if(dist(pair[0].palm,s.palms[n],cam)<.13&&pair[0].gap>.56&&++s.count[n]>=2)
            return this.finish(s.ready?'capture':'cancel')
        }
        return 'Keep both hands in view'
      }
      if(pair.some((h,i)=>dist(h.palm,s.palms[i],cam)>.38))return this.finish('cancel')
      s.palms=pair.map(h=>h.palm);s.last=t
      pair.forEach((h,i)=>{
        s.count[i]=h.gap>.56?s.count[i]+1:0
        if(s.count[i]>=2)s.open[i]=true
      })
      if(s.open.every(Boolean))return this.finish(s.ready?'capture':'cancel')
      if(s.count.some(Boolean)||s.open.some(Boolean)){
        s.freeze??=t
        if(t-s.freeze>2300)return this.finish('cancel')
        return 'Open both pinches'
      }
      s.freeze=null
      const [a,b]=pair.map((h,i)=>diff(h.grip,s.grips[i]))
      const dx=b.x-a.x,dy=Math.abs(b.y-a.y)
      if(!s.rect&&Math.hypot(dx*cam,dy)<.04)return 'Pull to opposite corners'
      const next=region(a,b,s.origin)
      if(!s.rect)s.rect=next
      else for(const k in next)s.rect[k]+=.56*(next[k]-s.rect[k])
      s.ready=s.rect.w>.032&&s.rect.h>.04
      this.emit('frame',s.rect)
      if(s.ready)return 'Release both to save'
      if(s.rect.w>.032)return 'Move a pinch up or down'
      if(s.rect.h>.04)return 'Move a pinch sideways'
      return 'Pull to opposite corners'
    }
    if(this.zoom){
      if(hands.length!==2||hands.some(h=>h.gap>.55)){
        this.zoom=null;this.block=true;return 'Zoom ended'
      }
      const distance=dist(hands[0].grip,hands[1].grip,cam)
      if(Math.abs(distance-this.zoom.distance)>.065&&t-this.zoom.at>130){
        this.emit(distance>this.zoom.distance?'in':'out');this.zoom={distance,at:t}
      }
      return 'Zoom'
    }
    if(this.drag||hands.length!==2||!hands.every(h=>h.reach&&h.gap<.42&&!h.spread&&!h.peace&&!h.shaka&&!h.bird))return
    const [a,b]=[...hands].sort((a,b)=>a.palm.x-b.palm.x)
    const size=(a.scale+b.scale)/2,distance=dist(a.grip,b.grip,cam),near=limit(.49*size,.04,.094)
    if(dist(a.palm,b.palm,cam)<size*.43 || Math.min(a.scale,b.scale)<.48*Math.max(a.scale,b.scale))return
    if(opt.shots && distance<=near*2.1){
      this.resetAction()
      if(distance>near)return 'Touch both pinches'
      const centre=mix(a.grip,b.grip,.5)
      const axis=d=>.5+Math.sign(d)*limit((Math.abs(d)-.016)*1.35,0,.45)
      const origin={x:axis(centre.x-.5),y:axis(centre.y-.54)}
      this.shot={origin,start:t,last:t,palms:[a.palm,b.palm],grips:[a.grip,b.grip],count:[0,0],open:[false,false]}
      this.emit('frame',{...origin,w:0,h:0})
      return 'Pull to opposite corners'
    }
    if(opt.hand==='both'&&distance>.35&&a.pinch&&b.pinch){
      this.resetAction();this.zoom={distance,at:t};return 'Zoom'
    }
    if(opt.shots){this.resetAction();return 'Touch both pinches'}
  }
  frame(hands,t,cam=4/3,draw=null,display=null){
    const dt=t-this.last
    if(dt<=0||dt>450){
      if(this.shot){this.last=t;return this.finish('cancel')}
      this.clear()
    }
    this.last=t
    const opt=this.settings
    if(this.block){
      if(hands.length===0||hands.every(h=>h.gap>.56))this.block=false
      return 'Relax your hands'
    }
    if(t<this.stopUntil)return 'Relax your hand'
    const two=this.two(hands,t,cam)
    if(two){draw?.interrupt();return two}
    const h=choose(hands,opt.hand,this.prior)
    const annotating=draw&&draw.mode!=='mouse'
    let hint
    if(draw){
      if(annotating){
        opt.cameraAspect=cam
        hint=draw.frame(hands,t,opt,display,project)
        if(draw.line||draw.control){
          if(draw.palm.prev||draw.palm.progress)draw.palm.reset()
          this.resetAction()
          return hint
        }
      }
      if(this.drag||this.tap){
        draw.palm.reset()
      }else{
        const action=draw.palm.step(hands,t,cam,opt.swipe,opt.hand)
        if(action){
          this.resetAction();this.emit(action)
          return action==='inkClear'?'Cleared':'Switch desktop'
        }
      }
    }
    if(!h){
      this.hold=null;this.lowered=null;this.pan=null;this.velocity=0;this.scroll=null
      if(t-this.seen>135){this.resetAction();this.cursor=null;this.prior=null;if(this.latched!=='minimise')this.latched=null}
      return hint||'Show your hand'
    }
    if(this.prior&&dist(h.palm,this.prior,cam)>.35){
      this.resetAction();this.cursor=null;this.prior=null;return 'Reacquiring'
    }
    this.prior=h.palm;this.seen=t
    const pose=h.menu?'right':h.bird&&opt.minimise?'minimise':h.shaka&&opt.voice?'voice':null
    if(this.latched==='minimise'){
      if(h.bird)this.lowered=null
      else if(this.lowered==null)this.lowered=t
      else if(t-this.lowered>=400){this.latched=null;this.lowered=null}
    }
    if(!pose){this.hold=null;if(this.latched!=='minimise'&&!h.pinch&&!h.spread)this.latched=null}
    if(pose==='right'){
      if(annotating&&draw.focus&&this.hold?.name!=='right'&&this.latched!=='right')this.emit('move',draw.focus)
      this.pan=null
      if(this.drag)this.emit('up')
      this.drag=false;this.tap=null;this.velocity=0;this.scroll=null
      return this.once('right',t,95)
    }
    if(this.tap){
      if(h.gap>.55){
        if(this.drag)this.emit('up')
        else if(!h.bird&&!h.shaka&&!h.peace&&!h.spread){
          this.emit('click',this.tap.origin);this.lastClick={p:this.tap.origin,t}
        }
        this.drag=false;this.tap=null;return 'Ready'
      }
      const p=project(h.palm,opt.fit,opt.speed)
      if(!h.reach && t-this.tap.t>300 && !this.drag){this.tap=null;return 'Relax your hand'}
      if(!this.drag&&t-this.tap.t>=160&&dist(p,this.tap.p)>.016){
        this.emit('down',this.tap.origin);this.drag=true
      }
      if(this.drag){
        const d=diff(p,this.tap.p)
        this.cursor={x:limit(this.tap.origin.x+d.x),y:limit(this.tap.origin.y+d.y)}
        this.emit('move',this.cursor)
      }
      return this.drag?'Dragging':'Pinched'
    }
    if(pose){
      this.velocity=0;this.scroll=null;this.pan=null
      return this.once(pose,t,pose==='minimise'?200:480,h)
    }
    if(h.peace){
      this.pan=null;this.velocity=0
      if(!this.scroll){
        if(annotating&&draw.focus)this.emit('move',draw.focus)
        this.scroll={y:h.palm.y,last:t,v:0,at:t}
      }
      const s=this.scroll,delta=h.palm.y-s.y
      if(Math.abs(delta)>.0025){
        // Positive wheel goes toward the top. Moving up lifts page contents.
        const value=delta*5100*opt.scroll
        this.emit('wheel',limit(Math.round(value),-660,660))
        s.v=.55*s.v+.45*value/Math.max(12,t-s.last)
        s.last=t;s.y=h.palm.y
      }
      return 'Scrolling'
    }
    if(this.scroll){
      const s=this.scroll
      if(t-s.at>60&&t-s.last<100&&Math.abs(s.v)>2.1)this.velocity=limit(s.v,-9,9)
      this.scroll=null
    }
    if(h.aim||h.spread||h.pinch)this.velocity=0
    if(Math.abs(this.velocity)>.07){
      const elapsed=Math.min(dt,75)
      this.emit('wheel',Math.round(this.velocity*elapsed));this.velocity*=Math.exp(-elapsed/240)
      return 'Gliding'
    }
    if(annotating)return hint
    if(!draw&&h.spread&&opt.swipe){
      if(this.latched==='swipe')return 'Relax your hand'
      if(!this.pan||t-this.pan.t>480)this.pan={p:h.palm,t}
      const delta=diff(h.palm,this.pan.p)
      if(Math.abs(delta.x)>.143&&Math.abs(delta.y)<Math.abs(delta.x)*.68&&t-this.pan.t>=65){
        this.emit(delta.x<0?'next':'previous');this.stopUntil=t+650
        this.pan=null;this.cursor=null;this.latched='swipe';return 'Switch desktop'
      }
      return 'Swipe'
    }
    this.pan=null
    if(h.pinch&&this.cursor&&t-this.aimTime<310){
      const last=this.lastClick
      let origin=this.cursor
      if(last&&t-last.t<410&&dist(last.p,origin)<.035)origin=last.p
      this.tap={t,p:project(h.palm,opt.fit,opt.speed),origin}
      return 'Pinched'
    }
    if(!h.aim)return 'Make an L to aim'
    const target=project(h.palm,opt.fit,opt.speed)
    if(!this.cursor||t-this.aimTime>400)this.cursor=target
    const distance=dist(this.cursor,target,opt.aspect)
    if(distance>Math.max(.002,opt.fit.noise*1.05)){
      const tau=10+57/(1+Math.pow(distance/.019,2))
      this.cursor=mix(this.cursor,target,1-Math.exp(-Math.min(100,dt)/tau))
    }
    this.aimTime=t
    this.emit('move',this.cursor)
    return 'Pointing'
  }
}
