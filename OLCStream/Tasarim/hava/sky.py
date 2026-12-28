import numpy as np,sys
from scipy.ndimage import map_coordinates,gaussian_filter,zoom
from PIL import Image
N=128;W=480
rng=np.random.default_rng(7)
def octave(f):
    g=rng.random((f,f,f)); return zoom(np.pad(g,2,mode='wrap'),N/f,order=1,mode='grid-wrap',grid_mode=True)[int(2*N/f):int(2*N/f)+N,int(2*N/f):int(2*N/f)+N,int(2*N/f):int(2*N/f)+N]
vol=sum(octave(f)*a for f,a in((4,.5),(8,.27),(16,.14),(32,.07),(64,.035)))
vol=gaussian_filter(vol,.6,mode='wrap');vol=(vol-vol.min())/np.ptp(vol)
def noise(p,s): return map_coordinates(vol,[(p[i]*s*N)%N for i in range(3)],order=1,mode='grid-wrap')
def clouds(cover,sun,suncol,amb,dens=9,seed=0,pitch=.38,base=1.2,top=2.5):
    y,x=np.mgrid[0:W,0:W];u=(x/W-.5)*1.15;v=(.5-y/W)*1.15+pitch
    d=np.stack([u,v,np.ones_like(u)]);d/=np.linalg.norm(d,axis=0)
    d=d.reshape(3,-1);up=np.maximum(d[1],.03)
    t0=base/up;t1=np.minimum(top/up,t0+7);n=56;dt=(t1-t0)/n
    off=np.random.default_rng(1).random(d.shape[1])
    T=np.ones(d.shape[1]);C=np.zeros((3,d.shape[1]));sun=np.array(sun,float);sun/=np.linalg.norm(sun)
    def density(p):
        h=np.clip((p[1]-base)/(top-base),0,1)
        q=p+np.array([[seed*1.7],[0],[seed*2.3]])
        b=noise(q,.17)*.72+noise(q,.55)*.28
        return np.clip(b-(1-cover)-.22*h**1.5-.12*np.clip(.12-h,0,1)/.12,0,1)*dens
    cos=(d*sun[:,None]).sum(0);g=.55;ph=(1-g*g)/(1+g*g-2*g*cos)**1.5*.28+.55
    for i in range(n):
        live=T>.01
        if not live.any():break
        p=d[:,live]*(t0+(i+off)*dt)[live];r=density(p);
        if r.max()<=0: continue
        tau=np.zeros_like(r)
        for k in(.12,.3,.6,1.0): tau+=density(p+sun[:,None]*k)*.3
        light=np.exp(-tau*1.1)*.8+np.exp(-tau*.25)*.25
        h=np.clip((p[1]-base)/(top-base),0,1)
        col=np.array(suncol)[:,None]*light*ph[live]+np.array(amb)[:,None]*(.55+.45*h)
        a=1-np.exp(-r*dt[live]*2.2)
        C[:,live]+=T[live]*a*col;T[live]*=1-a
    far=np.clip((up-.05)/.16,0,1)
    A=(1-T)*far;return (C/np.maximum(1-T,1e-4)).reshape(3,W,W),A.reshape(W,W)
def grad(a,b,m=1.0):
    y=np.linspace(0,1,W)[:,None]**m;return np.stack([np.broadcast_to(p*(1-y)+q*y,(W,W)) for p,q in zip(a,b)]).copy()
Y,X=np.mgrid[0:W,0:W]/W
def glow(im,x,y,r,c,p=2): 
    f=1/(1+(np.hypot(X-x,Y-y)/r)**p)
    for i in range(3): im[i]+=f*c[i]
def over(im,cl): return im*(1-cl[1])+cl[0]*cl[1]
def up(im,s=900): 
    im=np.clip(1-np.exp(-im*1.35),0,1)**(1/1.12)
    return np.stack([zoom(c,s/W,order=3) for c in im])
def streaks(s,n,L,w,o,seed,slant=.16):
    from PIL import ImageDraw
    r=np.random.default_rng(seed);m=Image.new('L',(s*2,s*2));dr=ImageDraw.Draw(m)
    for _ in range(n):
        x,y=r.random(2)*s*2;l=L*(.6+.8*r.random())*2;dr.line([(x,y),(x-l*slant,y+l)],fill=int(255*o*(.4+.6*r.random())),width=w)
    return gaussian_filter(np.asarray(m.resize((s,s),3))/255.,(1.2,.5))
def flakes(s,n,r0,r1,o,blur,seed):
    from PIL import ImageDraw
    r=np.random.default_rng(seed);m=Image.new('L',(s*2,s*2));dr=ImageDraw.Draw(m)
    for _ in range(n):
        x,y=r.random(2)*s*2;q=(r0+(r1-r0)*r.random())*2;dr.ellipse([x-q,y-q*1.1,x+q,y+q*1.1],fill=int(255*o*(.5+.5*r.random())))
    return gaussian_filter(np.asarray(m.resize((s,s),3))/255.,blur)
def save(im,n,shade=.46):
    im=np.clip(im,0,1); # yazı için sol alt hafif koyulur
    s=im.shape[1];y,x=np.mgrid[0:s,0:s]/s
    im=im*(1-shade*np.clip(y*1.7-.45,0,1)*(1-.35*x))
    im=im+np.random.default_rng(3).normal(0,.006,im.shape)
    Image.fromarray((np.clip(im,0,1).transpose(1,2,0)*255).astype('uint8')).save(f'{n}.jpg',quality=86)
def star(im):
    r=np.random.default_rng(5);s=im.shape[1];m=np.zeros((s,s))
    for _ in range(420): m[r.integers(s),r.integers(s)]=r.random()**5*9+.5
    m=gaussian_filter(m,.8)*3;return im+m*np.array([.9,.95,1.1])[:,None,None]
def moon(im,cx=.78,cy=.17,r=.085):
    s=im.shape[1];y,x=np.mgrid[0:s,0:s]/s;dx=(x-cx)/r;dy=(y-cy)/r;q=dx*dx+dy*dy
    z=np.sqrt(np.clip(1-q,0,1));lit=np.clip(dx*.95+dy*.25-z*.22,0,1)**.55
    p=np.stack([dx*.5+3,dy*.5+2,z*.5]);tex=.72+.45*noise(p.reshape(3,-1),.35).reshape(s,s)
    e=np.clip((1-np.sqrt(q))*r*s/1.5,0,1);v=lit*tex*e
    halo=.22/(1+(np.sqrt(q)/2.1)**2.4)
    im=im*(1-e)+gaussian_filter(im,(0,9,9))*e;mask=e*np.clip(lit*2.5,0,1) # karanlık yüzü gökyüzüne karışır
    return im*(1-mask*.9)+np.array([1,.96,.86])[:,None,None]*v*1.15+halo*np.array([.55,.65,.95])[:,None,None]*(1-mask)
S=(.45,.75,.75)
def c3(c): return np.array(c,float)[:,None,None]
def vivid(im,sat=1.35,tint=(1,1,1)):
    im=im*c3(tint);g=(im*c3((.3,.59,.11))).sum(0);return np.clip(g+(im-g)*sat,0,None)
def lines(pts,s=900): # (noktalar, kalınlık, güç)
    from PIL import ImageDraw
    m=np.zeros((s,s))
    for P,w,o in pts:
        q=Image.new('L',(s*2,s*2));ImageDraw.Draw(q).line([(float(a)*2,float(b)*2) for a,b in P],fill=255,width=int(w*2),joint='curve')
        m=np.maximum(m,np.asarray(q.resize((s,s),3))/255.*o)
    return m
def gusts(seed,n=6,s=900): # uçları kıvrılan rüzgâr çizgileri
    r=np.random.default_rng(seed);out=np.zeros((s,s))
    from PIL import ImageDraw
    for k in range(n):
        x0=r.uniform(-.1,.35);y0=.10+.62*k/n+r.uniform(-.03,.03);L=r.uniform(.40,.62);t=np.linspace(0,1,90)
        x=x0+L*t;y=y0+.018*np.sin(t*5+k)
        R=r.uniform(.035,.06);a=np.linspace(0,1.55*np.pi,70);R_=R*(1-.35*a/a[-1])
        x=np.r_[x,x[-1]+R_*np.sin(a)];y=np.r_[y,y[-1]-R+R_*np.cos(a)]
        q=Image.new('L',(s*2,s*2));d=ImageDraw.Draw(q);N_=len(x)
        for j in range(N_-1):
            f=np.sin(np.pi*min(1,(j+1)/N_*1.02))**.7;d.line([(x[j]*s*2,y[j]*s*2),(x[j+1]*s*2,y[j+1]*s*2)],fill=int(255*f),width=max(2,int(9*f)))
        out=np.maximum(out,np.asarray(q.resize((s,s),3))/255.)
    return out
def leaves(im,seed,n=9,s=900):
    from PIL import ImageDraw
    r=np.random.default_rng(seed)
    for _ in range(n):
        x,y=r.uniform(.25,.97)*s,r.uniform(.08,.75)*s;L=r.uniform(13,26);a=r.uniform(-.7,.5);w=r.uniform(.25,.5)
        t=np.linspace(0,np.pi,24);P=np.r_[np.c_[-np.cos(t)*L,np.sin(t)*L*w],np.c_[np.cos(t)*L,-np.sin(t)*L*w]]
        R=np.array([[np.cos(a),-np.sin(a)],[np.sin(a),np.cos(a)]]);P=P@R.T+[x,y]
        m=Image.new('L',(s*2,s*2));ImageDraw.Draw(m).polygon([(p[0]*2,p[1]*2) for p in P],fill=255)
        m=np.asarray(m.resize((s,s),3))/255.;m=gaussian_filter(m,r.choice([.4,1.2]));c=[(.95,.62,.12),(.90,.38,.10),(.55,.72,.16)][r.integers(3)]
        im=im*(1-m)+c3(c)*m
    return im
def drops(im,n,seed,lo=5,hi=19): # camdaki damlalar: arkadaki görüntü ters döner
    r=np.random.default_rng(seed);s=im.shape[1];src=gaussian_filter(im,(0,2,2));Y_,X_=np.mgrid[0:s,0:s]
    for _ in range(n):
        R=lo+(hi-lo)*r.random()**2.5;cx,cy=r.uniform(0,s,2);x0,x1,y0,y1=[int(np.clip(v,0,s)) for v in(cx-R*1.3,cx+R*1.3,cy-R*1.5,cy+R*1.5)]
        if x1-x0<4 or y1-y0<4: continue
        dx=(X_[y0:y1,x0:x1]-cx)/R;dy=(Y_[y0:y1,x0:x1]-cy)/(R*1.15);q=dx*dx+dy*dy;e=np.clip((1-np.sqrt(q))*R/1.5,0,1)
        sx=np.clip(cx-dx*R*4,0,s-1);sy=np.clip(cy-dy*R*5,0,s-1)
        z=np.sqrt(np.clip(1-q,0,1));shade=.72+.55*z-.35*np.clip(-dy,0,1)*(1-z);hl=np.exp(-((dx+.35)**2+(dy+.42)**2)/.035)
        for c in range(3):
            v=map_coordinates(src[c],[sy,sx],order=1)*shade*1.18+hl*.75;b=im[c,y0:y1,x0:x1];b[:]=b*(1-e)+v*e
    return im
def frost(seed,s=900): # kenarlardan büyüyen buz kristalleri
    from PIL import ImageDraw
    r=np.random.default_rng(seed);q=Image.new('L',(s*2,s*2));d=ImageDraw.Draw(q)
    def arm(x,y,a,l,w,dep):
        n=12
        for i in range(n):
            nx=x+np.cos(a)*l/n;ny=y+np.sin(a)*l/n;d.line([(x,y),(nx,ny)],fill=int(255*(1-.55*i/n)*(.62+.19*dep)),width=max(1,int(w*(1-.7*i/n))));x,y=nx,ny;a+=r.normal(0,.03)
            if dep and i>0:
                for sg in(-1,1): arm(x,y,a+sg*np.pi/3,l*.36*(1-i/n)*r.uniform(.6,1.15),w*.55,dep-1)
    for x,y,a in((1,0,2.3),(1,.0,2.75),(1,.0,1.85),(.62,0,1.75),(.35,0,1.3),(0,0,.75),(1,.42,3.0),(1,.68,3.5),(1,1,3.95),(1,1,4.35),(1,1,3.5),(.6,1,4.6),(0,.02,.3),(.82,0,1.55)): arm(x*s*2,y*s*2,a+r.normal(0,.08),r.uniform(560,900),9,2)
    return np.asarray(q.resize((s,s),3))/255.
def make(k):
    n=k.endswith('gece')
    if k=='acik-gunduz':
        im=vivid(up(grad((.03,.30,1.05),(.42,.95,1.55),.9)),1.12) # bulutsuz, parlak
        y,x=np.mgrid[0:900,0:900]/900;dx=x-.76;dy=y-.21;d=np.hypot(dx,dy);a=np.arctan2(dy,dx)
        ray=(.5+.5*np.cos(a*12+.4))**7*.75+(.5+.5*np.cos(a*31+1.7))**5*.35
        im=im+ray*np.exp(-d/.27)*c3((.95,.72,.30))*.75
        im=im+1/(1+(d/.21)**2)*c3((.80,.56,.14))+1/(1+(d/.105)**4)*c3((1.3,1.1,.45))+1/(1+(d/.082)**14)*c3((1.,1.,.9))
        for t,R,o in((.42,.030,.16),(.60,.052,.11),(.86,.022,.20),(1.10,.075,.08)): # mercek yansımaları
            q=np.hypot(x-(.76-t*.70),y-(.21+t*.62));im=im+(np.clip((R-q)*300,0,1)*(.45+.55*(q/R)))*o*c3((1.,.85,.55))
        save(im,k,.20)
    if k=='acik-gece':
        im=up(grad((.015,.025,.12),(.14,.13,.42)));save(moon(star(im)),k)
    if k=='parcali-gunduz':
        im=grad((.05,.32,.92),(.38,.74,1.2));glow(im,.8,.13,.05,(3.2,2.8,1.8),3);glow(im,.8,.13,.22,(.7,.45,.12));save(vivid(up(over(im,clouds(.50,S,(1.9,1.8,1.6),(.42,.52,.70),seed=6))),1.25),k)
    if k=='parcali-gece':
        im=moon(star(up(grad((.015,.025,.12),(.12,.12,.38)))));c=clouds(.49,S,(.26,.27,.48),(.05,.06,.15),seed=6);a=zoom(c[1],900/W,order=1);save(vivid(im*(1-a)+up(c[0])*a,1.2),k)
    if k in('dogum','batim'):
        d=k=='dogum'
        y=np.linspace(0,1,W);stops=[(.10,.22,.62),(.55,.42,.72),(1.25,.62,.55),(1.5,.95,.55)] if d else [(.10,.07,.36),(.48,.13,.46),(1.25,.32,.22),(1.7,.75,.20)]
        im=np.stack([np.broadcast_to(np.interp(y,[0,.32,.62,.80],[q[c] for q in stops])[:,None],(W,W)) for c in range(3)]).copy()
        glow(im,.76,.60,.055,(2.6,2.0,1.2),3);glow(im,.76,.60,.26,(.8,.40,.15),2)
        c=clouds(.49,(.45,.16,.95),(1.9,1.15,1.0) if d else (1.9,.75,.45),(.36,.30,.52) if d else (.26,.11,.34),seed=13 if d else 6);im=vivid(up(over(im,c)),1.15)
        Y9,X9=np.mgrid[0:900,0:900]/900;line=.80+.05*(noise(np.stack([X9[0]*1.3,X9[0]*0+(.9 if d else 2.4),X9[0]*0]),.5)-.5)*2;e=np.clip((Y9-line)*300,0,1);im=im*(1-e)+c3((.16,.13,.28) if d else (.12,.05,.18))*e
        save(im,k)
    if k.startswith('kapali'):
        q=.30 if n else 1;im=vivid(up(over(grad((.22*q,.32*q,.46*q),(.40*q,.52*q,.66*q)),clouds(.74,S,(.80*q,.86*q,.96*q),(.18*q,.26*q,.38*q),seed=2))),1.4);save(im,k)
    if k.startswith('bulutlu'):
        if n: im=up(over(grad((.04,.06,.14),(.10,.13,.24)),clouds(.62,S,(.22,.26,.42),(.045,.06,.13),seed=5)))
        else: im=up(over(grad((.16,.42,.80),(.45,.66,.92)),clouds(.62,S,(1.35,1.32,1.30),(.24,.36,.56),seed=5)))
        save(vivid(im,1.35),k)
    if k.startswith(('yagmur','saganak','sulukar','dolu')):
        q=.36 if n else 1;h=k.split('-')[0];cv,sd={'yagmur':(.68,15),'saganak':(.72,9),'sulukar':(.66,4),'dolu':(.70,12)}[h]
        lo,hi={'yagmur':((.07,.22,.42),(.16,.42,.62)),'saganak':((.03,.12,.30),(.08,.28,.48)),'sulukar':((.20,.36,.62),(.40,.60,.85)),'dolu':((.03,.20,.28),(.10,.42,.48))}[h]
        lit={'yagmur':(.50,.62,.80),'saganak':(.34,.46,.68),'sulukar':(.66,.78,.98),'dolu':(.46,.70,.74)}[h]
        im=vivid(up(over(grad([v*q for v in lo],[v*q for v in hi]),clouds(cv,S,[v*q for v in lit],[v*q*.75 for v in lo],seed=sd))),1.35)
        heavy={'yagmur':1,'saganak':1.9,'sulukar':.6,'dolu':.7}[h]
        for n_,L,w,o,sl in((900,38,1,.32,1),(260,80,2,.42,2),(40,150,4,.30,3)):
            m=streaks(900,int(n_*heavy),L,w,o,sl);m=gaussian_filter(m,1.6) if w==4 else m;im=im+m*c3((.70,.88,1.))*(.8 if n else 1)
        if h=='sulukar':
            for c,a,b,o,bl,sl in((260,1.2,2.4,.8,.5,1),(70,3,5,.85,1.0,2),(14,8,14,.5,4,3)): im=im+(1-np.clip(im,0,1))*flakes(900,c,a,b,o,bl,sl)
        if h=='dolu':
            r=np.random.default_rng(8)
            for R,cnt in((5,60),(10,26),(17,9)):
                for _ in range(cnt):
                    cx,cy=r.uniform(0,900,2);x0,x1,y0,y1=[int(np.clip(v,0,900)) for v in(cx-R-2,cx+R+2,cy-R-70,cy+R+2)]
                    if x1-x0<4 or y1-y0<4: continue
                    yy,xx=np.mgrid[y0:y1,x0:x1];dx=(xx-cx)/R;dy=(yy-cy)/R;qq=dx*dx+dy*dy;e=np.clip((1-np.sqrt(qq))*R/1.3,0,1);z=np.sqrt(np.clip(1-qq,0,1))
                    tail=np.exp(-(dx/.55)**2)*np.clip(1+dy*R/70,0,1)*(dy<0)*.22;v=np.clip(-dx*.4-dy*.55+z*.7,0,1)*.75+.25;hl=np.exp(-((dx+.35)**2+(dy+.4)**2)/.05)*.5
                    for c,t in enumerate((.86,.96,1.)):
                        b=im[c,y0:y1,x0:x1];b+=tail*(1-e);b[:]=b*(1-e)+(v*t+hl)*(.8 if n else 1)*e
        if h in('yagmur','saganak'): im=drops(np.clip(im,0,1),34 if h=='yagmur' else 80,4)
        save(im,k)
    if k.startswith('kar-'):
        q=.30 if n else 1
        im=vivid(up(over(grad((.22*q,.46*q,.86*q),(.56*q,.78*q,1.05*q)),clouds(.57,S,(.95*q,1.08*q,1.28*q),(.20*q,.42*q,.85*q),seed=4))),1.4)
        for c,a,b,o,bl,sl in((700,.8,1.8,.85,.5,1),(200,2,4,.95,.9,2),(40,6,12,.65,3.2,3),(9,16,28,.36,8,4)): im=im+(1-np.clip(im,0,1))*flakes(900,c,a,b,o,bl,sl)
        save(im,k)
    if k.startswith('tipi'):
        q=.34 if n else 1
        im=vivid(up(over(grad((.30*q,.50*q,.80*q),(.60*q,.76*q,.98*q)),clouds(.70,S,(.80*q,.88*q,1.0*q),(.30*q,.42*q,.62*q),seed=9))),1.3)
        x,y=np.meshgrid(np.arange(900)/900,np.arange(900)/900);f=noise(np.stack([x*.7+y*.25,(y-x*.22)*5,x*0+.7]).reshape(3,-1),.5).reshape(900,900);f=np.clip((f-.45)*3,0,1)
        im=im+(1-np.clip(im,0,1))*gaussian_filter(f,3)*.55*(.5 if n else 1)
        for c,L,w,o,sl in((1500,16,2,.55,1),(420,42,4,.62,2),(60,110,9,.40,3)):
            m=streaks(900,c,L,w,o,sl,slant=3.2);m=gaussian_filter(m,.5 if w<9 else 3);im=im+(1-np.clip(im,0,1))*m*1.3
        save(im,k)
    if k.startswith('buz'):
        im=grad((.02,.14,.42),(.10,.50,.85)) if not n else grad((.01,.04,.18),(.05,.17,.42));glow(im,.72,.2,.35,(.16,.30,.40) if not n else (.05,.09,.2));im=up(im)
        m=frost(6);im=im+gaussian_filter(m,9)*c3((.15,.45,.75))*.9+m*c3((.80,.95,1.))*(.95 if not n else .7);save(im,k)
    if k.startswith(('ruzgar','firtina')):
        st=k.startswith('firtina');q=.33 if n else 1
        if st: g_=grad((.05*q,.10*q,.24*q),(.14*q,.36*q,.50*q));c=clouds(.68,S,(.50*q,.58*q,.70*q),(.05*q,.11*q,.20*q),seed=17)
        else: g_=grad((.04*q,.34*q,.86*q),(.34*q,.80*q,1.15*q));c=clouds(.50,S,(1.8,1.75,1.65) if not n else (.20,.24,.42),(.36,.52,.74) if not n else (.05,.07,.17),seed=11);g_=g_ if not n else grad((.015,.03,.14),(.08,.14,.40))
        from scipy.ndimage import uniform_filter1d
        a=uniform_filter1d(uniform_filter1d(c[1],46,axis=1),30,axis=1);col=uniform_filter1d(uniform_filter1d(c[0]*c[1],46,axis=2),30,axis=2)/np.maximum(a,1e-3)
        im=vivid(up(over(g_,(col,a))),1.35);im=star(im) if n and not st else im
        if st:
            for n_,L,w,o,sl in((1500,46,2,.42,1),(330,100,3,.42,2),(40,170,6,.32,3)): im=im+gaussian_filter(streaks(900,n_,L,w,o,sl,slant=1.15),.4)*c3((.7,.88,1.))*(.75 if n else 1)
        m=gusts(5 if st else 3,5);im=im+(1-np.clip(im,0,1))*(m*(.6 if st else .85)+gaussian_filter(m,8)*.35)
        save(leaves(im,9,7) if not n else im,k)
    if k.startswith('sis'):
        q=.30 if n else 1
        im=up((grad((.34,.42,.90),(1.15,.82,.72),.8) if not n else grad((.07,.10,.30),(.20,.22,.42),.8)));y,x=np.mgrid[0:900,0:900]/900
        im=im+1/(1+(np.hypot(x-.74,y-.24)/.17)**2)*c3((.40,.30,.12) if not n else (.10,.11,.16))
        for t,(h,am,sc,col) in enumerate(((.40,.13,.9,(.56,.55,.80)),(.53,.12,1.3,(.38,.42,.70)),(.68,.10,1.8,(.20,.28,.52)))):
            line=h+am*(noise(np.stack([x[0]*sc+t*2.1,x[0]*0+t*1.3,x[0]*0+.4]),.45)-.5)*2+.012*(noise(np.stack([x[0]*9+t,x[0]*0+t,x[0]*0]),.6)-.5)
            edge=np.clip((y-line)*260,0,1);mist=np.clip((y-line)/.22,0,1)**.8;hill=c3(col)*(1-mist*.55)+c3((.92,.74,.78))*mist*.55;im=im*(1-edge)+hill*(.34 if n else 1)*edge
        f=noise(np.stack([x*2,y*5,x*0+.3]).reshape(3,-1),.3).reshape(900,900);f=gaussian_filter(f,(14,40));save(im*(.86+.28*f),k)
    if k.startswith('toz'):
        q=.32 if n else 1;im=grad((.62*q,.30*q,.08*q),(1.05*q,.62*q,.22*q));glow(im,.76,.2,.07,(1.6*q*q,1.2*q*q,.6*q*q),3);y,x=np.mgrid[0:W,0:W]/W
        f=noise(np.stack([x*1.6+y*.3,y*2.6,x*0+.2]).reshape(3,-1),.5).reshape(W,W);f=np.clip((f-.35)*2.4,0,1);im=im*(1-.6*f)+c3((.72*q,.40*q,.14*q))*.6*f
        im=up(im);im=im+streaks(900,500,26,2,.35,1,slant=4)*c3((1.,.8,.5))*.6;save(im,k)
    if k.startswith('simsek'):
        q=.6 if n else 1
        im=vivid(up(over(grad((.09*q,.05*q,.22*q),(.26*q,.15*q,.48*q)),clouds(.71,S,(.36*q,.28*q,.62*q),(.06*q,.04*q,.15*q),seed=12))),1.3)
        from PIL import ImageDraw
        r=np.random.default_rng(21);m=Image.new('L',(1800,1800));d=ImageDraw.Draw(m)
        def path(a,b,rough):
            P=[np.array(a,float),np.array(b,float)]
            for _ in range(6):
                Q=[P[0]]
                for p,q in zip(P,P[1:]):
                    v=q-p;Q+=[(p+q)/2+np.array([-v[1],v[0]])*r.normal(0,rough),q]
                P=Q
            return P
        def bolt(a,b,w,dep):
            P=path(a,b,.085)
            for k in range(len(P)-1): d.line([tuple(P[k]),tuple(P[k+1])],fill=255 if dep==2 else 150+40*dep,width=max(1,round(w*(1-.6*k/len(P)))))
            if dep:
                for f in ((.22,.42,.63) if dep==2 else (.5,)):
                    k=int(f*len(P));side=r.choice([-1,1]);l=(560 if dep==2 else 230)*r.uniform(.7,1.1)
                    bolt(P[k],P[k]+np.array([side*l*.62,l*.8]),max(2,w*.4),dep-1)
        bolt((1330,60),(1230,1420),9,2);m=np.asarray(m.resize((900,900),3))/255.
        g=np.array([.72,.66,1.])[:,None,None];im=im+g*(gaussian_filter(m,46)*3.2+gaussian_filter(m,9)*1.5)+gaussian_filter(m,.7)*1.1
        im=im+streaks(900,700,42,1,.28,1)*.8+streaks(900,150,90,2,.32,2)*.8;save(im,k)
NAMES='acik parcali bulutlu kapali ruzgar yagmur saganak simsek firtina kar tipi buz sulukar dolu sis toz'.split()
ALL=[f'{a}-{b}' for a in NAMES for b in('gunduz','gece')]+['dogum','batim']
if __name__=='__main__':
    from multiprocessing import Pool
    with Pool() as p:p.map(make,sys.argv[1:] or ALL,chunksize=1)
