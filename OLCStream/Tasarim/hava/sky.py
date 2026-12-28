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
def save(im,n):
    im=np.clip(im,0,1); # yazı için sol alt hafif koyulur
    s=im.shape[1];y,x=np.mgrid[0:s,0:s]/s
    im=im*(1-.46*np.clip(y*1.7-.45,0,1)*(1-.35*x))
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
    return im*(1-e*np.clip(lit*3,0,1)*.9)+np.array([1,.96,.86])[:,None,None]*v*1.15+halo*np.array([.55,.65,.95])[:,None,None]*(1-e)
S=(.45,.75,.75)
def make(k):
    if k=='acik-gunduz':
        im=grad((.10,.33,.80),(.42,.72,1.05));glow(im,.8,.16,.055,(3.2,2.9,2.1),3);glow(im,.8,.16,.22,(.55,.42,.2),2);save(up(over(im,[*clouds(.40,S,(1.7,1.6,1.45),(.45,.55,.7),seed=3)])),k)
    if k=='acik-gece':
        im=up(grad((.015,.025,.085),(.09,.13,.30)));save(moon(star(im)),k)
    if k=='parcali-gunduz':
        im=grad((.12,.36,.80),(.45,.72,1.0));glow(im,.8,.13,.05,(3,2.7,2),3);glow(im,.8,.13,.2,(.5,.4,.2));save(up(over(im,clouds(.50,S,(1.9,1.8,1.6),(.42,.50,.62),seed=6))),k)
    if k=='parcali-gece':
        im=moon(star(up(grad((.015,.025,.085),(.08,.12,.27)))));c=clouds(.49,S,(.22,.25,.38),(.045,.06,.115),seed=6);a=zoom(c[1],900/W,order=1);save(im*(1-a)+up(c[0])*a,k)
    if k=='bulutlu-gunduz': save(up(over(grad((.42,.50,.60),(.62,.68,.74)),clouds(.66,S,(.95,.95,.95),(.28,.33,.40),seed=5))),k)
    if k=='bulutlu-gece': save(up(over(grad((.04,.05,.09),(.09,.11,.16)),clouds(.66,S,(.20,.23,.32),(.045,.055,.09),seed=5))),k)
    if k.startswith('yagmur'):
        n=k.endswith('gece');q=.33 if n else 1
        im=up(over(grad((.16*q,.21*q,.28*q),(.30*q,.37*q,.44*q)),clouds(.70,S,(.42*q,.46*q,.52*q),(.11*q,.14*q,.18*q),seed=9)))
        for n_,L,w,o,s in((900,38,1,.32,1),(260,80,2,.42,2),(40,150,4,.30,3)):
            m=streaks(900,n_,L,w,o,s);m=gaussian_filter(m,1.6) if w==4 else m
            im=im+m*np.array([.75,.85,1.])[:,None,None]*(1 if q==1 else .75)
        save(im,k)
    if k.startswith('kar'):
        n=k.endswith('gece');q=.3 if n else 1
        im=up(over(grad((.42*q,.52*q,.66*q),(.66*q,.75*q,.86*q)),clouds(.66,S,(.62*q,.68*q,.78*q),(.30*q,.36*q,.46*q),seed=4)))
        for c,a,b,o,bl,s in((700,.8,1.8,.75,.5,1),(170,2,4,.85,1.0,2),(36,6,12,.55,3.5,3),(9,16,28,.32,8,4)): im=im+(1-im)*flakes(900,c,a,b,o,bl,s)
        save(im,k)
    if k.startswith('sis'):
        q=.3 if k.endswith('gece') else 1
        im=up(grad((.38*q,.43*q,.48*q),(.60*q,.64*q,.67*q)));y,x=np.mgrid[0:900,0:900]/900
        f=noise(np.stack([x*2,y*5,x*0+.3]).reshape(3,-1),.3).reshape(900,900);f=gaussian_filter(f,(5,16));save(im*(.72+.65*f),k)
    if k=='firtina':
        im=up(over(grad((.07,.06,.13),(.17,.14,.27)),clouds(.71,S,(.26,.24,.40),(.05,.045,.09),seed=12)))
        from PIL import ImageDraw
        r=np.random.default_rng(21);m=Image.new('L',(1800,1800));d=ImageDraw.Draw(m)
        def bolt(x,y,x2,y2,w,dep):
            P=[(x,y)];n=26
            for i in range(1,n+1): P.append((x+(x2-x)*i/n+r.normal(0,18),y+(y2-y)*i/n+r.normal(0,7)))
            d.line(P,fill=255,width=w,joint='curve')
            if dep:
                for i in r.choice(np.arange(5,22),4,replace=False): bolt(*P[i],P[i][0]+r.normal(0,190),P[i][1]+r.uniform(150,420),max(1,w//3),dep-1)
        bolt(1330,120,1180,1500,9,2);m=np.asarray(m.resize((900,900),3))/255.
        g=np.array([.72,.66,1.])[:,None,None];im=im+g*(gaussian_filter(m,46)*3.2+gaussian_filter(m,9)*1.5)+gaussian_filter(m,.7)*1.1
        im=im+streaks(900,700,42,1,.28,1)*.8+streaks(900,150,90,2,.32,2)*.8;save(im,k)
ALL='acik-gunduz acik-gece parcali-gunduz parcali-gece bulutlu-gunduz bulutlu-gece yagmur-gunduz yagmur-gece kar-gunduz kar-gece sis-gunduz sis-gece firtina'.split()
if __name__=='__main__':
    from multiprocessing import Pool
    with Pool() as p:p.map(make,sys.argv[1:] or ALL,chunksize=1)
