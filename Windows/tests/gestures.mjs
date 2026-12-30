import test from 'node:test'
import assert from 'node:assert/strict'
import {Controller,readHand,choose,goodFit,defaultFit,project,TrackingCadence} from '../app/gestures.mjs'
const pose=(x=.5,y=.5,action='aim')=>({palm:{x,y},grip:{x,y:y-.12},scale:.18,reach:true,side:'left',gap:action==='pinch'||action==='menu' ? .2 : .85,[action]:true})
function rig(){
  let events=[]
  const c=new Controller((type,data)=>events.push({type,data}))
  return {c,events,run:(t,...hands)=>c.frame(hands,t,1),names:()=>events.map(e=>e.type).filter(s=>s!=='move'&&s!=='minimiseBegin')}
}
test('four skewed corners reach the entire display',()=>{
  const fit=defaultFit()
  fit.corners[0].x+=.1;fit.corners[1].y+=.08
  assert(goodFit(fit))
  for(const gain of [.65,1,1.6])fit.corners.forEach((p,i)=>{
    const {x,y}=project(p,fit,gain)
    assert(Math.abs(x-Number(i===1||i===2))<1e-6&&Math.abs(y-Number(i>=2))<1e-6)
  })
  fit.corners.reverse();assert(!goodFit(fit))
  assert.equal(readHand([], 'Right'),null)
})
test('double pinch stays on the first target, right click never fires a left click',()=>{
  const {run,names,events}=rig()
  run(0,pose());run(55,pose(.505,.5,'pinch'));run(115,pose(.51))
  run(180,pose(.51));run(225,pose(.51,.5,'pinch'));run(260,pose())
  run(300,pose(.5,.5,'pinch'));run(350,pose(.5,.5,'menu'));run(480,pose(.5,.5,'menu'))
  assert.deepEqual(names(),['click','click','right'])
  const taps=events.filter(e=>e.type==='click')
  assert.deepEqual(taps[0].data,taps[1].data)
})
test('drag releases after tracking loss and on pause',()=>{
  for(const pause of [false,true]){
    const {run,names,c}=rig()
    run(0,pose());run(50,pose(.5,.5,'pinch'));run(240,pose(.56,.5,'pinch'))
    if(pause)c.clear();else run(408)
    assert.deepEqual(names(),['down','up'])
  }
})
test('peace scroll and inertia stop on aiming',()=>{
  const {run,events}=rig()
  for(let i=0;i<4;i++)run(35*i,pose(.5,.6-i*.067,'peace'))
  run(145,pose(.5,.4,'rest'));run(180,pose())
  assert.deepEqual(events.map(e=>e.type),['wheel','wheel','wheel','wheel','move'])
  assert(events.slice(0,4).every(e=>e.data<0))
})
test('swipe switches once and pointing resumes without mouse input',()=>{
  const {run,names,events}=rig()
  run(0,pose(.52,.52,'spread'));run(96,pose(.32,.52,'spread'))
  run(370,pose(.32,.52,'spread'));run(750,pose(.5,.52,'spread'));run(790,pose())
  assert.deepEqual(names(),['next']);assert.equal(events.at(-1).type,'move')
})
test('rightward palm swipe selects the previous desktop, with no trackpad input',()=>{
  const {run,names}=rig()
  run(0,pose(.3,.55,'spread'));run(85,pose(.52,.5,'spread'))
  assert.deepEqual(names(),['previous'])
})
test('disabled swipes, wrong hand and vertical palm sweeps never change desktops',()=>{
  for (const [settings,x,y] of [[{swipe:false},.35,.5],[{hand:'right'},.35,.5],[{},.53,.28]]) {
    const {c,run,names}=rig()
    Object.assign(c.settings,settings)
    run(0,pose(.55,.5,'spread'));run(100,pose(x,y,'spread'))
    assert.deepEqual(names(),[])
  }
})
test('hold gesture latches and voice is opt in',()=>{
  for(const gesture of ['bird','shaka']){
    const {c,run,names}=rig()
    if(gesture==='shaka'){for(let t=0;t<600;t+=50)run(t,pose(.5,.5,gesture));assert.deepEqual(names(),[]);c.settings.voice=true}
    for(let t=600;t<1900;t+=55)run(t,pose(.5,.5,gesture))
    assert.deepEqual(names(),[gesture==='bird'?'minimise':'voice'])
  }
})
const together=()=>[pose(.37,.55,'pinch'),pose(.63,.55,'pinch')].map((h,i)=>({...h,grip:{x:.48+.04*i,y:.44}}))
test('joined pinches preview and need two confirmed releases',()=>{
  const {run,names}=rig()
  run(0,...together())
  run(50,pose(.3,.45,'pinch'),pose(.7,.65,'pinch'))
  run(90,pose(.3,.45),pose(.7,.65,'pinch'));run(120,pose(.3,.45),pose(.7,.65,'pinch'))
  assert(!names().includes('capture'))
  run(175,pose(.3,.45),pose(.7,.65));run(200,pose(.3,.45),pose(.7,.65))
  assert.deepEqual(names(),['frame','frame','capture'])
})
test('two corners control width and height independently with either starting direction',()=>{
  for(const direction of [1,-1]){
    const {run,events,names}=rig()
    run(0,...together())
    let time=0
    function frame(x,y){
      const pair=together().map((h,i)=>({...h,grip:{x:h.grip.x+(i?x:-x),y:h.grip.y+(i?y:-y)*direction}}))
      for(let j=0;j<14;j++)run(time+=30,...pair)
      return {...events.at(-1).data}
    }
    const level=frame(.18,0)
    assert.equal(level.h,0)
    const wide=frame(.18,.016)
    assert(wide.w>wide.h*7&&wide.w===level.w)
    const thin=frame(.019,.016)
    assert(Math.abs(thin.h-wide.h)<.0001&&thin.w<wide.w/5)
    const tall=frame(.019,.16)
    assert(tall.h>tall.w*7&&Math.abs(tall.w-thin.w)<.0001)
    for(let i=0;i<2;i++)run(time+=30,...together().map(h=>({...h,gap:.9})))
    assert.equal(names().at(-1),'capture')
    assert.deepEqual(events.at(-1).data,tall)
  }
})
test('no square is manufactured when both pinches stay level',()=>{
  const {run,names}=rig()
  run(0,...together())
  run(50,pose(.3,.55,'pinch'),pose(.7,.55,'pinch'))
  run(90,pose(.3,.55),pose(.7,.55));run(125,pose(.3,.55),pose(.7,.55))
  assert.equal(names().at(-1),'cancel')
})
test('lost hands cancel capture and separated pinches never arm it',()=>{
  const {run,names}=rig()
  run(0,pose(.3,.45,'pinch'),pose(.7,.65,'pinch'));assert.deepEqual(names(),[])
  run(90,...together());run(220);run(530)
  assert.deepEqual(names(),['frame','cancel'])
})
test('hand selection ignores a visible second hand and Both can zoom',()=>{
  const right={...pose(.8),side:'right'}
  assert.equal(choose([pose(),right],'right'),right)
  const {c,run,names}=rig();c.settings.hand='both'
  run(0,pose(.3,.45,'pinch'),pose(.7,.65,'pinch'));run(160,pose(.21,.45,'pinch'),pose(.8,.65,'pinch'))
  assert.deepEqual(names(),['in'])
})
test('landmarks distinguish an L, peace, open palm and a single raised middle finger',()=>{
  const shape=(fingers)=>{
    const points=[[.5,.78],[.43,.69],[.37,.64],[.32,.62],[.25,.61]]
    for(let n=0;n<4;n++){
      const x=.41+.059*n
      points.push([x,.56],[x,.485],[x,fingers[n] ? .41 : .52],[x+(n===0&&fingers[n]?-.047:0),fingers[n] ? .32 : .59])
    }
    return readHand(points.map(([x,y])=>({x,y})),'Right',1)
  }
  const hand=shape([1,0,0,0])
  assert(hand.aim&&!hand.bird);assert.equal(hand.side,'left')
  assert(shape([1,1,0,0]).peace)
  assert(shape([1,1,1,1]).spread)
  assert(shape([0,1,0,0]).bird)
})
test('closed fists do not arm a capture',()=>{
  const {run,names}=rig()
  run(10,...together().map(h=>({...h,reach:false,pinch:false})))
  assert.deepEqual(names(),[])
})

import {DrawSession,InkLine,thickness} from '../app/ink.mjs'
function inkRig(){
  const events=[],tools=[]
  const session=new DrawSession((type,data)=>events.push({type,data}),{
    width:()=>8,hit:p=>p.x>690?(p.y<350?'width':'done'):null,
    slide:p=>tools.push(thickness((p.x-700)/160)),activate:key=>tools.push(key)})
  const display={width:1001,height:801},o={speed:1,fit:defaultFit(),hand:'left'}
  const run=(t,...hands)=>session.frame(hands,t,o,display,project)
  return {run,events,tools,names:()=>events.map(e=>e.type)}
}
test('Draw owns the pinch and a stroke crossing Done never activates a button',()=>{
  const {run,events,tools,names}=inkRig()
  run(0,pose(.42,.45,'pinch'));run(40,pose(.42,.45));run(80,pose(.425,.45,'pinch'))
  run(120,pose(.49,.47,'pinch'));run(180,pose(.59,.51,'pinch'));run(240,pose(.68,.54,'pinch'))
  run(270,pose(.68,.54))
  assert.deepEqual(events.find(e=>e.type==='inkBegin').data,events.find(e=>e.type==='inkHover').data)
  assert.equal(names().at(-1),'inkEnd')
  assert.equal(names().filter(k=>k==='inkBegin').length,1)
  assert.deepEqual(tools,[])
  assert(names().every(n=>n.startsWith('ink')))
  run(400,pose(.68,.54));run(460,pose(.68,.54,'pinch'));run(510,pose(.68,.54));run(560,pose(.68,.54))
  assert.deepEqual(tools,['done'])
})
test('Draw slider covers 2–32 points, holds off panel and makes no ink',()=>{
  assert.deepEqual([-.2,0,.5,1,1.5].map(thickness),[2,2,17,32,32])
  const {run,tools,names}=inkRig()
  run(0,pose(.608,.34));run(40,pose(.608,.34,'pinch'))
  run(90,pose(.72,.34,'pinch'));run(150,pose(.57,.36,'pinch'));run(210,pose(.57,.36));run(250,pose(.57,.36))
  assert.deepEqual(tools.slice(0,3),[2,32,2])
  assert(!names().includes('inkBegin'))
})
test('Draw tracking loss, other hand and held pinch never bridge strokes',()=>{
  const {run,names}=inkRig()
  run(0,pose());run(30,pose(.5,.5,'pinch'));run(90,pose(.56,.48,'pinch'))
  run(130,{...pose(.56,.5,'pinch'),side:'right'})
  assert.equal(names().filter(n=>n==='inkMove').length,1)
  run(320,pose(.5,.5,'pinch'))
  assert.equal(names().at(-1),'inkLost')
  assert(!names().includes('inkEnd'))
  assert.equal(names().filter(n=>n==='inkBegin').length,1)
})
function drawReplay(){
  const {events,c,names}=rig()
  c.settings.hand='left'
  const draw=new DrawSession(c.emit,{width:()=>8,hit:()=>null})
  const run=(t,...hands)=>c.frame(hands,t,1,draw,{width:1001,height:801})
  return {c,draw,run,names,events}
}
test('A slight opening stays down, a sustained opening lifts and a distinct re-pinch begins',()=>{
  const {run,names}=inkRig(), p=pose(.46,.5,'pinch')
  run(0,pose(.46,.5));run(40,p);run(80,{...p,gap:.24})
  assert.equal(names().at(-1),'inkMove')
  run(120,{...p,gap:.30})
  assert.equal(names().at(-1),'inkMove')
  run(145,{...p,gap:.45})
  assert.equal(names().at(-1),'inkMove')
  run(180,{...p,gap:.48})
  assert.equal(names().at(-1),'inkEnd')
  run(200,{...p,gap:.35})
  assert.equal(names().filter(n=>n==='inkBegin').length,1)
  run(240,p)
  assert.equal(names().at(-1),'inkBegin')
})
test('Scrub needs two reversals, never erases a resting palm or changes desktops',()=>{
  const pass=[.4,.44,.48,.52,.56,.6],back=pass.toReversed()
  const wave=(samples,swipe=true)=>{
    const {run,names,c}=drawReplay();c.settings.swipe=swipe
    samples.forEach((x,i)=>run(i*40,pose(x,.5,'spread')))
    return names().filter(type=>type!=='inkLost')
  }
  assert.deepEqual(wave(Array(40).fill(.5)),[])
  assert.deepEqual(wave([...pass,...back]),[])
  assert.deepEqual(wave([...pass,...back,...pass,...back]),['inkClear'])
  assert.deepEqual(wave([...back,...pass,...back],false),['inkClear'])
  assert.deepEqual(wave([...pass,...Array(12).fill(.6)]),['previous'])
})
test('Peace scroll uses the last tip. Ordinary pinches cannot click through the canvas',()=>{
  const {run,names,events}=drawReplay()
  run(0,pose(.4,.5));run(40,pose(.4,.5,'pinch'));run(80,pose(.45,.5,'pinch'))
  run(120,pose(.45,.5,'peace'));run(160,pose(.45,.55,'peace'))
  assert.equal(names().filter(n=>n==='inkEnd').length,1)
  assert.equal(events.filter(e=>e.type==='move').length,1)
  assert(names().includes('wheel'))
  assert(!names().some(n=>['click','up','down'].includes(n)))
  run(200,pose(.45,.55));run(240,pose(.45,.55,'pinch'))
  assert.equal(names().at(-1),'inkBegin')
})
test('Arrow, circle and square can be stamped or dragged from the centre',()=>{
  for(const tool of ['arrow','circle','square']){
    const {draw,run,events,names}=drawReplay()
    draw.select(tool)
    run(0,pose(.26,.70));run(40,pose(.26,.70,'pinch'))
    const begin=events.at(-1).data
    assert.equal(begin.text,tool)
    if(tool==='arrow')assert(begin.w>begin.x&&begin.h<begin.y)
    else assert.equal(begin.w,48)
    run(80,pose(.38,.61,'pinch'))
    const move=events.at(-1).data
    if(tool==='arrow')assert(move.w>begin.w&&move.h<begin.h)
    else assert(move.w>48)
    run(120,pose(.38,.61))
    assert.equal(names().at(-1),'inkEnd')
    assert(!names().includes('click'))
  }
})
test('Mouse tool clicks through marks and a two-pinch shot still works',()=>{
  const {draw,c,run,names}=drawReplay()
  draw.select('mouse')
  run(0,pose());run(40,pose(.5,.5,'pinch'));run(90,pose())
  assert(names().includes('click'));assert(!names().includes('inkBegin'))
  c.clear();draw.select('pen')
  run(150,...together())
  assert.equal(names().at(-1),'frame')
  assert(!names().includes('inkBegin'))
})
test('Skydive, minimise and right click still work with a drawing tool selected',()=>{
  for(const [gesture,action] of [['bird','minimise'],['shaka','voice'],['menu','right']]){
    const {run,c,names}=drawReplay()
    c.settings.voice=true
    run(0,pose())
    for(let i=1;i<17;i++)run(i*40,pose(.5,.5,gesture))
    assert(names().includes(action))
    assert(!names().includes('inkBegin'))
  }
})
test('A held straight stroke snaps to an arrow and a round loop to a circle',()=>{
  const line=new InkLine({x:90,y:70},0,8)
  line.add({x:260,y:72},100);line.add({x:262,y:71},500)
  assert.deepEqual(line.result(),{})
  line.add({x:262,y:73},560)
  assert.equal(line.result().text,'arrow')
  line.add({x:300,y:160},600)
  assert.deepEqual(line.result(),{})
  const circle=new InkLine({x:180,y:160},0,4)
  for(let i=1;i<=38;i++)circle.add({x:100+80*Math.cos(i*Math.PI/19),y:160+75*Math.sin(i*Math.PI/19)},i*38)
  assert.equal(circle.result().text,'circle')
  assert(Math.abs(circle.result().w-77.5)<1)
})

function waveHand(angle=0,side='left',aspect=1){
  // Project one open hand pivoting at its wrist into camera coordinates.
  const point=(x,y)=>({x:.5-(x*Math.cos(angle)-y*Math.sin(angle))/aspect,y:.68-x*Math.sin(angle)-y*Math.cos(angle)})
  const j=Array.from({length:21},()=>point(0,0))
  j[4]=point(-.14,.18)
  for(let i=0;i<4;i++){
    const x=.046*i-.069
    ;[.16,.245,.28,.316].forEach((y,k)=>j[5+4*i+k]=point(x,y))
  }
  return readHand(j,side==='left'?'Right':'Left',aspect)
}
const sweep=[-1,-.5,0,.5,1,.5,0,-.5,-1,-.5,0,.5,1]
test('Wrist-only wave clears once with either hand and shows progress',()=>{
  for(const side of ['left','right']){
    const {run,draw,names}=drawReplay(),progress=[]
    sweep.forEach((v,i)=>{
      run(40*i,waveHand(.155*v,side))
      progress.push(draw.palm.progress)
    })
    assert.deepEqual(names().filter(n=>n!=='inkLost'),['inkClear'])
    assert(progress.some(p=>p>0&&p<1))
    assert.equal(progress.at(-1),1)
    run(1400)
    assert.equal(draw.palm.progress,0)
  }
})
test('Scrub tolerates dropped frames, a second hand, and a diagonal or rapid shake',()=>{
  for(const kind of ['gap','other','diagonal','fast']){
    const {run,names}=drawReplay()
    sweep.forEach((v,i)=>{
      if(kind==='gap'&&[1,5,6].includes(i))return run(i*65)
      const hand=kind==='diagonal'?pose(.5+.031*v,.5+.04*v,'spread'):
        kind==='fast'?pose(.5+.13*(i%2?1:-1),.5,'spread'):waveHand(.17*v)
      const other=kind==='other'?[{...pose(.85,.7,'rest'),side:'right'}]:[]
      run(i*65,...other,hand)
    })
    assert.deepEqual(names().filter(n=>n!=='inkLost'),['inkClear'],kind)
  }
})
test('Tremor, a peace sign, old motion and a single return cannot scrub',()=>{
  for(const kind of ['noise','scroll','gap','return']){
    const {run,names}=drawReplay()
    sweep.forEach((v,i)=>{
      const p=kind==='scroll'?pose(.5+.09*v,.5,'peace'):waveHand((kind==='noise'?.03:.17)*v)
      if(kind==='return'&&i>8)return
      run(45*i+(kind==='gap'&&i>6?500:0),p)
    })
    assert(!names().includes('inkClear'),kind)
  }
})
test('Starting from the centre counts a short first leg but needs two full reversals',()=>{
  for(const fps of [15,24,30,60]){
    for(const hz of [1.5,2.25,3,3.75]){
      for(const sign of [-1,1]){
        for(const angle of [.15,.06]){
          for(const dropped of [true,false]){
            const {run,names}=drawReplay()
            for(let i=0;i<=Math.ceil(fps*2/hz);i++){
              if(dropped&&i%8===3)run(i*1000/fps)
              else run(i*1000/fps,waveHand(angle*sign*Math.sin(i*2*Math.PI*hz/fps)))
            }
            assert.equal(names().filter(x=>x==='inkClear').length,Number(angle===.15),[fps,hz,sign,angle,dropped].join('/'))
            assert(!names().some(x=>x==='previous'||x==='next'))
          }
        }
      }
    }
  }
})

test('Fast movement, tilted fingers and brief gaps keep the same stroke until release',()=>{
  const p=(x,extra={})=>({...pose(x,.46,'pinch'),...extra})
  for(const middle of [
    [p(.49,{gap:.31}),p(.50,{gap:.32}),p(.51,{gap:.42})],
    [p(.48,{scale:.13,gap:.47}),p(.51,{scale:.13,gap:.47})],
    [p(.52,{scale:.13,gap:.68,aim:true})],
    [p(.48,{side:'unknown'}),p(.51,{side:'right'})],
    [p(.50,{gap:Infinity,grip:null})],
    [null,null],
    [p(.66)],
    [p(.99)]
  ]){
    const {run,events,names}=inkRig()
    run(0,pose(.40,.46));run(40,p(.40));run(80,p(.43))
    middle.forEach((h,i)=>h?run(120+40*i,h):run(120+40*i))
    run(120+40*middle.length,p(.58));run(160+40*middle.length,pose(.6,.46))
    assert.equal(names().filter(x=>x==='inkBegin').length,1)
    assert.equal(names().filter(x=>x==='inkEnd').length,1)
    assert.equal(names().at(-1),'inkEnd')
    assert(!names().includes('inkLost'))
    assert(events.at(-2).data.x>620)
    assert(!events.some(e=>e.type==='inkMove'&&e.data.x>820))
  }
})
test('An obscured release adds no tail, and a prolonged loss ends capture',()=>{
  for(const elapsed of [90,280]){
    const {run,names}=inkRig()
    run(0,pose());run(40,pose(.5,.5,'pinch'));run(80,pose(.52,.5,'pinch'))
    run(120);run(80+elapsed,pose(.6,.5))
    assert.equal(names().filter(x=>x==='inkMove').length,1)
    assert.equal(names().includes('inkEnd'),elapsed===90)
    assert.equal(names().includes('inkLost'),elapsed===280)
  }
})
test('A quick loop with missing fingers and motion blur snaps on release',()=>{
  const {run,events,names}=drawReplay()
  run(0,pose(.615,.49))
  for(let i=0;i<=10;i++){
    const a=i*Math.PI/5
    if(i===6){run(40+40*i);continue}
    run(40+40*i,{...pose(.5+.115*Math.cos(a),.49+.125*Math.sin(a),'pinch'),gap:i===3?.48:.15})
  }
  run(480,pose(.615,.49))
  assert.equal(names().filter(n=>n==='inkEnd').length,1)
  assert.equal(events.at(-1).data.text,'circle')
})
test('Fast and uneven circles close in both directions. Arcs and angular marks stay freehand',()=>{
  const check=points=>{
    const line=new InkLine(points[0],0,5)
    points.slice(1).forEach((p,i)=>line.add(p,(i+1)*40))
    return line.result().text==='circle'
  }
  for(const n of [7,9,14,28,54])for(const sign of [-1,1])for(const lap of [.88,1,1.09]){
    const points=Array.from({length:n+1},(_,i)=>{
      const a=.42+sign*lap*2*Math.PI*i/n
      return {x:400+115*Math.cos(a)+2*Math.sin(5*a),y:300+90*Math.sin(a)}
    })
    assert(check(points))
  }
  for(const shape of ['arc','thin','twice','eight','square']){
    assert(!check(Array.from({length:61},(_,i)=>{
      const a=i*Math.PI/30*(shape==='arc'?.75:shape==='twice'?2:1)
      const x=Math.cos(a),y=Math.sin(shape==='eight'?2*a:a)
      const s=shape==='square'?Math.max(Math.abs(x),Math.abs(y)):1
      return {x:100*x/s,y:(shape==='thin'?45:95)*y/s}
    })),shape)
  }
})
test('minimise takes 200 ms of real observations, once per hold',()=>{
  const {run,names,events}=rig()
  const h=pose(.5,.5,'bird')
  for(let t=0;t<200;t+=40)run(t,h)
  assert.deepEqual(names(),[])
  assert.deepEqual(events.map(e=>e.type),['minimiseBegin'])
  run(200,h)
  assert.deepEqual(names(),['minimise'])
  for(let t=250;t<1300;t+=50)run(t,h)
  run(1400);run(1650)
  for(let t=1700;t<2100;t+=40)run(t,h)
  assert.deepEqual(names(),['minimise'])
  for(let t=2100;t<=2600;t+=40)run(t,pose())
  for(let t=2700;t<=2900;t+=40)run(t,h)
  assert.deepEqual(names(),['minimise','minimise'])
})
test('minimise rejects gaps, hand changes and brief flashes, Skydive stays deliberate',()=>{
  const {run,c,names}=rig()
  const h=pose(.5,.5,'bird')
  run(0,h);run(200,h);run(250,h);run(310,h);run(370,{...h,side:'right'});run(430,h)
  assert.deepEqual(names(),[])
  c.settings.voice=true
  for(let t=500;t<980;t+=40)run(t,pose(.5,.5,'shaka'))
  assert.deepEqual(names(),[])
  run(980,pose(.5,.5,'shaka'))
  assert.deepEqual(names(),['voice'])
})
test('idle probes drop to 10 Hz at 30 fps and the first hand restores full rate',()=>{
  const cadence=new TrackingCadence()
  let count=0
  for(let i=0;i<120;i++){
    const t=i*1000/30
    if(cadence.shouldProcess(t)){
      cadence.detected(false,t)
      if(i>=60)count++
    }
  }
  assert.equal(count,20)
  assert(cadence.shouldProcess(4200))
  cadence.detected(true,4200)
  assert(cadence.shouldProcess(4230))
})
