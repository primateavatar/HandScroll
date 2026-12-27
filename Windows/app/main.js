import {Controller,readHand,choose,goodFit} from './gestures.mjs'
const $=s=>document.querySelector(s), video=$('video'), canvas=$('canvas'), ctx=canvas.getContext('2d')
const bridge=window.chrome.webview
function send(type,data={}) {bridge.postMessage({type,...(typeof data==='number'?{delta:data}:data)})}
const c=new Controller(send), o=c.settings, controls=['speed','scroll','shots','swipe','minimise','voice']
const testing=location.search==='?smoke'
let settings={},fits={},active='idle',session=0,model,stream,cal,toast=0,shortcut=false
if(!testing)try {settings=JSON.parse(localStorage.getItem('options'))||{};fits=JSON.parse(localStorage.getItem('reach'))||{}}catch{}
function save(){
  if(testing)return
  try {
    localStorage.setItem('options',JSON.stringify(Object.fromEntries(['hand',...controls].map(k=>[k,o[k]]))))
    localStorage.setItem('reach',JSON.stringify(fits))
  }catch{$('#error').textContent='Settings could not be saved.'}
}
for(const k of controls){
  const el=$('#'+k), toggle=el.type==='checkbox'
  if(toggle)el.checked=typeof settings[k]==='boolean'?settings[k]:o[k]
  else el.value=Number.isFinite(settings[k])?settings[k]:o[k]
  const read=()=>o[k]=toggle?el.checked:Number(el.value)
  read();el.oninput=()=>{read();save()}
}
function hand(key){
  if(active==='request')return
  o.hand=key
  for(const b of document.querySelectorAll('[data-hand]'))b.setAttribute('aria-pressed',b.dataset.hand===key)
  const ok=goodFit(fits[key])
  if(ok)o.fit=fits[key]
  $('#start').textContent=ok?'Start Fingermouse':'Set up camera'
  $('#again').hidden=!ok
  $('#info').textContent=ok?'Your reach is saved. Start to control your primary screen.':'Choose your hand. We’ll map four comfortable corners to your screen.'
  save()
}
for(const b of document.querySelectorAll('[data-hand]'))b.onclick=()=>hand(b.dataset.hand)
hand(['left','right','both','either'].includes(settings.hand)?settings.hand:'either')
const chain=[[0,1,2,3,4],[0,5,6,7,8],[5,9,10,11,12],[9,13,14,15,16],[13,17,18,19,20],[17,0]]
function paint(hands,focus){
  ctx.clearRect(0,0,540,450)
  if(cal){
    const pts=[[42,42],[498,42],[498,408],[42,408]]
    pts.forEach(([x,y],i)=>{
      ctx.beginPath();ctx.arc(x,y,17,0,Math.PI*2)
      ctx.strokeStyle=i===cal.corners.length?'#d6ff48':'#6b6e5f';ctx.lineWidth=i===cal.corners.length?10:3;ctx.stroke()
    })
  }
  for(const h of hands){
    const at=i=>[540*h.j[i].x,450*h.j[i].y]
    ctx.lineWidth=7;ctx.lineCap='round';ctx.lineJoin='round'
    ctx.strokeStyle=h===focus?'#d6ff48':'#b79cfe'
    for(const path of chain){
      ctx.beginPath();path.forEach((i,n)=>n?ctx.lineTo(...at(i)):ctx.moveTo(...at(i)));ctx.stroke()
    }
    ctx.fillStyle='#f7f7f2'
    for(const i of [4,8,12,16,20]){ctx.beginPath();ctx.arc(...at(i),9,0,7);ctx.fill()}
    ctx.beginPath();ctx.arc(h.palm.x*540,h.palm.y*450,12,0,7);ctx.fill()
  }
}
function step(){
  $('#corner').textContent=['Top left','Top right','Bottom right','Bottom left'][cal.corners.length]
  $('#step').textContent='CALIBRATION   /   '+(cal.corners.length+1)+' OF 4'
  $('progress').value=0
}
function sample(h,t){
  const n=cal.corners.length,prev=cal.corners[n-1],p=h?.palm
  const valid=h?.aim&&(!n||(n===1?p.x-prev.x>.11:n===2?p.y-prev.y>.09:prev.x-p.x>.11))
  if(!valid){cal.samples=[];$('progress').value=0;return h?.aim?'Move to the next corner':'Show the L with one hand'}
  let a=cal.samples
  if(!a.length||t-a.at(-1).t>210||Math.hypot(p.x-a[0].x,p.y-a[0].y)>.032)a=cal.samples=[]
  a.push({...p,t})
  const held=t-a[0].t
  $('progress').value=held/710
  if(held<710||a.length<5)return 'Hold still'
  const mean=k=>a.reduce((s,v)=>s+v[k],0)/a.length,x=mean('x'),y=mean('y')
  cal.corners.push({x,y});cal.samples=[]
  cal.noise+=Math.sqrt(a.reduce((s,v)=>s+(x-v.x)**2+(y-v.y)**2,0)/a.length)/4
  if(n<3){step();return 'Move to the next corner'}
  const fit={corners:cal.corners,noise:Math.max(.0018,Math.min(.013,cal.noise*1.9))}
  if(!goodFit(fit)){cal={corners:[],samples:[],noise:0};step();$('#error').textContent='Try a wider rectangle and hold each corner still.';return 'Try again'}
  o.fit=fits[o.hand]=fit;save();cal=null;active='ready'
  $('#error').textContent='';$('#corner').textContent='Ready to go'
  $('#step').textContent='REACH SAVED'
  $('#cal p:nth-of-type(2)').textContent='Click Start to control your desktop. '+$('#key').textContent+'.'
  $('#start').textContent='Start Fingermouse'
  return 'Calibrated'
}
async function loadModel(){
  if(model)return model
  const {FilesetResolver,HandLandmarker}=await import('./vendor/vision_bundle.mjs')
  const files=await FilesetResolver.forVisionTasks(new URL('vendor/wasm',location.href).href)
  model=await HandLandmarker.createFromOptions(files,{baseOptions:{modelAssetPath:new URL('vendor/hand_landmarker.task',location.href).href,delegate:'CPU'},runningMode:'VIDEO',numHands:2,minHandDetectionConfidence:.54,minTrackingConfidence:.5})
  return model
}
function processFrame(id){
  if(id!==session||!stream)return
  video.requestVideoFrameCallback(()=>{
    if(id!==session||!stream)return
    try{
      if(active!=='paused'){
        const t=performance.now(),ratio=video.videoWidth/video.videoHeight
        const result=model.detectForVideo(video,t)
        const hands=result.landmarks.map((v,i)=>readHand(v,result.handedness[i][0].categoryName,ratio)).filter(Boolean)
        const selected=choose(hands,o.hand,c.prior)
        paint(hands,selected)
        if(active==='live'){
          send('heartbeat')
          const msg=c.frame(hands,t,ratio)
          if(t>toast)$('#status').textContent=msg
        }else if(cal)$('#feedback').textContent=sample(hands.length===1?selected:null,t)
      }
      processFrame(id)
    }catch(e){stop('Tracking interrupted. Reopen your camera.')}
  })
}
function pause(text){
  send('pause');c.clear();active='paused';$('#status').textContent=text||'Paused'
  $('#pause').textContent='Resume';ctx.clearRect(0,0,540,450)
  if(stream)stream.getVideoTracks().forEach(t=>t.enabled=false)
}
function start(){
  if(!stream||!goodFit(fits[o.hand]))return
  stream.getVideoTracks().forEach(t=>t.enabled=true)
  c.clear();active='starting';send('start')
}
function stop(message=''){
  active='idle';session++;send('stop');c.clear();cal=null
  stream?.getTracks().forEach(t=>t.stop());stream=null;video.srcObject=null
  document.body.classList.remove('hud');$('#panel').append(canvas)
  canvas.hidden=true;$('#story').hidden=false;$('#feedback').textContent=''
  $('#intro').hidden=false;$('#cal').hidden=true;$('#start').disabled=false
  $('#cal p:nth-of-type(2)').textContent=instruction
  hand(o.hand);$('#error').textContent=message
}
const instruction=$('#cal p:nth-of-type(2)').textContent
function requestCamera(force){
  if(active!=='idle')return
  active='request';$('#error').textContent='';$('#start').disabled=true;$('#again').hidden=true
  $('details').open=false;$('#start').textContent='Starting camera…'
  if(force||!goodFit(fits[o.hand]))cal={corners:[],noise:0,samples:[]}
  send('allow')
}
async function activate(){
  const id=++session
  try{
    await loadModel()
    if(id!==session)return
    const media=await navigator.mediaDevices.getUserMedia({audio:false,video:{width:{ideal:960},height:{ideal:720},frameRate:{ideal:30,max:60}}})
    if(id!==session){media.getTracks().forEach(t=>t.stop());return}
    stream=media;video.srcObject=media
    media.getVideoTracks()[0].onended=()=>{if(id===session)stop('Camera disconnected. Check your webcam and retry.')}
    await video.play()
    if(id!==session)return
    $('#story').hidden=true;canvas.hidden=false;$('#start').disabled=false
    if(cal){
      active='calibrating';$('#intro').hidden=true;$('#cal').hidden=false;$('#start').textContent='Cancel';step()
    }else start()
    processFrame(id)
  }catch(e){if(id===session)stop(model?'Camera unavailable. Check Windows camera access for desktop apps and close other camera apps.':'Local model failed to load. Reinstall Fingermouse.')}
}
$('#start').onclick=()=>active==='calibrating'?stop():active==='ready'?start():requestCamera(false)
$('#again').onclick=()=>requestCamera(true)
$('#feedbackLink').onclick=()=>send('feedback')
$('#updateLink').onclick=()=>send('updates')
$('#quit').onclick=()=>send('quit')
$('#pause').onclick=()=>active==='live'?pause():start()
$('#settings').onclick=()=>send('settings')
$('details').ontoggle=()=>{if($('details').open)$('details').scrollIntoView({block:'end'})}
bridge.addEventListener('message',({data:{type,message,aspect,shortcut:registered}})=>{
  if(testing&&type==='check-calibration')checkCalibration().catch(e=>send('failure',{text:String(e)}))
  if(type==='config'){
    shortcut=registered;o.aspect=aspect
    if(!shortcut)$('#key').textContent='Pause from the system tray'
  }
  if(type==='allowed'&&active==='request')activate()
  if(type==='started'&&stream){
    active='live';toast=0;document.body.classList.add('hud');$('#mini').append(canvas)
    $('#pause').textContent='Pause';$('#status').textContent='Show your hand';window.scrollTo(0,0)
  }
  if(type==='notice'){toast=performance.now()+2400;$('#status').textContent=message}
  if(type==='stop')stop()
  if(type==='paused')pause(message)
  if(type==='resume'&&active==='paused')start()
})
$('#start').disabled=false
// Smoke runs in an isolated profile. The native host refuses all camera and input requests.
async function checkCalibration(){
  if(!$('#feedbackLink').onclick||!$('#updateLink').onclick)throw Error('Missing feedback or update actions')
  const input=document.createElement('canvas');input.width=640;input.height=480
  const g=input.getContext('2d')
  g.fillRect(0,0,640,480)
  stream=input.captureStream(20);video.srcObject=stream
  const draw=setInterval(()=>g.fillRect(0,0,640,480),50)
  await video.play()
  const detected=model.detectForVideo(video,performance.now())
  if(detected.landmarks.length)throw Error('Unexpected hand in synthetic video')
  active='calibrating';cal={corners:[],noise:0,samples:[]};step()
  let time=100
  for(const [x,y] of [[.28,.29],[.72,.25],[.74,.75],[.29,.71]]){
    for(let i=0;i<9&&cal;i++)sample({aim:true,palm:{x,y}},time+=90)
  }
  if(active!=='ready'||!goodFit(fits[o.hand]))throw Error('Calibration failed')
  start()
  for(let i=0;i<50&&active!=='live';i++)await new Promise(resolve=>setTimeout(resolve,100))
  if(active!=='live'||!document.body.classList.contains('hud'))throw Error('HUD not started')
  if($('#settings').getBoundingClientRect().bottom>innerHeight+1)throw Error('HUD clipped')
  pause()
  if(active!=='paused'||stream.getVideoTracks()[0].enabled)throw Error('Pause failed')
  clearInterval(draw);stream.getTracks().forEach(t=>t.stop())
  send('passed')
}
if(testing){
  try{
    await loadModel()
    const input=document.createElement('canvas');input.width=320;input.height=240
    input.getContext('2d').fillRect(0,0,320,240)
    const result=model.detectForVideo(input,performance.now())
    if(!Array.isArray(result.landmarks)||result.landmarks.length)throw Error('Unexpected blank frame result')
    await document.fonts.ready
    setTimeout(()=>send('check-setup'),450)
  }catch(e){send('failure',{text:String(e)+' '+e.stack})}
}else send('ready')
