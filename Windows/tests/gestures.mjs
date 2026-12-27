import test from 'node:test'
import assert from 'node:assert/strict'
import {Controller,readHand,choose,goodFit,defaultFit,project} from '../app/gestures.mjs'
const pose=(x=.5,y=.5,action='aim')=>({palm:{x,y},grip:{x,y:y-.12},scale:.18,reach:true,side:'left',gap:action==='pinch'||action==='menu' ? .2 : .85,[action]:true})
function rig(){
  let events=[]
  const c=new Controller((type,data)=>events.push({type,data}))
  return {c,events,run:(t,...hands)=>c.frame(hands,t,1),names:()=>events.map(e=>e.type).filter(s=>s!=='move')}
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
