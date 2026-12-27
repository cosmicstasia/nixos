// Checks for the shell's plain JavaScript models. Run by tests/test_shell_models.py.
const fs=require('fs'),M=require('path').join(__dirname,'../home/gui/quickshell/main/');
function load(f,deps={}){let s=fs.readFileSync(M+f,'utf8').replace(/^\.pragma.*$/m,'').replace(/^\.import.*$/mg,'');const names=[...s.matchAll(/^function (\w+)/mg)].map(m=>m[1]).concat([...s.matchAll(/^var (\w+)/mg)].map(m=>m[1]));return new Function(...Object.keys(deps),'module',s+';return {'+names.join(',')+'}')(...Object.values(deps),undefined)}
const Sec=load('NotifSecurity.js'),D=load('NotifDetect.js',{Security:Sec}),K=load('NotifMarkup.js',{Security:Sec}),L=load('NotifLayout.js');
let failed=0;
const eq=(n,a,b)=>{const ok=JSON.stringify(a)===JSON.stringify(b);if(!ok)failed++;console.log(ok?'ok  ':'FAIL',n,ok?'':JSON.stringify(a))};
for(const t of ['Process failed with exit code 1370','error code 40412','Zip code 94103','Order 88231 confirmation','Verify invoice 20931'])eq('not a code: '+t,D.codes(t),[]);
for(const [t,c] of [['Your verification code is 482913','482913'],['G-482913 is your Google verification code','482913'],['Use code 5512 to log in','5512'],['Your OTP: 84 2139','842139']])eq('code: '+t,D.codes(t),[c]);
eq('two-param link',K.render('<a href="https://example.com/x?a=1&b=2">Open</a>'),'<a href="https://example.com/x?a=1&amp;b=2">Open</a>');
eq('class before href',K.render('<a class="x" href="https://example.com/">Open</a>').includes('<a href="https://example.com/'),true);
eq('js link refused',K.render('<a href="javascript:alert(1)">x</a>'),'x');
eq('trailing dot',K.render('See https://example.com/page.'),'See <a href="https://example.com/page">https://example.com/page</a>.');
eq('query kept',K.render('https://e.com/?a=1&b=2').includes('a=1&amp;b=2"'),true);
const rows=[...Array(20)].map((_,i)=>({key:'k'+i,groupKey:'g'+i}));let r=L.compute(rows,{room:1118,heightOf:()=>80,widthOf:()=>380,deckGap:11,openDeck:''});
eq('decks fit',r.height<=1118&&r.more>0&&r.more+Object.values(r.placements).filter(p=>!p.hidden).length===20,true);
eq('no limit case',L.compute(rows.slice(0,3),{room:1118,heightOf:()=>80,deckGap:11}).more,0);
const W=load('plugins/weather/Model.js');eq('snow != rain',W.iconForOpenMeteoCode(73,false)!==W.iconForOpenMeteoCode(63,false),true);
const Mo=load('plugins/monitor/Model.js');eq('dropDisplay fixes overlap',(()=>{const a=[{name:'A',x:0,y:0,w:2880,h:1920},{name:'B',x:1440,y:0,w:1920,h:1200}];const n=Mo.dropDisplay(a,'A',0,0,0);return !Mo.overlaps(n[0],n[1])})(),true);

const box=(name,x,y,w,h)=>({name,x,y,w,h}),at=n=>n&&n.map(r=>r.name+r.x+','+r.y).join(' ');
eq('grown display pushes its neighbour',at(Mo.closeUp([box('A',0,0,1920,1200),box('B',1280,0,1920,1080)],'A')),'A0,0 B1920,0');
eq('shrunk display leaves no gap',at(Mo.closeUp([box('A',0,0,1280,800),box('B',1920,0,1920,1080)],'A')),'A0,0 B1280,0');
eq('shrunk middle display',at(Mo.closeUp([box('A',0,0,1920,1080),box('B',1920,0,1280,720),box('C',3840,0,1920,1080)],'B')),'A0,0 B1920,0 C3200,0');
eq('shrunk display above another',at(Mo.closeUp([box('A',0,0,1280,720),box('B',0,1080,1920,1080)],'A')),'A0,0 B0,720');
eq('a layout that fits is left alone',Mo.closeUp([box('A',0,0,1280,800),box('B',1280,0,1920,1080)],'A'),null);
eq('a display that is off is left out',Mo.parseDisplays('[{"name":"A","disabled":false},{"name":"B","disabled":true}]').map(d=>d.name),['A']);

const Dk=load('plugins/dock/DockModel.js');
const sw=Dk.swell(3.25,7,30,44);
eq('dock grows as much as its icons',Math.round((sw.before+sw.after)*100),Math.round(sw.scale.reduce((t,x)=>t+(x-1)*44,0)*100));
eq('icon under the pointer grows most',sw.scale.indexOf(Math.max(...sw.scale)),3);
// What is drawn under the pointer is the slot the click goes to, at the same place in it.
eq('swollen dock clicks true',[0.1,2.5,3.25,6.9].every(at=>{const w=Dk.swell(at,7,30,44),k=Math.floor(at),slot=60*k+w.edge[k],width=60+w.edge[k+1]-w.edge[k];return Math.abs(slot+(at-k)*width-at*60)<0.01}),true);
eq('no pointer near, no swell',Dk.swell(-9,3,30,44).scale,[1,1,1]);
eq('running apps start after the pins',Dk.looseStart([{pinned:true},{pinned:false},{pinned:false}]),1);
eq('no line through mixed apps',Dk.looseStart([{pinned:true},{pinned:false},{pinned:true}]),-1);
eq('wheel goes on from the focused window',[1,-1].map(d=>Dk.cycleWindow([{activated:true},{activated:false},{activated:false}],1,d)),[1,2]);
eq('unread by name or icon',Dk.unreadFor(['signal','Signal'],[{app:'Signal',icon:''},{app:'x',icon:'signal'},{app:'Mail',icon:''}]),2);
eq('dock shrinks to fit',Dk.fitIcon(44,1000,40,8)<44&&Dk.fitIcon(44,1000,5,8)===44,true);
eq('files only to apps that take them',[Dk.commandWith({command:['a'],execString:'a %U'},['/f']),Dk.commandWith({command:['a'],execString:'a'},['/f'])],[['a','/f'],null]);

// Night shading on the globe, compared point by point with the real terminator.
const Gl=load('plugins/world-clock/GlobeModel.js');
const inside=(poly,x,y)=>{let c=false;for(let i=0,j=poly.length-1;i<poly.length;j=i++){const a=poly[i],b=poly[j];if((a.y>y)!==(b.y>y)&&x<(b.x-a.x)*(y-a.y)/(b.y-a.y)+a.x)c=!c}return c};
let worst=0;const R=Math.PI/180;
for(let n=0;n<60;n++){const sub={lat:-23+n*47%47,lon:n*37%360-180},spin=n*71%360-180,vlat=n*13%80-40,p=Gl.nightPolygon(sub,spin,vlat,100);
 const bz=Gl.viewBasis(spin,vlat),v=[Math.cos(sub.lat*R)*Math.cos(sub.lon*R),Math.cos(sub.lat*R)*Math.sin(sub.lon*R),Math.sin(sub.lat*R)];let bad=0,all=0;
 for(let x=-95;x<=95;x+=10)for(let y=-95;y<=95;y+=10){if(x*x+y*y>94*94)continue;const a=x/100,b=-y/100,c=Math.sqrt(1-a*a-b*b),q=[0,1,2].map(k=>bz.right[k]*a+bz.up[k]*b+bz.v[k]*c),sun=q[0]*v[0]+q[1]*v[1]+q[2]*v[2];if(Math.abs(sun+0.0145)<0.03)continue;all++;if(inside(p,x,y)!==(sun<-0.0145))bad++}
 worst=Math.max(worst,bad/all)}
eq('globe night side',worst<0.01,true);
process.exit(failed?1:0);
