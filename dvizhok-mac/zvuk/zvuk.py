# Весь звук ролика синтезируется с нуля: музыка, море, грохот, клавиши, птицы, стекло. Ни одного сэмпла.
# Запуск: python3 zvuk.py (нужны numpy и scipy). Моменты нажатий берёт у собранного движка, без него считает по сетке «Создай мир».
import numpy as np, math, sys, os, wave, json, subprocess
from scipy.signal import butter, sosfilt, fftconvolve, sosfiltfilt
DIR=os.path.dirname(os.path.abspath(__file__)); MIR=os.path.join(DIR,'..','engine','mir')
if os.path.exists(MIR): KL=json.loads(subprocess.run([MIR,'klavishi'],capture_output=True,text=True,check=True).stdout)
else: KL={'zapros':[0.62+0.116*k for k in range(10)],'enter':2.12,'zapros2':[15.6+k*0.058+(0.20 if k>5 else 0) for k in range(27)],'titr':10,'geroy':True,'povorot':17.75,'titr_s':20.1,'konec':22.6} # без движка: времена «Создай мир», впиши свои
TT,TC,END=KL['povorot'],KL['titr_s'],KL['konec'] # герой повернулся, чёрный экран, конец
SR=48000; n=int(SR*END); rng=np.random.default_rng(56)
def buf(): return np.zeros((n,2))
def at(b,t,x,g=1,pan=0.0):
    i=int(t*SR); x=np.asarray(x); 
    if x.ndim==1: x=np.stack([x*math.cos((pan+1)*math.pi/4)*1.414,x*math.sin((pan+1)*math.pi/4)*1.414],1)
    if i<0: x=x[-i:]; i=0
    m=min(len(x),n-i)
    if m>0: b[i:i+m]+=x[:m]*g
def filt(x,lo=None,hi=None,o=2):
    if lo and hi: s=butter(o,[lo,hi],'bandpass',fs=SR,output='sos')
    elif lo: s=butter(o,lo,'highpass',fs=SR,output='sos')
    else: s=butter(o,hi,'lowpass',fs=SR,output='sos')
    return sosfilt(s,x,axis=0)
def T(d): return np.arange(int(d*SR))/SR
def env(x,pts): t=np.arange(len(x))/SR; e=np.interp(t,[p[0] for p in pts],[p[1] for p in pts]); return x*(e[:,None] if x.ndim>1 else e)
def noise(d,ch=1): return rng.standard_normal((int(d*SR),ch)) if ch>1 else rng.standard_normal(int(d*SR))
def hz(m): return 440*2**((m-69)/12)
def var_lp(x,fc): # меняющийся срез: смешивание банка фильтров
    fs=[90,180,360,720,1440,2880,5760,11520]; bank=[filt(x,hi=f) for f in fs]+[x]; q=np.clip(np.log2(np.maximum(fc,60)/90),0,8); out=np.zeros_like(x)
    for k,bk in enumerate(bank):
        w=np.clip(1-np.abs(q-k),0,1); out+=bk*(w[:,None] if x.ndim>1 else w)
    return out
# ---------- шины ----------
music,world,room,fx=buf(),buf(),buf(),buf()
# ---------- клавиши ----------
def key(big=False,soft=1.0):
    d=0.16 if not big else 0.30; t=T(d); f=rng.uniform(0.94,1.06)
    c=filt(noise(d),1800*f,7500)*np.exp(-t*420)*0.9; b=filt(noise(d),260*f,1500)*np.exp(-t*85)*0.8
    th=np.sin(2*np.pi*(150*f if not big else 92)*t+2*np.exp(-t*60))*np.exp(-t*(48 if not big else 22))*(0.55 if not big else 1.1)
    up=np.zeros_like(t); i=int((0.062+rng.uniform(0,.012))*SR); m=len(t)-i; up[i:]=filt(noise(m/SR+0.001)[:m],2500,8000)*np.exp(-t[:m]*520)*0.28
    return (c+b+th+up)*0.5*soft
K1=KL['zapros']; ENTER=KL['enter']
for i,k in enumerate(K1): at(fx,k-0.006,key(),0.62,-0.25+0.05*i)
at(fx,ENTER-0.008,key(True),1.15,0.12)
K2=KL['zapros2']
for i,k in enumerate(K2): at(fx,k-0.006,filt(key(),hi=5200),0.40*(0.8+0.4*rng.random()),0.25+0.01*i)
at(fx,K2[-1]+0.20,filt(key(True),hi=5000),0.55,0.3)
# ---------- гул комнаты ----------
d=END; hum=filt(noise(d,2),40,240)*0.010+filt(noise(d,2),2000,9000)*0.0011; hum+=(np.sin(2*np.pi*50*T(d))*0.004+np.sin(2*np.pi*100*T(d))*0.0022)[:,None]
room+=env(hum[:n],[(0,0),(0.25,1),(2.3,1),(2.9,0),(12.4,0),(14.5,1),(TC-0.02,1),(TC+0.02,0.0),(END,0)])
# ---------- нырок в курсор ----------
d=0.98; t=T(d); f=80*(1+9*(t/d)**3); ris=np.sin(2*np.pi*np.cumsum(f)/SR)*0.30*(t/d)**2; ws=var_lp(noise(d,2),200*2**(5.5*(t/d)**1.6)); r2=np.sin(2*np.pi*np.cumsum(f*1.5)/SR)*0.13*(t/d)**2; at(fx,2.02,(ris+r2)[:,None]*0.9*((t/d)**1.6)[:,None]*np.ones((1,2)))
def boom(f0=95,f1=31,d=3.0,k=1.0): t=T(d); f=f1+(f0-f1)*np.exp(-t*7); s=np.sin(2*np.pi*np.cumsum(f)/SR)*np.exp(-t*2.7); c=filt(noise(d),hi=900)*np.exp(-t*16)*0.7; return np.tanh((s*1.1+c)*1.5)*k
at(fx,2.92,boom(),0.44); sh=filt(noise(2.6,2),5000)*np.exp(-T(2.6)*2.1)[:,None]; at(fx,2.92,sh,0.055)
# ---------- море и ветер ----------
d=10.4; t=T(d); sea=np.zeros((len(t),2))
for ch in range(2):
    a=filt(noise(d),hi=520)*0.55; b=filt(noise(d),500,3800)
    sw=0.5+0.5*np.sin(2*np.pi*t/2.7+ch*0.9)*np.sin(2*np.pi*t/4.3+ch*1.7+1); sw2=np.clip(np.sin(2*np.pi*t/3.4+ch*0.7),0,1)**2
    sea[:,ch]=a*(0.55+0.6*sw)+b*(0.07+0.17*sw2)
wind=np.stack([filt(noise(d),320,900)*(0.5+0.5*np.sin(2*np.pi*t/5.1+c)) for c in (0,1.2)],1)*0.10
at(world,2.85,env(sea*0.42+wind,[(0,0),(0.12,1),(2,0.95),(4.8,0.75),(7.2,0.42),(9.4,0.34),(10.4,0.2)]),1.05)
# ---------- горы ----------
d=4.6; t=T(d); br=np.cumsum(rng.standard_normal((len(t),2)),0); br=filt(br,24,120); br/=np.abs(br).max(); cr=np.zeros((len(t),2))
for k in range(70):
    q=rng.uniform(0.15,3.3); dd=rng.uniform(0.05,0.32); x=filt(noise(dd),rng.uniform(70,300),rng.uniform(600,2400))*np.exp(-T(dd)*rng.uniform(14,45)); i=int(q*SR); p=rng.uniform(0.15,0.85); m=min(len(x),len(t)-i); cr[i:i+m,0]+=x[:m]*(1-p); cr[i:i+m,1]+=x[:m]*p
trem=0.7+0.3*np.sin(2*np.pi*11*t+3*np.sin(2*np.pi*1.7*t)); e=np.interp(t,[0,0.35,1.2,2.6,3.6,4.6],[0,0.75,1,0.75,0.22,0]); at(world,4.75,(br*trem[:,None]*0.42+cr*0.34)*e[:,None],0.80)
wf=filt(noise(d,2),700,6500)*np.interp(t,[0,0.8,1.6,2.9,4.2],[0,0.55,1,0.5,0])[:,None]; at(world,4.9,wf,0.075)
# ---------- лес: хлопки роста, листва, птицы ----------
SC=[62,64,66,69,71,74,76,78,81,83,86,88,90,93]
for k in range(150):
    u=(k+rng.random())/150; q=7.95+2.05*u**0.9; mid=SC[min(len(SC)-1,int(u*10+rng.integers(0,4)))]+12; f=hz(mid)*rng.uniform(.997,1.003); d=0.22; t=T(d); x=(np.sin(2*np.pi*f*t*(1+0.05*np.exp(-t*90)))*np.exp(-t*26)+0.35*np.sin(2*np.pi*f*2.76*t)*np.exp(-t*60)); x+=filt(noise(d),900,4200)*np.exp(-t*70)*0.35; at(world,q,x,0.034*rng.uniform(.5,1.2),rng.uniform(-.85,.85))
d=4.2; t=T(d); rust=filt(noise(d,2),1700,7800)*(0.35+0.65*np.clip(np.interp(t,np.arange(0,d+.1,.09),rng.random(len(np.arange(0,d+.1,.09)))),0,1))[:,None]; at(world,7.95,env(rust,[(0,0),(0.6,1),(1.8,0.8),(3,0.35),(4.2,0)]),0.030)
def chirp(f0,f1,d,vib=0): t=T(d); f=np.linspace(f0,f1,len(t))+vib*np.sin(2*np.pi*28*t); return np.sin(2*np.pi*np.cumsum(f)/SR)*np.sin(np.pi*t/d)**1.4
for (q,p) in [(9.35,-.6),(9.62,.5),(9.95,-.2),(10.25,.7),(10.62,-.7),(10.95,.2),(11.35,.6)]:
    b=rng.uniform(2900,4300)
    for j in range(rng.integers(3,6)): at(world,q+j*0.085,chirp(b*rng.uniform(.92,1.1),b*rng.uniform(.8,1.25),0.062,180),0.040,p)
for (q,p) in [(9.9,-.4),(10.45,.35),(11.1,-.1)]: # чайки
    for j in range(2):
        t=T(0.30); f=1500-420*(t/0.30)**1.3+60*np.sin(2*np.pi*9*t); x=(np.sin(2*np.pi*np.cumsum(f)/SR)+0.5*np.sin(4*np.pi*np.cumsum(f)/SR))*np.sin(np.pi*t/0.30)**0.8; at(world,q+j*0.36,x,0.020,p)
# маяк
t=T(0.7); at(world,9.36,np.sin(2*np.pi*np.cumsum(170+420*np.clip(t/0.45,0,1)**2)/SR)*np.exp(-((t-0.32)/0.2)**2),0.10,-0.3)
def bell(m,d=2.8,br=1.0): t=T(d); f=hz(m); return sum(a*np.sin(2*np.pi*f*r*t+i)*np.exp(-t*k) for i,(r,a,k) in enumerate([(1,1,1.6),(2.0,.55*br,2.4),(2.99,.30*br,3.8),(4.21,.20*br,5.6),(5.43,.12*br,8)]))
at(world,10.05,bell(86),0.050,-0.3)
for k in range(3): at(world,10.35+0.3375+k*1.35,bell(81,1.6,.4),0.018,-0.2)
# ---------- отъезд и стекло ----------
d=1.75; t=T(d); w=var_lp(noise(d,2),260*2**(3.6*np.sin(np.pi*t/d)**1.2)); pass
def glass(f,d=2.6): t=T(d); return sum(a*np.sin(2*np.pi*f*r*t+i*1.3)*np.exp(-t*k) for i,(r,a,k) in enumerate([(1,1,1.7),(1.004,.7,1.9),(2.32,.65,2.8),(4.25,.42,4.5),(6.63,.25,8),(9.38,.14,13)]))
at(fx,12.34,glass(1174.66),0.085,-0.15); at(fx,12.34,filt(noise(.05),3000)*np.exp(-T(.05)*160),0.12); at(fx,12.42,glass(1760,2.0),0.030,.3)
# ---------- герой: шаги, моргание, вздох ----------
def thump(f=190,g=1): t=T(0.11); return (np.sin(2*np.pi*f*t+1.5*np.exp(-t*70))*np.exp(-t*46)+filt(noise(.11),500,2600)*np.exp(-t*95)*0.35)*g
if KL['geroy']:
    for k in range(6): at(fx,TT+0.13+k*0.185,thump(205+rng.uniform(-18,18)+(12 if k%2 else 0)),0.26*(0.75+0.25*(k%2)),0.35)
    for q,m in [(1.50,88),(1.78,88)]:
        t=T(0.16); at(fx,TT+q-0.02,(np.sin(2*np.pi*hz(m)*t*(1+.10*np.exp(-t*120)))*np.exp(-t*42)+0.3*np.sin(2*np.pi*hz(m)*2.7*t)*np.exp(-t*90)),0.16,0.3)
    t=T(0.5); at(fx,TT+1.98,np.sin(2*np.pi*np.cumsum(330-120*(t/0.5))/SR)*np.sin(np.pi*t/0.5)**1.2,0.045,0.3) # вздох
# ---------- музыка ----------
B=0.7; T0=2.9; b=lambda k:T0+k*B
def strings(m,d,att=0.6,rel=1.0,bright=1.0):
    L=d+rel; t=T(L); out=np.zeros((len(t),2)); f=hz(m)
    for k in range(9):
        dt=(k-4)*0.0021+rng.uniform(-.0005,.0005); vib=0.0024*np.sin(2*np.pi*(5.1+0.25*k)*t+k)*np.clip(t/0.8,0,1); ph=np.cumsum(f*(1+dt+vib))/SR+rng.random(); s=2*(ph%1)-1; p=k/8; out[:,0]+=s*(1-p*.8); out[:,1]+=s*(.2+p*.8)
    out=filt(out,hi=min(9000,(900+f*2.4)*bright),o=2); e=np.clip(t/att,0,1)**1.4*np.clip((L-t)/rel,0,1)**1.5; return out*e[:,None]/6
def choir(m,d,att=0.8,rel=1.3):
    s=strings(m,d,att,rel,3.0); return filt(s,560,820,1)*1.2+filt(s,1000,1300,1)*0.8+filt(s,2600,3100,1)*0.35
def pluck(m,d=1.9): t=T(d); f=hz(m); return sum(a*np.sin(2*np.pi*f*h*t*(1+0.00035*h*h))*np.exp(-t*(1.9+1.15*h)) for h,a in [(1,1),(2,.5),(3,.28),(4,.14),(5,.08),(6,.04)])*np.minimum(1,t/0.003)
CH=[(0,3,[38,50,57,62,66],.50),(3,5,[35,47,54,62,66],.72),(5,7,[31,43,55,62,67,71],.82),(7,9,[38,50,57,66,69,74],.62),(9,10.5,[33,45,57,64,69,73],.66),(10.5,12,[35,47,59,62,66,74],.72),(12,13.5,[31,43,59,62,67,74,79],1.0),(13.5,15,[26,38,50,57,66,69,74,81],1.30),(15,16.5,[33,45,57,64,69,73,81],1.0),(16.5,18,[31,43,55,62,67,71,74],.74)]
for (x,y,ns,g) in CH:
    for m in ns:
        at(music,b(x)-0.10,strings(m,(y-x)*B,0.30 if x>=12 else 0.55,1.0,1.5+0.8*(g>0.9)),0.105*g*(0.62 if m<45 else 0.95 if m<72 else .85))
        if 54<=m<=76 and x>=5: at(music,b(x)-0.05,choir(m,(y-x)*B,0.5),0.10*g)
for m in [26,38,50,57,62,66]: at(music,b(18),strings(m,0.55,0.25,2.0,.8),0.045)
at(music,b(18),pluck(62,3)+pluck(69,3)*.7+pluck(74,3)*.6,0.10)
# арпеджио: с ростом леса, шестнадцатые
AR={7:[62,66,69,74,78,74,69,66],9:[61,64,69,73,76,73,69,64],10.5:[62,66,71,74,78,74,71,66],12:[62,67,71,74,79,74,71,67],13.5:[62,66,69,74,78,81,78,74],15:[61,64,69,73,76,81,76,73],16.5:[62,67,71,74,79,74,71,67]}
ks=sorted(AR)
for i in range(int((18-7)*4)):
    k=7+i/4; c=[x for x in ks if x<=k][-1]; m=AR[c][int(round((k-c)*4))%8]; g=0.5+0.5*min(1,(k-7)/5); g*=1 if k<16.5 else 0.7; at(music,b(k),pluck(m+12),0.085*g*(1.15 if i%4==0 else .85),0.55*math.sin(i*1.9))
    if k>=12: at(music,b(k),pluck(m),0.040*g,-0.4*math.sin(i*1.3))
# бас и удары
for (x,y,ns,g) in CH:
    d=(y-x)*B+0.25; t=T(d); f=hz(ns[0]); at(music,b(x),np.tanh(1.4*(np.sin(2*np.pi*f*t)+.25*np.sin(4*np.pi*f*t)))*np.minimum(1,t/0.03)*np.clip((d-t)/0.25,0,1),0.045*g)
def taiko(g=1): t=T(1.5); f=52+62*np.exp(-t*24); return (np.sin(2*np.pi*np.cumsum(f)/SR)*np.exp(-t*4.2)+filt(noise(1.5),hi=700)*np.exp(-t*26)*.7)*g
for k,g in [(3,1.0),(4.5,.5),(5,.95),(6,.45),(6.5,.55),(7,.75),(9,.5),(10.5,.55),(12,.7),(12.5,.35),(12.75,.45),(13,.55),(13.25,.72),(13.5,1.35),(15,.8),(16.5,.6)]: at(music,b(k),taiko(),0.27*g)
cy=filt(noise(1.6,2),4500); t=T(1.6); at(music,b(13.5)-1.5,cy*((t/1.6)**3)[:,None],0.055); at(music,b(13.5),filt(noise(3.0,2),4200)*np.exp(-T(3.0)*1.5)[:,None],0.070)
# заставка
Q=TC
at(fx,Q,boom(90,48,0.8),0.20)
for i in range(KL['titr']): at(fx,Q+0.45+(i+1)*min(0.055,0.6/KL['titr'])-0.006,key(),0.42,-0.2+0.05*i)
for m,dl in [(50,0),(57,.02),(62,.05),(66,.09),(74,.14)]: at(music,Q+1.10+dl,pluck(m,1.6)*np.clip((1.6-T(1.6))/0.5,0,1),0.085)
# ---------- мир уходит под стекло: срез и громкость ----------
t=np.arange(n)/SR; fc=np.interp(t,[0,12.0,12.6,13.6,15.0],[14000,14000,1500,500,260]); g=np.interp(t,[0,11.9,12.6,14.0,15.4,16.2],[1,1,.55,.30,.10,0]); world=var_lp(world,fc)*g[:,None]
# ---------- зал ----------
def ir(d,k,lp,pre=.02): t=T(d); x=filt(rng.standard_normal((len(t),2)),hi=lp)*np.exp(-t*k)[:,None]; x[:int(pre*SR)]*=0.1; return x/np.sqrt((x**2).sum(0))
hall=ir(3.6,1.75,5200); small=ir(0.45,14,6500,.004)
def rev(x,h,w): return x+np.stack([fftconvolve(x[:,c],h[:,c])[:n] for c in (0,1)],1)*w
music=rev(filt(music,28),hall,0.55); world=rev(world,hall,0.10); fx=rev(fx,small,0.16)
music*=np.interp(t,[0,15.6,16.6,17.6,TC-0.01,TC,END],[1,1,.45,0,0,1,1])[:,None]
mix=music*1.0+world*0.95+room+fx
mix*=np.interp(t,[0,TC-0.015,TC,TC+0.001,END-0.5,END],[1,1,1,1,1,0])[:,None]
mix=filt(mix,30); mix=mix+0.35*filt(mix,2200)-0.22*filt(mix,hi=110); pk=np.abs(mix).max(); print('пик',round(float(pk),3))
mix=np.tanh(mix/pk*2.0)/np.tanh(2.0)*0.80
o=np.clip(mix*32767,-32768,32767).astype('<i2'); p=os.path.join(DIR,'zvuk.wav')
with wave.open(p,'wb') as f: f.setnchannels(2); f.setsampwidth(2); f.setframerate(SR); f.writeframes(o.tobytes())
print(p)
