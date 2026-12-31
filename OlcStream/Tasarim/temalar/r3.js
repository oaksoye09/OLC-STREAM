// Halka, play, hilal ve yıldızı zeminsiz (saydam) 3D çizer. İlk simgenin ışığını kullanır.
const {chromium}=require('playwright'),fs=require('fs');
const W=[1,.99,1.03],G=[1.15,.72,.16],K=[1.0,.2,.46];
const RK={turkuaz:[.03,.85,.82],lacivert:[.10,.22,.75],bordo:[.62,.03,.17],lila:[.80,.60,1.12],gumus:[.72,.74,.80],siyah:[.13,.13,.16]};
const C={...Object.fromEntries(Object.entries(RK).map(([k,c])=>['r-'+k,{ring:1,tri:[0,1],c}])),halka:{ring:1,tri:[0,1],c:W},pembe:{ring:1,tri:[0,1],c:K},
 ayplay:{ring:1,tri:[.185,.52],moon:[-.085,.345],c:W},ayyildiz:{moon:[-.172,.51],star:[.484,.262],c:W},hilal:{moon:[-.043,.605],tri:[.16,.8],c:G}};
(async()=>{const N=1024,b=await chromium.launch({args:['--use-gl=angle','--use-angle=swiftshader','--enable-unsafe-swiftshader']});
const p=await b.newPage({viewport:{width:N,height:N}});p.on('console',m=>console.log(m.text()));
await p.setContent(`<canvas id=c width=${N} height=${N}></canvas>`);
await p.evaluate(()=>{const c=document.getElementById('c'),g=c.getContext('webgl',{preserveDrawingBuffer:true,premultipliedAlpha:false,alpha:true});
const F=`precision highp float;uniform vec2 off,uT,uM,uS;uniform float uR;uniform vec3 uC;
float torus(vec3 p){vec2 q=vec2(length(p.xy)-.565,p.z);q=abs(q)-vec2(.055,.045);return length(max(q,0.))+min(max(q.x,q.y),0.)-.065;}
float tri(vec3 p){p.x+=.035;vec2 q=vec2(p.y,p.x);float k=1.7320508,s=.205;q.x=abs(q.x)-s;q.y+=s/k;if(q.x+k*q.y>0.)q=vec2(q.x-k*q.y,-k*q.x-q.y)/2.;q.x-=clamp(q.x,-2.*s,0.);
 float d=-length(q)*sign(q.y);float z=abs(p.z)-.17-.15*exp(-dot(p.xy,p.xy)*14.)*step(0.,p.z);vec2 w=vec2(d,z);return length(max(w,0.))+min(max(w.x,w.y),0.)-.095;}
float ext(float d,float z,float r){float h=.045+.75*clamp(-d,0.,.09);vec2 w=vec2(d+r,abs(z)-h);return length(max(w,0.))+min(max(w.x,w.y),0.)-r;}
float moon(vec3 q){vec2 p=q.xy;p.y=abs(p.y);float ra=1.,rb=.79,d=.27;float a=(ra*ra-rb*rb+d*d)/(2.*d),b=sqrt(max(ra*ra-a*a,0.));
 if(d*(p.x*b-p.y*a)>d*d*max(b-p.y,0.))return length(p-vec2(a,b));return max(length(p)-ra,-(length(p-vec2(d,0.))-rb));}
float star(vec2 p){p=vec2(p.y,-p.x);vec2 k1=vec2(.809017,-.587785),k2=vec2(-k1.x,k1.y);p.x=abs(p.x);p-=2.*max(dot(k1,p),0.)*k1;p-=2.*max(dot(k2,p),0.)*k2;p.x=abs(p.x);p.y-=1.;vec2 ba=.41*vec2(-k1.y,k1.x)-vec2(0.,1.);float h=clamp(dot(p,ba)/dot(ba,ba),0.,1.);return length(p-ba*h)*sign(p.y*ba.x-p.x*ba.y);}
vec2 map(vec3 p){vec2 r=vec2(9.,0.);float a;
 if(uR>0.){a=torus(p-vec3(0,0,.02));if(a<r.x)r=vec2(a,1.);}
 if(uM.y>0.){a=ext(moon(vec3((p.xy-vec2(uM.x,0.))/uM.y,p.z))*uM.y,p.z,.028);if(a<r.x)r=vec2(a,1.);}
 if(uS.y>0.){a=ext(star((p.xy-vec2(uS.x,0.))/uS.y)*uS.y,p.z,.02);if(a<r.x)r=vec2(a,1.);}
 if(uT.y>0.){a=tri((p-vec3(uT.x,-.035*uT.y,.16*uT.y))/uT.y)*uT.y;if(a<r.x)r=vec2(a,2.);}return r;}
vec3 nor(vec3 p){vec2 e=vec2(.0008,0);return normalize(vec3(map(p+e.xyy).x-map(p-e.xyy).x,map(p+e.yxy).x-map(p-e.yxy).x,map(p+e.yyx).x-map(p-e.yyx).x));}
float sh(vec3 o,vec3 l){float r=1.,t=.02;for(int i=0;i<50;i++){float h=map(o+l*t).x;r=min(r,4.5*h/t);t+=clamp(h,.01,.08);if(r<.002||t>2.)break;}return clamp(r,0.,1.);}
float ao(vec3 p,vec3 n){float o=0.,s=1.;for(int i=1;i<6;i++){float h=.035*float(i);o+=(h-map(p+n*h).x)*s;s*=.75;}return clamp(1.-2.*o,0.,1.);}
vec3 env(vec3 r){float a=smoothstep(.55,.95,dot(r,normalize(vec3(-.45,.75,.6))));float b=smoothstep(.86,.97,dot(r,normalize(vec3(.8,-.2,.55))));return vec3(1.)*a*.9+vec3(.75,.6,1.)*b*.35+mix(vec3(.12,.08,.2),vec3(.55,.48,.8),r.y*.5+.5)*.35;}
void main(){vec2 u=(gl_FragCoord.xy+off)/1024.*2.-1.;vec3 ro=vec3(.0,-.75,4.6),ta=vec3(0,-.02,0),f=normalize(ta-ro),ri=normalize(cross(f,vec3(0,1,0))),up=cross(ri,f);
 vec3 rd=normalize(f*4.6+ri*u.x+up*u.y);float t=3.;vec2 h;bool hit=false;for(int i=0;i<200;i++){h=map(ro+rd*t);if(h.x<.0005){hit=true;break;}t+=h.x*.65;if(t>6.5)break;}
 if(!hit){gl_FragColor=vec4(0.);return;}
 vec3 p=ro+rd*t,no=nor(p),l=normalize(vec3(-.5,.85,1.15)),base;float gl;
 if(h.y<1.5){base=uC;if(uC.z<.17&&uC.x>1.1)base=mix(vec3(1.05,.42,.06),vec3(1.25,.92,.3),clamp(p.y*.8+.5,0.,1.));gl=.75;}else{base=mix(vec3(1.12,.36,.05),vec3(1.2,.72,.16),clamp(p.y/uT.y*1.4+.5,0.,1.));gl=.95;}
 float d=max(dot(no,l),0.)*sh(p+no*.004,l),a=ao(p,no);vec3 hh=normalize(l-rd);
 vec3 c=base*(d*1.0*vec3(1.,.97,.93)+a*(.42+.14*no.y)*vec3(.84,.8,1.)+.10*max(-no.y,0.)*vec3(.6,.3,1.));float fr=pow(1.-max(dot(no,-rd),0.),4.);
 c+=env(reflect(rd,no))*(gl*(.35+.65*fr)+.25*fr)*a+pow(max(dot(no,hh),0.),140.)*gl*1.5*step(.01,d);
 c=c/(1.+max(c-.8,0.)*.6);gl_FragColor=vec4(pow(clamp(c,0.,1.),vec3(1./1.15)),1.);}`;
const S=(t,s)=>{const x=g.createShader(t);g.shaderSource(x,s);g.compileShader(x);if(!g.getShaderParameter(x,g.COMPILE_STATUS))console.log(g.getShaderInfoLog(x));return x};
const P=g.createProgram();g.attachShader(P,S(g.VERTEX_SHADER,'attribute vec2 p;void main(){gl_Position=vec4(p,0,1);}'));g.attachShader(P,S(g.FRAGMENT_SHADER,F));g.linkProgram(P);g.useProgram(P);
g.bindBuffer(g.ARRAY_BUFFER,g.createBuffer());g.bufferData(g.ARRAY_BUFFER,new Float32Array([-1,-1,3,-1,-1,3]),g.STATIC_DRAW);const A=g.getAttribLocation(P,'p');g.enableVertexAttribArray(A);g.vertexAttribPointer(A,2,g.FLOAT,false,0,0);
const U=n=>g.getUniformLocation(P,n);window.R=(k,x,y)=>{g.uniform2f(U('off'),x,y);g.uniform1f(U('uR'),k.ring||0);g.uniform2fv(U('uT'),k.tri||[0,0]);g.uniform2fv(U('uM'),k.moon||[0,0]);g.uniform2fv(U('uS'),k.star||[0,0]);g.uniform3fv(U('uC'),k.c);g.drawArrays(g.TRIANGLES,0,3);g.finish();return c.toDataURL('image/png')}});
for(const n of (process.argv[2]||Object.keys(C).join()).split(',')){let i=0;for(const [x,y] of [[-.375,-.125],[.125,-.375],[.375,.125],[-.125,.375]])fs.writeFileSync(`u/${n}-${i++}.png`,Buffer.from((await p.evaluate(([k,x,y])=>R(k,x,y),[C[n],x,y])).split(',')[1],'base64'))}
await b.close()})()
