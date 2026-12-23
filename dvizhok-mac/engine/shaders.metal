#include <metal_stdlib>
#include <metal_raytracing>
using namespace metal;
using namespace raytracing;
constant float PI = 3.14159265359f;
// ---------- общие данные кадра ----------
struct U { float4 v[96]; };
#define CAM0 0      // pos,tanHalf | right,aspect | up,aperture | fwd,focus
#define CAM1 4
#define SUN 8       // dir, angRadius
#define SUNE 9      // irradiance rgb, skyMix
#define TIM 10      // time, seed, W, H
#define WLD 11      // growT, oceanFade, glassMix, camInside
#define LPOS 12     // положение светила-сферы, радиус
#define LRAD 13     // radiance rgb, видимая яркость
#define MONC 14     // центр монитора, полуширина
#define MONX 15     // ось x, полувысота
#define MONY 16     // ось y, яркость
#define HAZE 17     // sigma0, высота, плотность облаков, время облаков
#define OCL 18      // размеры каскадов, chop
#define MISC 19     // lighthouse blink, ripple, bokeh, foamBoost
#define AMB 20      // комнатный эмбиент rgb, снег
#define RIM 21      // контровой прямоугольник центр, полуразмер
#define RIMC 22     // цвет, зима 0/1
#define GLB 23      // центр шара, внешний радиус
#define GRW 24      // точка старта роста xz, скорость, ширина
struct Vtx { packed_float3 n; float a; };
struct Proto { uint vtx, idx, mat, pad; };
enum { M_TERRAIN=0,M_OCEAN,M_CONIFER,M_LEAF,M_GRASS,M_ROCK,M_LHOUSE,M_LANTERN,M_GEROY,M_EYE,M_DESK,M_SCREEN,M_FRAME,M_LAMP,M_WOOD,M_BRASS,M_WALL,M_BIRD,M_CERAMIC,M_KEYS,M_PAPER };

constexpr sampler sRep(address::repeat, filter::linear, mip_filter::linear);
constexpr sampler sClamp(address::clamp_to_edge, filter::linear, mip_filter::linear);

static uint pcg(thread uint &s){ s=s*747796405u+2891336453u; uint w=((s>>((s>>28u)+4u))^s)*277803737u; return (w>>22u)^w; }
static float rnd(thread uint &s){ return float(pcg(s)>>8)*(1.0f/16777216.0f); }
static uint hashu(uint x){x^=x>>16;x*=0x7feb352dU;x^=x>>15;x*=0x846ca68bU;x^=x>>16;return x;}
static float hashf(uint x){return float(hashu(x)>>8)*(1.0f/16777216.0f);}
static float sst(float a,float b,float x){return smoothstep(a,b,x);}
static void basis(float3 n, thread float3 &t, thread float3 &b){ float s=n.z>=0?1.f:-1.f; float a=-1/(s+n.z); float c=n.x*n.y*a; t=float3(1+s*n.x*n.x*a,s*c,-s*n.x); b=float3(c,s+n.y*n.y*a,-n.y); }
static float3 cosHemi(float3 n, float u1,float u2){ float r=sqrt(u1),p=2*PI*u2; float3 t,b;basis(n,t,b); return normalize(t*r*cos(p)+b*r*sin(p)+n*sqrt(max(0.f,1-u1))); }
static float lum(float3 c){return dot(c,float3(.2126f,.7152f,.0722f));}

// ---------- 3D-шум (бесшовный) ----------
static float3 g3(int3 p,int per,uint s){ p=((p%per)+per)%per; uint h=hashu(uint(p.x)+uint(p.y)*157u+uint(p.z)*24631u+s*7919u); float a=float(h&0xffff)/65535.f*2*PI,z=float(h>>16)/65535.f*2-1; float r=sqrt(max(0.f,1-z*z)); return float3(r*cos(a),r*sin(a),z);}
static float perlin(float3 p,int per,uint s){ float3 f=floor(p); int3 i=int3(f); f=p-f; float3 w=f*f*f*(f*(f*6-15)+10); float r=0;
  for(int k=0;k<8;k++){int3 o=int3(k&1,(k>>1)&1,k>>2); float3 q=float3(o); float d=dot(g3(i+o,per,s),f-q); float3 ww=mix(1-w,w,q); r+=d*ww.x*ww.y*ww.z;} return r*1.4f;}
static float worley(float3 p,int per,uint s){ float3 f=floor(p); int3 i=int3(f); f=p-f; float d=9; for(int z=-1;z<=1;z++)for(int y=-1;y<=1;y++)for(int x=-1;x<=1;x++){int3 o=int3(x,y,z);int3 q=((i+o)%per+per)%per;uint h=hashu(uint(q.x)+uint(q.y)*157u+uint(q.z)*24631u+s*7919u);float3 c=float3(o)+float3(h&1023u,(h>>10)&1023u,(h>>20)&1023u)/1023.f-f;d=min(d,dot(c,c));} return 1-min(1.f,sqrt(d));}
kernel void genNoise(texture3d<float,access::write> o [[texture(0)]], uint3 id [[thread_position_in_grid]]){
  float3 p=(float3(id)+.5f)/float(o.get_width());
  float a=0,am=.5f;int f=4;for(int i=0;i<4;i++){a+=am*perlin(p*f,f,i+1);am*=.5f;f*=2;}
  float w=.6f*worley(p*4,4,11)+.28f*worley(p*8,8,12)+.12f*worley(p*16,16,13);
  float w2=.6f*worley(p*8,8,21)+.28f*worley(p*16,16,22)+.12f*worley(p*32,32,23);
  float b=0;am=.5f;f=12;for(int i=0;i<4;i++){b+=am*perlin(p*f,f,i+31);am*=.55f;f*=2;}
  o.write(float4(a*.5f+.5f,w,w2,b*.5f+.5f),id);
}

// ---------- рельеф: подъём из моря ----------
struct TerP { float t0,dur,delay,dom; float4 c; float shake; float p1,p2,p3; };
kernel void terrainUpdate(texture2d<float,access::read> h0 [[texture(0)]], texture2d<float,access::write> cur [[texture(1)]], texture3d<float> nz [[texture(2)]],
  device packed_float3 *vb [[buffer(0)]], constant TerP &P [[buffer(1)]], uint2 id [[thread_position_in_grid]]){
  uint M=h0.get_width(); float4 hh=h0.read(id); float h=hh.x;
  float2 xz=(float2(id)+.5f)*P.dom/M-P.dom*.5f;
  float n=nz.sample(sRep,float3(xz.x*.006f,.37f,xz.y*.006f),level(0)).x-.5f;
  float d=length(xz-P.c.xy)/90;
  float st=P.t0+P.delay*d+n*1.1f; float x=clamp((P.c.z-st)/P.dur,0.f,1.f);
  float e=1-pow(1-x,3.f); e+=sin(x*PI)*.05f*(1-x);
  float y=h-(1-e)*max(0.f,10+h); 
  float tr=(1-x)*step(.001f,x); y+=tr*P.shake*sin(P.c.z*95+xz.x*.11f+xz.y*.07f);
  cur.write(float4(y,x,hh.y,0),id);
  vb[id.y*M+id.x]=packed_float3(xz.x,y,xz.y);
}

// ---------- океан: спектр в бесшовные плитки ----------
struct Wave { float2 k; float amp; float phase; float w; float pad0,pad1,pad2; };
kernel void oceanTiles(texture2d_array<float,access::write> disp [[texture(0)]], texture2d_array<float,access::write> slo [[texture(1)]],
  constant Wave *wv [[buffer(0)]], constant float4 &P [[buffer(1)]], constant uint4 &C [[buffer(2)]], uint2 id [[thread_position_in_grid]]){
  uint N=disp.get_width();
  for(uint c=0;c<3;c++){ float L=P[c]; float2 x=(float2(id)+.5f)/N*L; float3 D=0; float2 s=0; float J=0;
    for(uint i=0;i<C.x;i++){ Wave w=wv[c*C.x+i]; float ph=dot(w.k,x)+w.phase-w.w*P.w; float sn=sin(ph),cs=cos(ph); float2 kd=normalize(w.k);
      D.y+=w.amp*cs; D.xz-=kd*w.amp*sn; s-=w.k*w.amp*sn; J+=length(w.k)*w.amp*cs; }
    disp.write(float4(D,J),id,c); slo.write(float4(s,dot(s,s),J),id,c); }
}
struct OcM { float4 c; float4 p; uint R,A,mode,pad; float4 L; };
kernel void oceanMesh(texture2d_array<float> disp [[texture(0)]], texture2d<float> cur [[texture(1)]], device packed_float3 *vb [[buffer(0)]], device float4 *at [[buffer(1)]], constant OcM &P [[buffer(2)]], uint2 id [[thread_position_in_grid]]){
  float a=float(id.x)/P.A*2*PI; float r,dr; 
  if(P.mode==0){ float f=float(id.y)/(P.R-1); r=P.p.x*pow(P.p.y/P.p.x,f); dr=r*log(P.p.y/P.p.x)/P.R; if(id.y==0)r=0; } else { r=float(id.y)/(P.R-1)*P.p.y; dr=P.p.y/P.R; }
  float sp=max(dr,r*2*PI/P.A);
  float2 x=P.c.xy+float2(cos(a),sin(a))*r; float3 D=0; float J=0;
  for(uint c=0;c<2;c++){ float L=P.L[c]; float lod=max(0.f,log2(sp/(L/512)))+.3f; float4 d=disp.sample(sRep,x/L,c,level(lod)); D+=d.xyz*float3(P.L.w,1,P.L.w); J+=d.w; }
  float amp=P.c.z; // затухание у берега
  float2 uv=(x+100)/200; if(all(uv>0)&&all(uv<1)){ float h=cur.sample(sClamp,uv,level(0)).x; amp*=mix(.25f,1.f,sst(0,3.5f,-h)); }
  D*=amp; float swell=0;
  vb[id.y*P.A+id.x]=packed_float3(x.x+D.x,D.y+swell,x.y+D.z); at[id.y*P.A+id.x]=float4(x,J*amp,D.y);
}

// ---------- небо: рассеяние + облака ----------
static float2 dir2uv(float3 d){ float e=asin(clamp(d.y,-1.f,1.f))/(PI*.5f); return float2(atan2(d.x,-d.z)/(2*PI)+.5f, .5f-.5f*sign(e)*sqrt(abs(e))); }
static float3 uv2dir(float2 u){ float v=1-2*u.y; float e=sign(v)*v*v*PI*.5f; float a=(u.x-.5f)*2*PI; return float3(sin(a)*cos(e),sin(e),-cos(a)*cos(e)); }
constant float3 bR=float3(5.8e-3f,13.5e-3f,33.1e-3f); constant float bM=9e-3f; constant float3 bO=float3(.65e-3f,1.88e-3f,.085e-3f);
static float2 raySph(float3 o,float3 d,float r){float b=dot(o,d),c=dot(o,o)-r*r,h=b*b-c;if(h<0)return float2(-1);h=sqrt(h);return float2(-b-h,-b+h);}
static float3 atmoOD(float3 p,float3 d,int n){ float2 t=raySph(p,d,6460); float ds=t.y/n; float3 od=0; for(int i=0;i<n;i++){float h=max(0.f,length(p+d*(i+.5f)*ds)-6360); od+=float3(exp(-h/8),exp(-h/1.2f),max(0.f,1-abs(h-25)/15))*ds;} return od; }
static float3 atmoT(float3 od){ return exp(-(bR*od.x+bM*1.1f*od.y+bO*od.z)); }
static float hg(float c,float g){return (1-g*g)/(4*PI*pow(1+g*g-2*g*c,1.5f));}
static float3 atmosphere(float3 d,float3 s){ float3 o=float3(0,6360.25f,0); d.y=max(d.y,0.0015f); d=normalize(d); float T=raySph(o,d,6460).y; int n=24; float3 od=0,R=0,Mi=0,MS=0; float tp=0;
  for(int i=0;i<n;i++){ float t1=T*pow(float(i+1)/n,2.2f); float ds=t1-tp; float3 p=o+d*(tp+ds*.5f); tp=t1; float h=max(0.f,length(p)-6360); float3 l=float3(exp(-h/8),exp(-h/1.2f),max(0.f,1-abs(h-25)/15))*ds; od+=l;
    float2 g=raySph(p,s,6360); float3 Tv=atmoT(od); float3 up=normalize(p); float mu=dot(up,s);
    if(!(g.x>0)) { float3 Ts=atmoT(atmoOD(p,s,6)); R+=Tv*Ts*l.x; Mi+=Tv*Ts*l.y; }
    MS+=Tv*(bR*l.x+bM*l.y)*sst(-.18f,.25f,mu)*float3(.55f,.72f,1.0f); }
  float c=dot(d,s); float pr=3/(16*PI)*(1+c*c); float pm=.75f*hg(c,.76f)+.25f*hg(c,.35f);
  return R*bR*pr+Mi*bM*pm+MS*.055f; }
struct SkyP { float4 sun; float4 e; float4 c; }; // e: E0, exposure clouds, cover, time
static float skyCloudD(float3 p,texture3d<float> nz,constant SkyP &P,int hi){ float R=318500; float alt=length(p+float3(0,R,0))-R; float f=(alt-70)/90; if(f<0||f>1)return 0;
  float3 q=p+float3(P.e.w*6,0,P.e.w*2.2f); float cv=nz.sample(sRep,q*.00042f+float3(.1f,.3f,.7f),level(0)).x; float4 a=nz.sample(sRep,q*.0021f,level(0)); float4 a2=nz.sample(sRep,q*.0053f+float3(.3f),level(0)); float b=a.y*.50f+a.x*.28f+a2.y*.24f;
  float cov=sst(.40f,.64f,cv+P.e.z); float prof=sst(0,.10f,f)*sst(1,.35f,f); float d=saturate((b*prof-(1-cov)*.62f-.20f)*4.2f); if(d<=0||hi==0)return d; float e=nz.sample(sRep,q*float3(.0125f,.0105f,.0125f)+float3(0,-P.e.w*.02f,0),level(0)).z; d-=(1-e)*.52f*(1-.75f*d); if(d>0&&hi>1){ float4 g=nz.sample(sRep,q*.037f,level(0)); d-=((1-g.z)*.55f+(1-g.w)*.25f)*.42f*(1-.8f*d); float g2=nz.sample(sRep,q*.11f,level(0)).z; d-=(1-g2)*.16f*(1-d); } return saturate(d*1.5f); }
static float4 skyEval(float3 d,texture3d<float> nz,constant SkyP &P,uint2 id,int n,bool fine){ float3 dd=d; if(d.y<0){d.y=-d.y*.15f;d=normalize(d);}
  float3 s=P.sun.xyz; float3 L=atmosphere(d,s)*P.e.x; float Tc=1;
  if(P.c.x>0){
    // перистые, высоко
    if(d.y>.005f){ float t=420/(d.y+.03f); float2 q=d.xz*t; float w=nz.sample(sRep,float3(q*.00030f,.2f),level(0)).x; float4 n=nz.sample(sRep,float3(q.x*.0010f+w*.5f,q.y*.00032f+w*.3f,.6f),level(0)); float4 n2=nz.sample(sRep,float3(q.x*.0042f+w,q.y*.0013f+w,.1f),level(0)); float ci=sst(.50f,.82f,n.x*.7f+n2.x*.35f+.02f)*sst(.35f,.6f,w+.05f); float c=dot(d,s); float3 Ts=atmoT(atmoOD(float3(0,6368,0),s,8)); float3 lc=Ts*P.e.x*(hg(c,.7f)*.55f+.07f)*.55f+L*.35f; float a=ci*.55f*sst(.0f,.10f,d.y); L=mix(L,lc+L*.55f,a); Tc*=1-a*.35f; }
    float R=318500; float3 oo=float3(0,R+1,0); float2 a=raySph(oo,d,R+70),b=raySph(oo,d,R+160); float t0=a.y,t1=min(b.y,9000.f);
    if(t0>0&&t0<t1){ float dt=(t1-t0)/n; float jit=hashf(id.x*1973u+id.y*9277u); float T=1; float3 acc=0; float tw=0,tws=0; float c=dot(d,s); float ph=.72f*hg(c,.72f)+.28f*hg(c,-.12f);
      float3 up=atmosphere(float3(0,1,0),s)*P.e.x; float3 hz=atmosphere(normalize(float3(s.x,.12f,s.z)),s)*P.e.x*.35f;
      for(int i=0;i<n&&T>.01f;i++){ float t=t0+dt*(i+jit); float3 p=d*t+float3(0,1,0); float den=skyCloudD(p,nz,P,fine?2:1); if(den<=0)continue; float sig=den*.12f; float od=0; float st=5; float3 q=p; for(int k=0;k<6;k++){q+=s*st;od+=skyCloudD(q,nz,P,k<3?1:0)*.12f*st;st*=1.6f;}
        float3 Ts=atmoT(atmoOD(float3(0,6362.5f,0),s,8))*P.e.x; float beer=0; float am=1,ex=1; float phs=0; for(int k=0;k<4;k++){ float g=.72f*pow(.55f,float(k)); phs=.72f*hg(c,g)+.28f*hg(c,-.12f*pow(.5f,float(k))); beer+=am*exp(-od*ex)*phs; am*=.52f; ex*=.42f; }
        float R0=318500; float alt=length(p+float3(0,R0,0))-R0; float f=(alt-70)/90; float3 amb=(up*(.35f+.65f*f)+hz*.55f)*.9f; float3 S=Ts*beer*1.7f+amb*.55f; float a1=1-exp(-sig*dt); acc+=T*a1*S; tw+=T*a1*t; tws+=T*a1; T*=1-a1; }
      if(tws>0){ float ds=tw/tws; float fog=1-exp(-ds*.00022f); acc=mix(acc,L*(1-T),fog); } float hzf=sst(0.f,.02f,d.y); L=L*T+acc; Tc*=T; (void)hzf; (void)ph; } }
  if(dd.y<0) { L*=mix(.8f,.25f,sst(0,-.2f,dd.y)); }
  return float4(max(L,0.f),Tc); }
kernel void skyUpdate(texture2d<float,access::write> o [[texture(0)]], texture3d<float> nz [[texture(1)]], constant SkyP &P [[buffer(0)]], uint2 id [[thread_position_in_grid]]){ float2 uv=(float2(id)+.5f)/float2(o.get_width(),o.get_height()); o.write(skyEval(uv2dir(uv),nz,P,id,64,false),id); }
kernel void skyCamera(texture2d<float,access::write> o [[texture(0)]], texture3d<float> nz [[texture(1)]], constant SkyP &P [[buffer(0)]], constant U &u [[buffer(1)]], uint2 id [[thread_position_in_grid]]){ float2 q=((float2(id)+.5f)/float2(o.get_width(),o.get_height())*2-1)*1.2f; float t=u.v[CAM0].w; float3 d=normalize(u.v[CAM0+3].xyz+u.v[CAM0+1].xyz*q.x*t*u.v[CAM0+1].w-u.v[CAM0+2].xyz*q.y*t); o.write(skyEval(d,nz,P,id,150,true),id); }

// ================= трассировка пути =================
struct Mat { float3 alb; float rough; float metal; float f0; float3 emit; float trans; float3 n; float coat; };
struct TX { texture2d<float> skyc; texture3d<float> nz; texture2d<float> cur; texture2d_array<float> oslo; texture2d<float> sky; texture2d<float> scr; };
typedef intersector<triangle_data,instancing,world_space_data> Isec;
typedef intersector<triangle_data,instancing> IsecS;
static float N(thread const TX &T,float3 p,int c){ return T.nz.sample(sRep,p,level(0))[c]; }
static float3 skyCol(thread const TX &T,float3 d,constant U &u,bool sun,bool camP){ float4 s; bool got=false; if(camP){ float z=dot(d,u.v[CAM0+3].xyz); if(z>.05f){ float2 q=float2(dot(d,u.v[CAM0+1].xyz)/(z*u.v[CAM0].w*u.v[CAM0+1].w),-dot(d,u.v[CAM0+2].xyz)/(z*u.v[CAM0].w))/1.2f; if(all(abs(q)<.995f)){ s=T.skyc.sample(sClamp,q*.5f+.5f,level(0)); got=true; } } } if(!got) s=T.sky.sample(sClamp,dir2uv(d),level(0)); float3 L=s.rgb; if(sun){ float c=dot(d,u.v[SUN].xyz); float a=acos(clamp(c,-1.f,1.f))/u.v[SUN].w; if(a<1) L+=u.v[SUNE].rgb*u.v[LRAD].w*pow(s.a,1.5f)*(1-.5f*a*a); } return L; }

// туман острова
static float spray(float3 p,thread const TX &T,constant U &u){ float a=u.v[MISC].y; if(a<=0||p.y>9||p.y<-.2f)return 0; float2 uv=(p.xz+100)/200; if(any(uv<0)||any(uv>1))return 0; float4 c=T.cur.sample(sClamp,uv,level(0)); float ris=c.y; if(ris<=0||ris>=1)return 0; float near=sst(-9.f,-1.f,c.x)*sst(5.5f,1.0f,c.x); if(near<=0)return 0; float tt=u.v[TIM].x; float n=N(T,float3(p.x*.045f,p.y*.06f-tt*.22f,p.z*.045f),1)*.6f+N(T,float3(p.x*.13f,p.y*.13f-tt*.5f,p.z*.13f),2)*.4f; float hgt=1.2f+6.5f*sst(.45f,.75f,N(T,float3(p.x*.02f,tt*.05f,p.z*.02f),0)); return a*near*saturate((n-.42f)*4)*exp(-p.y/hgt*1.6f)*sst(1.f,.6f,ris); }
static float mist(float3 p,thread const TX &T,constant U &u,bool hi){ float dn=u.v[HAZE].z; if(dn<=0||p.y<2.5f||p.y>31)return 0; float r=length(p.xz-float2(2,-14)); float cov=exp(-r*r/(60.f*60)); if(cov<.03f)return 0; float w=u.v[HAZE].w;
  float b0=N(T,float3(p.x*.0085f+w*.010f,.2f,p.z*.0085f),0); float base=6.f+(b0-.35f)*34.f; float th=5.5f+6*N(T,float3(p.x*.011f,.8f,p.z*.011f+w*.01f),0); float f=(p.y-base)/th; if(f<0||f>1)return 0;
  float3 q=p*float3(1,1.5f,1)+float3(w*1.5f,-w*.25f,w*.5f); float a=N(T,q*.0135f,0)*.5f+N(T,q*.027f,1)*.5f; float d=a*sst(0,.25f,f)*sst(1,.35f,f)-(.66f-.22f*cov); if(d<=0)return 0; d*=5; if(hi) d=saturate(d-(1-N(T,q*.10f,2))*.55f*(1-.7f*saturate(d))); return saturate(d)*dn; }
static float mistShadow(float3 p,float3 l,thread const TX &T,constant U &u,float j){ if(u.v[HAZE].z<=0)return 1; float t0=max(0.f,(5.f-p.y)/max(l.y,.02f)),t1=(29.f-p.y)/max(l.y,.02f); if(t1<=0)return 1; t1=min(t1,t0+55); float od=0; for(int i=0;i<4;i++){float t=t0+(t1-t0)*(i+j)/4; od+=mist(p+l*t,T,u,false);} return exp(-od*(t1-t0)/4*.55f); }

struct Hit { bool ok; float t; float3 p,ng,n; float a; uint mat; uint inst; uint prim; float3 po; float2 uv0; float J; float wy; };
static bool shadowed(float3 o,float3 d,float tm,uint mask,instance_acceleration_structure as){ IsecS i; i.assume_geometry_type(geometry_type::triangle); i.force_opacity(forced_opacity::opaque); i.accept_any_intersection(true); ray r; r.origin=o;r.direction=d;r.min_distance=.0008f;r.max_distance=tm; return i.intersect(r,as,mask).type!=intersection_type::none; }

// цвет старта роста
static float growK(float2 xz,constant U &u,thread const TX &T){ float4 g=u.v[GRW]; float d=length(xz-g.xy); float n=N(T,float3(xz.x*.02f,.5f,xz.y*.02f),0)-.5f; return saturate((u.v[WLD].x-d*g.z-n*.9f)/g.w); }

static Mat terrainMat(float3 p,float3 rd,float t,thread const TX &T,constant U &u,thread float3 &ng){
  Mat m; m.metal=0;m.f0=.04f;m.emit=0;m.trans=0;m.coat=0; float2 uv=(p.xz+100)/200; float e=1.f/2048;
  float hx=T.cur.sample(sClamp,uv+float2(e,0),level(0)).x-T.cur.sample(sClamp,uv-float2(e,0),level(0)).x; float hz=T.cur.sample(sClamp,uv+float2(0,e),level(0)).x-T.cur.sample(sClamp,uv-float2(0,e),level(0)).x;
  float3 n=normalize(float3(-hx,2*200.f/2048,-hz)); ng=n; float4 c=T.cur.sample(sClamp,uv,level(0)); float rise=c.y, flow=c.z;
  float n1=N(T,p*.021f,0),n2=N(T,p*.11f,0),n3=N(T,p*.53f,3),n4=N(T,p*1.9f,3);
  float slope=n.y;
  // детальная нормаль
  float fade=1/(1+t*.03f); float rk=1-sst(.62f,.86f,slope); { float ee=.05f; float3 q=p*float3(.42f,.62f,.42f); float b0=N(T,q,3); float3 g=float3(N(T,q+float3(ee,0,0)*.42f,3)-b0,N(T,q+float3(0,ee,0)*.62f,3)-b0,N(T,q+float3(0,0,ee)*.42f,3)-b0)/ee; float3 q2=p*1.7f; float b1=N(T,q2,3); float3 g2=float3(N(T,q2+float3(ee,0,0)*.5f,3)-b1,N(T,q2+float3(0,ee,0)*.5f,3)-b1,N(T,q2+float3(0,0,ee)*.5f,3)-b1)/ee; float3 gg=g*(.55f+1.0f*rk)+g2*.35f*fade; gg-=n*dot(gg,n); n=normalize(n-gg*.55f); }
  float st=N(T,float3(p.x*.012f,p.y*.17f+n1*.35f,p.z*.012f),0); float3 rock=mix(float3(.165f,.145f,.128f),float3(.40f,.335f,.265f),sst(.32f,.68f,st*.6f+n2*.4f)); rock=mix(rock,float3(.24f,.225f,.215f),sst(.45f,.7f,n2)); rock*=.72f+.62f*n3; rock=mix(rock,rock*float3(1.15f,.86f,.66f),sst(.55f,.75f,n1)*.7f);
  float3 soil=mix(float3(.135f,.095f,.06f),float3(.22f,.165f,.105f),n2)*(.75f+.5f*n4);
  float3 col=mix(soil,rock,sst(.92f,.74f,slope+(.5f-n3)*.14f)); m.rough=.92f; float zima=u.v[RIMC].w; col=mix(col,float3(.20f,.21f,.24f),.5f*zima);
  float g=growK(p.xz,u,T); float gm=sst(.66f,.84f,slope+(n3-.5f)*.18f)*sst(30,17,p.y+(n1-.5f)*18)*sst(.25f,.9f,p.y)*sst(.0f,.8f,g); 
  float3 grass=mix(float3(.080f,.125f,.026f),float3(.200f,.205f,.055f),sst(.3f,.7f,n2)); grass=mix(grass,float3(.23f,.185f,.07f),sst(.56f,.75f,n1+(n4-.5f)*.3f)*.7f); grass=mix(grass,mix(float3(.70f,.74f,.82f),float3(.84f,.86f,.92f),sst(.3f,.7f,n2)),zima); grass*=.75f+.5f*n4; col=mix(col,grass,gm);
  float sand=sst(.75f,.22f,p.y+(n3-.5f)*.5f)*sst(.80f,.93f,slope); col=mix(col,float3(.47f,.385f,.27f)*(.8f+.4f*n4),sand);
  float wet=sst(.28f,.04f,p.y); // мокрая кромка
  float rw=sst(1.f,.55f,rise)*step(.001f,rise); wet=max(wet,rw); col*=mix(1.f,.42f,wet); m.rough=mix(m.rough,.28f,wet*.85f); col*=1-.38f*sst(1.0f,3.8f,flow)*rk;
  // потоки воды, пока гора поднимается
  if(rw>0&&p.y>-.3f){ float s=N(T,float3(p.x*.55f,p.y*.10f+u.v[TIM].x*.9f,p.z*.55f),3); float s2=N(T,float3(p.x*1.6f,p.y*.22f+u.v[TIM].x*1.7f,p.z*1.6f),3); float str=sst(2.3f,4.3f,flow)*1.15f+sst(.60f,.74f,s)*.35f; float w=saturate(str*sst(.36f,.66f,s2+.06f))*sst(0.f,.35f,rw); col=mix(col,float3(.80f,.86f,.90f),w*.9f); }
  float sn=u.v[AMB].w*sst(mix(21.5f,1.2f,zima),mix(25.5f,4.5f,zima),p.y+(n1-.5f)*17+(n2-.5f)*11+(n3-.5f)*7+(slope-.48f)*22+sst(1.f,3.5f,flow)*2.5f)*sst(.27f,.47f,slope+(n3-.5f)*.26f); if(sn>0){ col=mix(col,float3(.86f,.89f,.94f),sn); m.rough=mix(m.rough,.6f,sn); n=normalize(mix(n,ng,sn*.6f)); }
  m.alb=col; m.n=n; return m; }

static float3 woodCol(float3 q,thread const TX &T,thread float &r){ float w=N(T,float3(q.x*.0011f,q.z*.0032f,.3f),0); float g=N(T,float3(q.x*.0016f,q.z*.028f+w*.35f,.1f),0); float rings=.5f+.5f*sin((q.z*.055f+w*9+g*3.2f)*2.2f); float fine=N(T,float3(q.x*.009f,q.z*.30f,.7f),3); float pores=sst(.62f,.75f,N(T,float3(q.x*.02f,q.z*.62f,.2f),3)); float3 c=mix(float3(.085f,.042f,.020f),float3(.235f,.120f,.058f),rings*.55f+fine*.45f); c*=.8f+.35f*g; c*=1-pores*.45f; r=.30f+.16f*fine+pores*.2f; return c; }

static float D_ggx(float nh,float a){float a2=a*a;float d=nh*nh*(a2-1)+1;return a2/(PI*d*d);} 
static float G1(float nx,float a){float a2=a*a;return 2*nx/(nx+sqrt(a2+(1-a2)*nx*nx));}
static float3 sampH(float3 n,float a,float u1,float u2){ float c=sqrt((1-u1)/(1+(a*a-1)*u1)); float s=sqrt(max(0.f,1-c*c)); float3 t,b;basis(n,t,b);return normalize(t*s*cos(2*PI*u2)+b*s*sin(2*PI*u2)+n*c); }
static float3 evalB(thread const Mat &m,float3 v,float3 l,bool spec){ float nl=dot(m.n,l),nv=max(1e-3f,dot(m.n,v)); float3 r=0; if(m.trans>0){ float3 f=m.alb/PI*(nl>0?1-m.trans:m.trans*1.15f)*abs(nl); return f; }
  if(nl<=0)return 0; float3 F0=mix(float3(m.f0),m.alb,m.metal); float3 h=normalize(v+l); float vh=saturate(dot(v,h)); float3 F=F0+(1-F0)*pow(1-vh,5.f); r=m.alb*(1-m.metal)/PI*(1-F)*nl;
  if(spec){ float a=max(.02f,m.rough*m.rough); float nh=saturate(dot(m.n,h)); r+=F*D_ggx(nh,a)*G1(nl,a)*G1(nv,a)/(4*nv); 
    if(m.coat>0){ float ac=.045f; float Fc=.04f+.96f*pow(1-vh,5.f); r=r*(1-Fc*m.coat)+m.coat*Fc*D_ggx(nh,ac)*G1(nl,ac)*G1(nv,ac)/(4*nv);} }
  return r; }

struct RT { instance_acceleration_structure as; device const packed_float3 *vb; device const Vtx *va; device const uint *ib; device const Proto *pr; device const uint *oib; device const float4 *oat; };

static float3 screenEm(float2 q,thread const TX &T,constant U &u,float lod){ return T.scr.sample(sClamp,q,level(lod)).rgb*u.v[MONY].w; }

// прямой свет: светило-сфера + монитор/контровой
static float3 direct(float3 p,float3 ng,thread const Mat &m,float3 v,bool spec,bool inGlobe,thread RT &R,thread const TX &T,constant U &u,thread uint &s,float roomK){
  float3 L=0; { float3 d=u.v[LPOS].xyz-p; float D=length(d); d/=D; float sn=min(.95f,u.v[LPOS].w/D); float cm=sqrt(1-sn*sn); float c=1-rnd(s)*(1-cm); float ph=2*PI*rnd(s); float3 t,b;basis(d,t,b); float si=sqrt(max(0.f,1-c*c)); float3 l=normalize(t*si*cos(ph)+b*si*sin(ph)+d*c); float om=2*PI*(1-cm);
    float3 f=evalB(m,v,l,spec); if(any(f>0)){ float3 e=u.v[LRAD].rgb*om; if(p.y<-.02f&&inGlobe){ e*=exp(-float3(3.2f,.55f,.35f)*(-p.y)*1.6f)*.9f; }
      if(inGlobe) e*=mistShadow(p,l,T,u,rnd(s)); float off=.002f+.0004f*length(p-u.v[CAM0].xyz); float3 o=p+ng*(dot(ng,l)>0?off:-off); if(lum(e*f)>1e-5f&&!shadowed(o,l,D-u.v[LPOS].w*1.3f,2|4,R.as)) L+=e*f; } }
  if(roomK>0){ float w=3; float ch=rnd(s)*3; bool mon=ch<1, fil=ch>2; float3 c,x,y,n; float hw,hh; if(fil){c=float3(-330,430,760);n=normalize(float3(80,0,60)-c);basis(n,x,y);hw=hh=170;} else if(mon){c=u.v[MONC].xyz;x=u.v[MONX].xyz;y=u.v[MONY].xyz;hw=u.v[MONC].w;hh=u.v[MONX].w;n=cross(x,y);} else {c=u.v[RIM].xyz; n=normalize(float3(-20,20,0)-c); basis(n,x,y); hw=hh=u.v[RIM].w;}
    float a=rnd(s)*2-1,b=rnd(s)*2-1; float3 q=c+x*a*hw+y*b*hh; float3 d=q-p; float D2=dot(d,d),D=sqrt(D2); d/=D; float cl=-dot(d,n); if(cl>0){ float3 f=evalB(m,v,d,spec&&m.rough>.25f); if(any(f>0)){ float3 e=mon?screenEm(float2(a*.5f+.5f,.5f-b*.5f),T,u,3):(fil?float3(1.0f,.80f,.60f)*3.6f*u.v[MISC].z:u.v[RIMC].rgb); e*=cl*4*hw*hh/D2*w; float3 o=p+ng*(dot(ng,d)>0?.05f:-.05f); if(!shadowed(o,d,D-2,2|4,R.as)) L+=e*f*roomK; } } }
  return L; }

struct PTP { uint W,H,spp,base; uint seed,maxB,flags,pad; };
kernel void pathtrace(instance_acceleration_structure as [[buffer(0)]], constant U &u [[buffer(1)]], constant PTP &P [[buffer(2)]], device float4 *acc [[buffer(3)]],
  device const packed_float3 *vb [[buffer(4)]], device const Vtx *va [[buffer(5)]], device const uint *ib [[buffer(6)]], device const Proto *pr [[buffer(7)]], device const uint *oib [[buffer(8)]], device const float4 *oat [[buffer(9)]],
  texture3d<float> nz [[texture(0)]], texture2d<float> cur [[texture(1)]], texture2d_array<float> oslo [[texture(2)]], texture2d<float> sky [[texture(3)]], texture2d<float> scr [[texture(4)]], texture2d<float> skyc [[texture(5)]],
  uint2 id [[thread_position_in_grid]]){
  TX T; T.nz=nz;T.cur=cur;T.oslo=oslo;T.sky=sky;T.scr=scr;T.skyc=skyc; RT R; R.as=as;R.vb=vb;R.va=va;R.ib=ib;R.pr=pr;R.oib=oib;R.oat=oat;
  uint px=id.y*P.W+id.x; uint npx=P.W*P.H; float skyMix=u.v[SUNE].w; float roomK=1-skyMix; float3 GC=u.v[GLB].xyz; float Ro=u.v[GLB].w,Ri=Ro-2.6f; float pixAng=2*u.v[CAM0].w/P.H;
  float3 bokehPin=0;
  for(uint sp=0;sp<P.spp;sp++){ uint si=P.base+sp; uint s=hashu(px*9781u+hashu(si*6271u+P.seed*26699u)); pcg(s);
    // --- луч камеры: линза + выдержка
    float tm=rnd(s); float4 c0=mix(u.v[CAM0],u.v[CAM1],tm),c1=mix(u.v[CAM0+1],u.v[CAM1+1],tm),c2=mix(u.v[CAM0+2],u.v[CAM1+2],tm),c3=mix(u.v[CAM0+3],u.v[CAM1+3],tm);
    float jx=rnd(s)+rnd(s)-1,jy=rnd(s)+rnd(s)-1; float2 q=(float2(id)+.5f+float2(jx,jy)*.72f)/float2(P.W,P.H)*2-1; float3 pd=normalize(c3.xyz+c1.xyz*q.x*c0.w*c1.w-c2.xyz*q.y*c0.w);
    float la=2*PI*rnd(s),lr=sqrt(rnd(s))*c2.w; float3 off=c1.xyz*cos(la)*lr+c2.xyz*sin(la)*lr; float ft=c3.w/dot(pd,normalize(c3.xyz)); float3 ro=c0.xyz+off; float3 rd=normalize(c0.xyz+pd*ft-ro);
    float3 L=0,thr=1; bool specPath=true; bool camP=true; bool inWater=false; int region; bool useG=rnd(s)<u.v[WLD].z; { float r=length(ro-GC); region=r>Ro?0:(r>Ri?1:2); } bool globe=useG||roomK>0;
    float3 aAlb=0,aN=0; float aZ=0; bool gotA=false; int diff=0; int glassN=0; float dist=0;
    for(uint b=0;b<P.maxB;b++){
      Hit h; h.ok=false; float tmin=.0005f; float tBase=0;
      for(int k=0;k<6;k++){ Isec I; I.assume_geometry_type(geometry_type::triangle); I.force_opacity(forced_opacity::opaque); ray r; r.origin=ro;r.direction=rd;r.min_distance=tmin;r.max_distance=1e6f; auto x=I.intersect(r,as,0xff); if(x.type==intersection_type::none)break;
        Proto p=pr[x.user_instance_id]; float3 hp=ro+rd*x.distance; 
        if(p.mat==M_TERRAIN||p.mat==M_OCEAN){ float rr=length(hp-GC); if(globe&&rr>Ri-.05f){ bool keep=p.mat==M_OCEAN&&!(useG)&&rnd(s)<u.v[WLD].y; if(p.mat==M_OCEAN&&useG&&u.v[WLD].y>0)keep=rnd(s)<u.v[WLD].y; if(!keep){tmin=x.distance+.01f;continue;} } }
        h.ok=true;h.t=x.distance;h.p=hp;h.mat=p.mat;h.inst=x.instance_id;h.prim=x.primitive_id; float2 bc=x.triangle_barycentric_coord; float3 w=float3(1-bc.x-bc.y,bc);
        if(p.mat==M_OCEAN){ uint i0=oib[x.primitive_id*3],i1=oib[x.primitive_id*3+1],i2=oib[x.primitive_id*3+2]; float4 a=oat[i0]*w.x+oat[i1]*w.y+oat[i2]*w.z; h.uv0=a.xy;h.J=a.z;h.wy=a.w; h.n=h.ng=float3(0,1,0); h.a=0; }
        else if(p.mat==M_TERRAIN){ h.n=h.ng=float3(0,1,0);h.a=0; }
        else { uint i0=ib[p.idx+x.primitive_id*3],i1=ib[p.idx+x.primitive_id*3+1],i2=ib[p.idx+x.primitive_id*3+2]; Vtx A=va[p.vtx+i0],B=va[p.vtx+i1],C=va[p.vtx+i2]; float3 no=float3(A.n)*w.x+float3(B.n)*w.y+float3(C.n)*w.z; h.a=A.a*w.x+B.a*w.y+C.a*w.z; h.po=float3(vb[p.vtx+i0])*w.x+float3(vb[p.vtx+i1])*w.y+float3(vb[p.vtx+i2])*w.z; float4x3 w2o=x.world_to_object_transform; float3x3 mt=transpose(float3x3(w2o[0],w2o[1],w2o[2])); h.n=normalize(mt*no); float3 e1=float3(vb[p.vtx+i1])-float3(vb[p.vtx+i0]),e2=float3(vb[p.vtx+i2])-float3(vb[p.vtx+i0]); h.ng=normalize(mt*cross(e1,e2)); if(dot(h.ng,h.n)<0)h.ng=-h.ng; }
        break; }
      float tg=h.ok?h.t:1e6f; 
      // --- стекло
      bool isG=false; float3 gn=0; int nreg=region; if(useG&&glassN<14){ float3 oc=ro-GC; float2 a=raySph(oc,rd,Ro),bb=raySph(oc,rd,Ri); float best=tg; const float ep=.004f;
          if(region==0){ if(a.x>ep&&a.x<best){best=a.x;isG=true;nreg=1;gn=normalize(oc+rd*a.x);} }
          else if(region==1){ if(bb.x>ep&&bb.x<best){best=bb.x;isG=true;nreg=2;gn=normalize(oc+rd*bb.x);} if(a.y>ep&&a.y<best){best=a.y;isG=true;nreg=0;gn=-normalize(oc+rd*a.y);} }
          else { if(bb.y>ep&&bb.y<best){best=bb.y;isG=true;nreg=1;gn=-normalize(oc+rd*bb.y);} }
          if(isG)tg=best; }
      bool volIn=globe&&roomK>0?(useG?region==2:length(ro-GC)<Ri):true; if(useG&&region!=2)volIn=false;
      // --- вода как среда
      if(inWater){ float d=min(tg,400.f); float3 sg=float3(3.2f,.55f,.35f); float3 Tr=exp(-sg*d); float3 sunE=u.v[LRAD].rgb*(2*PI*(1-cos(asin(min(.9f,u.v[LPOS].w/length(u.v[LPOS].xyz)))))); float3 sd=normalize(u.v[LPOS].xyz); float3 amb=skyMix*T.sky.sample(sClamp,float2(.5f,.1f),level(6)).rgb+roomK*u.v[AMB].rgb; float fw=pow(saturate(dot(normalize(float3(rd.x,0,rd.z)),normalize(float3(sd.x,0,sd.z)))),4.f); float3 deep=float3(.005f,.030f,.050f)*(sunE*max(.12f,sd.y)*1.1f+amb*3.0f)+float3(.004f,.042f,.036f)*sunE*fw*.12f; L+=thr*deep*(1-Tr)*float3(1,1,1); thr*=Tr; if(!h.ok&&!isG){break;} if(lum(thr)<.003f)break; }
      // --- воздух: дымка, облака, лучи света
      else if(volIn&&diff==0&&(u.v[HAZE].x>0)){ float TT=min(tg,roomK>0?210.f:900.f); const int NS=14; float od=0; float wS=0; float3 pick=0; float pickP=0; float tp=0; float pw=1.7f;
        for(int i=0;i<NS;i++){ float a=(i+rnd(s))/NS; float t=TT*pow(a,pw); float dt=TT*pw*pow(a,pw-1)/NS; float3 p=ro+rd*t; float ms=mist(p,T,u,true)+spray(p,T,u); float hz=u.v[HAZE].x*exp(-max(0.f,p.y)/u.v[HAZE].y); float sg=hz+ms*.55f; float w=exp(-od)*(1-exp(-sg*dt)); od+=sg*dt; if(w>0){ wS+=w; if(rnd(s)*wS<w){pick=p;pickP=ms*.55f/(sg+1e-9f);} } }
        if(wS>0){ float3 sd=normalize(u.v[LPOS].xyz-pick); float D=length(u.v[LPOS].xyz-pick); float sn=min(.9f,u.v[LPOS].w/D); float3 E=u.v[LRAD].rgb*2*PI*(1-sqrt(1-sn*sn)); float c=dot(rd,sd); float ph=mix(.80f*hg(c,.74f)+.20f*hg(c,.0f),.62f*hg(c,.60f)+.38f*hg(c,-.05f),pickP); float vis=shadowed(pick,sd,D-u.v[LPOS].w*1.3f,2|4,as)?0:1; float ms=1; if(vis>0){ ms=mistShadow(pick,sd,T,u,rnd(s)); ms=mix(ms,ms*.55f+pow(ms,.25f)*.45f,pickP); } float3 amb=skyMix*T.sky.sample(sClamp,float2(rnd(s),rnd(s)*.48f),level(5)).rgb+roomK*u.v[AMB].rgb; L+=thr*wS*(E*ph*vis*ms+amb*.9f); }
        thr*=exp(-od); }
      dist+=min(tg,1e5f);
      if(isG&&b==0&&region==1){ ro+=rd*(tg+.004f); region=nreg; inWater=region==2&&ro.y<0; continue; }
      if(isG){ glassN++; float3 gp=ro+rd*tg; bool wIn=(nreg==2||region==2)&&gp.y<0; float ni=region==1?1.5f:(region==2&&wIn?1.333f:1.f), nt=nreg==1?1.5f:(nreg==2&&wIn?1.333f:1.f); float eta=ni/nt; float ci=-dot(rd,gn); float k=1-eta*eta*(1-ci*ci); float F=1; float3 td=0; if(k>0){ float ct=sqrt(k); td=eta*rd+(eta*ci-ct)*gn; float rs=(ni*ci-nt*ct)/(ni*ci+nt*ct),rp=(nt*ci-ni*ct)/(nt*ci+ni*ct); F=.5f*(rs*rs+rp*rp); }
        float pr2=F>=1?1:(glassN==1&&region==0?clamp(F,.30f,.95f):F); if(rnd(s)<pr2){ thr*=F/pr2; rd=reflect(rd,gn); camP=false; ro=gp+gn*.003f; if(glassN>5&&lum(thr)<.05f)break; } else { thr*=(1-F)/(1-pr2); rd=normalize(td); ro=gp-gn*.003f; region=nreg; inWater=region==2&&gp.y<0; if(region==1)thr*=float3(.985f,.992f,.99f); } continue; }
      // --- вышли из мира: небо или комната
      bool outside=!h.ok||h.mat>=M_GEROY&&h.mat!=M_BIRD;
      if(outside){ bool toSky=rnd(s)<skyMix; if(toSky||!h.ok){ float3 e=toSky?skyCol(T,rd,u,specPath,camP&&diff==0):u.v[AMB].rgb; if(!gotA){aAlb+=1;aN+=float3(0);aZ+=900;gotA=true;} float3 c=thr*e; if(diff>0)c=min(c,float3(25)); L+=c; break; } }
      // --- материалы
      float3 v=-rd; Mat m; m.metal=0;m.f0=.04f;m.emit=0;m.trans=0;m.coat=0;m.rough=.8f;m.n=h.n;m.alb=.5f; float3 ng=h.ng; bool land=h.mat<=M_LANTERN||h.mat==M_BIRD; float hs=hashf(h.inst*7u+13u),hs2=hashf(h.inst*31u+77u);
      if(h.mat==M_OCEAN){ float2 x=h.uv0; float2 sl=0; float var=0; float J=0; float fp=max(dist*pixAng*1.2f,1e-4f)*(diff>0?20:1); for(int c=0;c<3;c++){ float Lc=u.v[OCL][c]; float lod=max(0.f,log2(fp/(Lc/512))); float4 a=oslo.sample(sRep,x/Lc,c,level(lod)); sl+=a.xy; var+=max(0.f,a.z-dot(a.xy,a.xy)); J+=a.w; }
        float dep=5; float ris=1; float2 uv=(x+100)/200; if(all(uv>0)&&all(uv<1)){ float4 c=cur.sample(sClamp,uv,level(0)); dep=-c.x; ris=c.y; }
        float shK=mix(.25f,1.f,sst(0,3.5f,dep)); sl*=shK; float3 n=normalize(float3(-sl.x,1,-sl.y)); bool below=rd.y>0; if(below)n=-n; if(dot(n,v)<.02f)n=normalize(n+v*(.04f-dot(n,v)));
        float al=sqrt(clamp(var*shK*shK+.0009f,.0002f,.12f)); 
        // пена: гребни + прибой + бурление при подъёме
        float f1=N(T,float3(x*.55f,u.v[TIM].x*.10f),3),f2=N(T,float3(x*2.1f,u.v[TIM].x*.16f+.4f),3),f3=N(T,float3(x*.09f,u.v[TIM].x*.05f),0); float tex=f1*.55f+f2*.45f; float crest=sst(.40f,.95f,J+u.v[MISC].w)*.95f; float boil=step(.001f,ris)*sst(1.f,.25f,ris); float wd=mix(.34f,3.6f,boil); float sh=0; if(dep<wd*3){ float ph=dep/wd; float wv=.5f+.5f*sin(ph*8.5f-u.v[TIM].x*2.4f+f3*9); sh=exp(-ph*2.1f)*(.35f+.65f*wv)*1.25f+sst(.12f,.0f,dep)*.5f; }
        float foam=saturate(max(crest,sh)+boil*sst(7,0,dep)*.45f); foam=sst(1-foam,1-foam+.34f,tex*1.12f)*saturate(foam*2.2f);
        if(!below&&rnd(s)<foam*.93f){ m.alb=float3(.80f,.84f,.86f)*(.75f+.35f*f2); m.rough=.9f; m.n=normalize(mix(n,float3(0,1,0),.4f)); ng=float3(0,1,0); }
        else { float3 l=normalize(u.v[LPOS].xyz-h.p); float D=length(u.v[LPOS].xyz-h.p); float sn=min(.9f,u.v[LPOS].w/D); float3 E=u.v[LRAD].rgb*2*PI*(1-sqrt(1-sn*sn)); float aS=sqrt(al*al+sn*sn*.25f);
          if(!below&&diff==0){ float3 hh=normalize(v+l); float nh=saturate(dot(n,hh)),nv=max(.02f,dot(n,v)),nl=dot(n,l); if(nl>0){ float F=.02f+.98f*pow(1-saturate(dot(v,hh)),5.f); float sf=F*D_ggx(nh,aS)*G1(nl,aS)*G1(nv,aS)/(4*nv); float3 e=E*min(sf,60.f); if(lum(thr*e)>1e-4f&&!shadowed(h.p+float3(0,.004f+.0003f*h.t,0),l,D-u.v[LPOS].w*1.3f,2|4,as)) L+=thr*e*mistShadow(h.p,l,T,u,rnd(s)); } }
          float3 mh=sampH(n,al,rnd(s),rnd(s)); if(dot(mh,v)<=0)mh=n; float ci=saturate(dot(mh,v)); float eta=below?1.333f:.75f; float k=1-eta*eta*(1-ci*ci); float F=1; float3 td=0; if(k>0){ float ct=sqrt(k); td=normalize(eta*rd+(eta*ci-ct)*mh); float a=(eta*ci-ct)/(eta*ci+ct),bb=(ci-eta*ct)/(ci+eta*ct); F=.5f*(a*a+bb*bb); }
          if(!gotA){aAlb+=float3(.25f,.45f,.55f);aN+=n;aZ+=dist;gotA=true;}
          camP=false; if(rnd(s)<F){ rd=reflect(rd,mh); if(!below&&rd.y<.002f)rd.y=abs(rd.y)+.002f; if(below&&rd.y>0)rd.y=-rd.y; rd=normalize(rd); ro=h.p+float3(0,below?-.003f:.003f,0); if(!below)specPath=false; } else { rd=td; ro=h.p+float3(0,below?.004f:-.004f,0); inWater=!below; }
          continue; } }
      else if(h.mat==M_TERRAIN){ m=terrainMat(h.p,rd,dist,T,u,ng); }
      else if(h.mat==M_CONIFER||h.mat==M_LEAF||h.mat==M_GRASS){ float3 c; float zima=u.v[RIMC].w,shp=(hs2-.5f)*.3f; float nv=N(T,h.p*.017f,0); if(h.mat==M_CONIFER){ c=mix(float3(.034f,.074f,.026f),float3(.085f,.130f,.034f),hs); c=mix(c,float3(.30f,.165f,.028f),step(.90f,hs2)*.85f*(1-zima)); c*=.35f+1.0f*h.a; c=mix(c,float3(.78f,.82f,.90f),sst(.35f,.8f,h.a+shp)*.92f*zima); if(h.a<0)c=float3(.07f,.045f,.03f); }
          else if(h.mat==M_LEAF){ c=mix(float3(.090f,.150f,.026f),float3(.200f,.225f,.040f),hs); float au=sst(.50f,.72f,nv+(hs2-.5f)*.45f); c=mix(c,mix(float3(.62f,.33f,.040f),float3(.60f,.17f,.040f),hs),au*.9f); c*=.40f+.85f*h.a; c=mix(c,mix(float3(.16f,.13f,.12f),float3(.74f,.78f,.86f),sst(.25f,.65f,h.a+shp)),zima); if(h.a<0)c=float3(.09f,.065f,.045f); }
          else { c=mix(float3(.13f,.185f,.036f),float3(.36f,.30f,.10f),saturate(hs*.8f+sst(.5f,.7f,nv)*.4f)); c=mix(c,mix(float3(.45f,.42f,.36f),float3(.72f,.76f,.84f),hs),zima)*(.45f+.8f*h.a); }
          m.alb=c; m.trans=h.a<0?0:.38f; m.rough=.75f; if(dot(m.n,v)<0&&h.mat==M_GRASS)m.n=-m.n; }
      else if(h.mat==M_ROCK){ float n3=N(T,h.p*1.3f,3),n2=N(T,h.p*.4f,0); m.alb=mix(float3(.13f,.115f,.10f),float3(.31f,.27f,.225f),n2)*(.6f+.8f*n3); float g=growK(h.p.xz,u,T); m.alb=mix(m.alb,float3(.09f,.11f,.03f),sst(.45f,.8f,h.n.y+(n3-.5f))*.6f*g); m.rough=.9f; }
      else if(h.mat==M_LHOUSE){ float y=h.po.y; float band=step(.24f,y)*step(y,.42f)+step(.60f,y)*step(y,.775f); m.alb=mix(float3(.80f,.77f,.71f),float3(.62f,.135f,.055f),band); float n3=N(T,h.p*2.6f,3); m.alb*=.80f+.32f*n3; if(h.a>1.5f)m.alb=float3(.035f,.035f,.04f); m.rough=.55f; if(h.a<.5f){ m.alb=float3(.03f);m.rough=.2f; m.emit=float3(1.0f,.55f,.18f)*2.2f; } }
      else if(h.mat==M_LANTERN){ m.alb=.8f; m.emit=float3(1.f,.42f,.14f)*u.v[MISC].x; }
      else if(h.mat==M_BIRD){ m.alb=float3(.06f,.055f,.05f); m.rough=.8f; if(dot(m.n,v)<0)m.n=-m.n; }
      else if(h.mat==M_GEROY){ float n3=N(T,h.po*.021f,3),n4=N(T,h.po*.09f,3); m.alb=float3(.70f,.66f,.58f)*(.94f+.12f*n3); m.rough=.46f+.10f*n4; m.coat=.12f; float ee=.6f; float3 q=h.po*.055f; float b0=N(T,q,3); float3 g=float3(N(T,q+float3(ee*.055f,0,0),3)-b0,N(T,q+float3(0,ee*.055f,0),3)-b0,N(T,q+float3(0,0,ee*.055f),3)-b0)/ee; m.n=normalize(m.n-g*.045f); }
      else if(h.mat==M_EYE){ m.alb=float3(.006f,.005f,.005f); m.rough=.12f; m.coat=1; }
      else if(h.mat==M_DESK){ float r; m.alb=woodCol(float3(h.p.x+400,0,h.p.z),T,r); m.rough=r; m.f0=.045f; float ee=.8f; float a0=N(T,float3(h.p.x*.009f,h.p.z*.30f,.7f),3),a1=N(T,float3(h.p.x*.009f,(h.p.z+ee)*.30f,.7f),3); m.n=normalize(float3(0,1,-(a1-a0)*.10f)); }
      else if(h.mat==M_WOOD){ float r; float an=atan2(h.po.z,h.po.x); m.alb=woodCol(float3(an*260,0,h.po.y*2.2f+90),T,r)*.55f; m.rough=.32f; m.coat=.5f; }
      else if(h.mat==M_BRASS){ m.alb=float3(.86f,.58f,.27f); m.metal=1; m.rough=.24f+.10f*N(T,h.p*.05f,3); }
      else if(h.mat==M_SCREEN){ m.alb=.012f; m.f0=.022f; m.rough=.55f; float2 q=float2(dot(h.p-u.v[MONC].xyz,u.v[MONX].xyz)/u.v[MONC].w*.5f+.5f,.5f-dot(h.p-u.v[MONC].xyz,u.v[MONY].xyz)/u.v[MONX].w*.5f); m.emit=screenEm(q,T,u,diff>0?4.f:max(0.f,log2(dist*pixAng/(2*u.v[MONC].w/2560)))); }
      else if(h.mat==M_FRAME){ m.alb=float3(.022f); m.rough=.38f; }
      else if(h.mat==M_LAMP){ m.alb=.8f; float c=saturate(dot(h.n,v)); m.emit=u.v[SUNE].rgb/max(1e-3f,lum(u.v[SUNE].rgb))*u.v[LRAD].w*mix(.55f,1.f,c); }
      else if(h.mat==M_WALL){ float n2=N(T,h.p*.004f,3); m.alb=float3(.060f,.074f,.088f)*(.88f+.24f*n2); m.rough=.9f;
        // гирлянда на стене, в расфокусе
        if(diff==0){ for(int k=0;k<34;k++){ int row=k/17; float f=float(k%17)/16; float x0=-1500+f*1560+row*60; float sag=sin(fract(f*4)*PI)*75; float2 c=float2(x0+18*sin(k*3.7f),330-row*150-sag+14*sin(k*5.1f)); float rr=23+4*sin(k*2.3f); float dd=length(h.p.xy-c)/rr; if(dd<1.15f){ float tw=.72f+.28f*sin(u.v[TIM].x*1.7f+k*2.4f); float3 cc=mix(float3(1.f,.36f,.08f),float3(1.f,.50f,.16f),hashf(k*17+3)); m.emit+=cc*1.55f*tw*sst(1.12f,.96f,dd)*(.90f+.18f*dd*dd); } } } }
      else if(h.mat==M_CERAMIC){ m.alb=float3(.72f,.68f,.62f); m.rough=.3f; m.coat=.7f; }
      else if(h.mat==M_KEYS){ m.alb=h.a>.5f?float3(.62f,.15f,.07f):float3(.60f,.57f,.52f); m.rough=.5f; }
      else if(h.mat==M_PAPER){ m.alb=h.a>.5f?float3(.70f,.67f,.60f):(h.a>.25f?float3(.12f,.17f,.22f):float3(.42f,.12f,.06f)); m.rough=.7f; }
      if(dot(ng,v)<0&&m.trans==0&&h.mat!=M_TERRAIN)ng=-ng; if(m.trans==0){ float nv=dot(m.n,v); if(nv<.03f)m.n=normalize(m.n+v*(.05f-nv)); }
      if(!gotA){aAlb+=min(m.alb+m.emit*.1f,1.f);aN+=m.n;aZ+=dist;gotA=true;}
      if(any(m.emit>0)){ bool cnt=specPath||h.mat==M_WALL||h.mat==M_LANTERN||h.mat==M_LHOUSE; if(h.mat==M_LANTERN&&diff>0)cnt=false; if(cnt){ float3 e=m.emit; if(diff>0)e=min(e,float3(8)); L+=thr*e; } if(h.mat==M_LAMP||h.mat==M_LANTERN)break; }
      bool inside=land; { float3 c=thr*direct(h.p,ng,m,v,true,inside,R,T,u,s,roomK); if(diff>0)c=min(c,float3(12)); L+=c; }
      if(diff>=(land?2:3)){ // эмбиент вместо последнего отскока
        break; }
      // --- продолжение пути
      float3 F0=mix(float3(m.f0),m.alb,m.metal); float cv=saturate(dot(m.n,v)); float3 Fv=F0+(max(float3(1-m.rough),F0)-F0)*pow(1-cv,5.f); 
      if(m.coat>0&&rnd(s)<m.coat*(.04f+.96f*pow(1-cv,5.f))){ rd=reflect(rd,sampH(m.n,.045f,rnd(s),rnd(s))); if(dot(rd,ng)<=0)break; ro=h.p+ng*.004f*(land?1:8); diff++; specPath=true; if(diff>1)specPath=false; continue; }
      float ps=m.trans>0?0:clamp(lum(Fv)/(lum(Fv)+lum(m.alb*(1-m.metal))+1e-4f),.08f,1.f); if(m.metal>.5f)ps=1; if(m.trans>0)ps=0;
      if(land&&m.rough>.5f)ps=0;
      if(rnd(s)<ps){ float a=max(.02f,m.rough*m.rough); float3 hh=sampH(m.n,a,rnd(s),rnd(s)); rd=reflect(rd,hh); float nl=dot(m.n,rd); if(nl<=0||dot(rd,ng)<=0)break; float vh=saturate(dot(v,hh)); float3 F=F0+(1-F0)*pow(1-vh,5.f); float nh=saturate(dot(m.n,hh)); thr*=F*G1(nl,a)*G1(max(cv,.03f),a)*vh/(nh*max(cv,.03f)+1e-5f)/ps; specPath=m.rough<=.25f; }
      else { float3 n2=m.n; if(m.trans>0){ if(dot(n2,v)<0)n2=-n2; if(rnd(s)<m.trans)n2=-n2; } rd=cosHemi(n2,rnd(s),rnd(s)); if(m.trans==0&&dot(rd,ng)<=0)rd=reflect(rd,ng); thr*=m.alb*(m.trans>0?1.05f:(1-m.metal))/max(1e-3f,1-ps); specPath=false; }
      ro=h.p+(dot(rd,ng)>0?ng:-ng)*(land?.002f+.0004f*dist:.03f); diff++;
      float pc=max(thr.x,max(thr.y,thr.z)); if(pc<.004f)break; if(diff>1){ float pp=min(.95f,pc*1.5f); if(rnd(s)>pp)break; thr/=pp; }
    }
    if(any(isnan(L))||any(isinf(L)))L=0; L=min(L,float3(400));
    uint half_=(si&1)*npx; acc[half_+px]+=float4(L,1); acc[2*npx+px]+=float4(aAlb,1); acc[3*npx+px]+=float4(aN,aZ);
  } (void)bokehPin;
}

// ================= шумодав: совместный NLM по двум половинам =================
struct DNP { uint W,H; int R,F; float k,ka,kn,kz; };
static float3 tmp_(float3 c){return c/(1+lum(c)*.25f);} 
kernel void dnPrep(device const float4 *acc [[buffer(0)]], constant DNP &P [[buffer(1)]], device float4 *A [[buffer(2)]], device float4 *B [[buffer(3)]], device float4 *alb [[buffer(4)]], device float4 *nrm [[buffer(5)]], device float *var [[buffer(6)]], uint2 id [[thread_position_in_grid]]){
  uint n=P.W*P.H,i=id.y*P.W+id.x; float4 a=acc[i],b=acc[n+i]; float3 ca=a.rgb/max(1.f,a.w),cb=b.rgb/max(1.f,b.w); A[i]=float4(ca,1);B[i]=float4(cb,1); float4 q=acc[2*n+i]; alb[i]=float4(q.rgb/max(1.f,q.w),1); float4 m=acc[3*n+i]; nrm[i]=m/max(1.f,q.w); float3 d=tmp_(ca)-tmp_(cb); var[i]=dot(d,d)/3*.5f; }
kernel void dnVar(device const float *v [[buffer(0)]], constant DNP &P [[buffer(1)]], device float *o [[buffer(2)]], uint2 id [[thread_position_in_grid]]){ float s=0,w=0; for(int y=-3;y<=3;y++)for(int x=-3;x<=3;x++){int2 q=int2(id)+int2(x,y);if(any(q<0)||q.x>=int(P.W)||q.y>=int(P.H))continue;s+=v[q.y*P.W+q.x];w+=1;} o[id.y*P.W+id.x]=s/w; }
// фильтрует X по весам из Y
kernel void dnNLM(device const float4 *X [[buffer(0)]], constant DNP &P [[buffer(1)]], device const float4 *Y [[buffer(2)]], device const float *var [[buffer(3)]], device const float4 *alb [[buffer(4)]], device const float4 *nrm [[buffer(5)]], device float4 *O [[buffer(6)]], uint2 id [[thread_position_in_grid]]){
  int W=P.W,H=P.H; int i=id.y*W+id.x; float3 s=0; float w=0; float4 a0=alb[i],n0=nrm[i]; float v0=var[i]; int F=P.F;
  for(int dy=-P.R;dy<=P.R;dy++)for(int dx=-P.R;dx<=P.R;dx++){ int2 q=int2(id)+int2(dx,dy); if(q.x<0||q.y<0||q.x>=W||q.y>=H)continue; int j=q.y*W+q.x; float d=0,c=0; for(int y=-F;y<=F;y++)for(int x=-F;x<=F;x++){ int2 a=clamp(int2(id)+int2(x,y),int2(0),int2(W-1,H-1)),b=clamp(q+int2(x,y),int2(0),int2(W-1,H-1)); int ia=a.y*W+a.x,ib2=b.y*W+b.x; float3 e=tmp_(Y[ia].rgb)-tmp_(Y[ib2].rgb); float va=var[ia],vb2=var[ib2]; d+=(dot(e,e)/3-(va+min(va,vb2)))/(1e-7f+P.k*P.k*(va+vb2)); c+=1; }
    float wc=exp(-max(0.f,d/c)); float3 ea=a0.rgb-alb[j].rgb; float3 en=n0.xyz-nrm[j].xyz; float ez=(n0.w-nrm[j].w)/(max(n0.w,1e-3f)); float wf=exp(-max(dot(ea,ea)*P.ka,max(dot(en,en)*P.kn,ez*ez*P.kz))); float ww=min(wc,wf); if(dx==0&&dy==0)ww=1; s+=X[j].rgb*ww; w+=ww; }
  O[i]=float4(s/w,1); (void)v0; }
kernel void dnMerge(device const float4 *A [[buffer(0)]], constant DNP &P [[buffer(1)]], device const float4 *B [[buffer(2)]], texture2d<float,access::write> o [[texture(0)]], uint2 id [[thread_position_in_grid]]){ uint i=id.y*P.W+id.x; o.write(float4(.5f*(A[i].rgb+B[i].rgb),1),id); }

// ================= макро экрана =================
struct MacP { float4 cp,cr,cu,cf; float4 cp1,cr1,cu1,cf1; float4 q; float4 g; }; // q: время, spp, texW, texH ; g: ширина px в мире, glow, white, seed
static float3 lcd(float2 x,texture2d<float> tx,constant MacP &P){ float2 c=floor(x); float2 f=x-c; if(any(c<0)||c.x>=P.q.z||c.y>=P.q.w)return 0; float3 t=tx.read(uint2(c)).rgb; t=t*t; t+=.0035f; float3 r=0; float sx=f.x*3; int k=min(2,int(sx)); float a=sx-k; float m=sst(.06f,.20f,a)*sst(.94f,.80f,a)*sst(.05f,.13f,f.y)*sst(.95f,.87f,f.y); float ch=sst(.80f,.86f,f.y)*sst(.34f,.28f,f.x); m*=1-ch*.85f; r[k]=t[k]*m*4.1f; return r; }
kernel void macro(texture2d<float> tx [[texture(0)]], texture2d<float,access::write> o [[texture(1)]], texture3d<float> nz [[texture(2)]], constant MacP &P [[buffer(0)]], uint2 id [[thread_position_in_grid]]){
  float2 sz=float2(o.get_width(),o.get_height()); float3 L=0; int spp=int(P.q.y);
  for(int i=0;i<spp;i++){ uint s=hashu((id.y*8192u+id.x)*977u+hashu(uint(i)*131u+uint(P.g.w)*7u)); float tm=rnd(s); float4 cp=mix(P.cp,P.cp1,tm),cr=mix(P.cr,P.cr1,tm),cu=mix(P.cu,P.cu1,tm),cf=mix(P.cf,P.cf1,tm); float2 q=(float2(id)+.5f+(float2(rnd(s)+rnd(s),rnd(s)+rnd(s))-1)*.7f)/sz*2-1; float3 d=normalize(cf.xyz+cr.xyz*q.x*cp.w*cr.w-cu.xyz*q.y*cp.w); float a=2*PI*rnd(s),r=sqrt(rnd(s))*cu.w; float3 of=cr.xyz*cos(a)*r+cu.xyz*sin(a)*r; float ft=cf.w/dot(d,normalize(cf.xyz)); float3 ro=cp.xyz+of; float3 rd=normalize(cp.xyz+d*ft-ro);
    if(rd.z<0){ float t=-ro.z/rd.z; float3 p=ro+rd*t; float2 x=float2(p.x,-p.y)/P.g.x; float c=saturate(-rd.z); float3 e=lcd(x,tx,P)*pow(c,.6f); L+=e; float F=.04f+.96f*pow(1-c,5.f); float3 rr=reflect(rd,float3(0,0,1)); float w=exp(-pow(length(rr.xy-float2(-.55f,.55f))*2.4f,2.f)); L+=F*float3(.20f,.26f,.38f)*w*.5f; float dust=sst(.80f,.86f,nz.sample(sRep,float3(p.xy*.9f,.3f),level(0)).w); L+=dust*float3(.010f,.012f,.018f); } }
  o.write(float4(L/spp*P.g.y,1),id); }

// ================= плёнка =================
kernel void bloomDown(texture2d<float> i [[texture(0)]], texture2d<float,access::write> o [[texture(1)]], constant float4 &P [[buffer(0)]], uint2 id [[thread_position_in_grid]]){ float2 uv=(float2(id)+.5f)/float2(o.get_width(),o.get_height()); float2 t=1/float2(i.get_width(),i.get_height()); float3 s=0; float w=0; for(int y=-2;y<=2;y++)for(int x=-2;x<=2;x++){float g=exp(-(x*x+y*y)*.32f); float3 c=i.sample(sClamp,uv+float2(x,y)*t*1.0f,level(0)).rgb; if(P.x>0){ c=min(c,float3(P.y)); } s+=c*g;w+=g;} o.write(float4(s/w,1),id); }
struct PoP { float4 e; float4 bl; float4 gr; float4 fade; float4 lift; float4 ov; }; // e: exposure, vignette, grain, seed ; bl: сила, -, ca, contrast ; gr: сатурация, темп, tint, - ; fade: rgb,a ; ov: overlay alpha
static float3 aces(float3 x){ const float3x3 A=float3x3(float3(.59719f,.07600f,.02840f),float3(.35458f,.90834f,.13383f),float3(.04823f,.01566f,.83777f)); const float3x3 B=float3x3(float3(1.60475f,-.10208f,-.00327f),float3(-.53108f,1.10813f,-.07276f),float3(-.07367f,-.00605f,1.07602f)); x=A*x; x=(x*(x+.0245786f)-.000090537f)/(x*(.983729f*x+.4329510f)+.238081f); return saturate(B*x); }
kernel void post(texture2d<float> hdr [[texture(0)]], array<texture2d<float>,8> bl [[texture(1)]], texture2d<float> ov [[texture(10)]], texture2d<float,access::write> o [[texture(11)]], constant PoP &P [[buffer(0)]], uint2 id [[thread_position_in_grid]]){
  float2 sz=float2(o.get_width(),o.get_height()); float2 uv=(float2(id)+.5f)/sz; float2 c=uv-.5f; float ca=P.bl.z*dot(c,c); float3 x; x.r=hdr.sample(sClamp,uv+c*ca,level(0)).r; x.g=hdr.sample(sClamp,uv,level(0)).g; x.b=hdr.sample(sClamp,uv-c*ca,level(0)).b;
  float3 b=0; const float wt[8]={.10f,.13f,.15f,.16f,.15f,.13f,.10f,.08f}; for(int i=0;i<8;i++) b+=bl[i].sample(sClamp,uv,level(0)).rgb*wt[i]*float3(1.0f,.92f,.84f); 
  // анаморфный намёк
  x=mix(x,b,P.bl.x); x*=P.e.x; float asp=sz.x/sz.y; float r2=dot(c*float2(asp*.75f,1),c*float2(asp*.75f,1)); x*=1-P.e.y*sst(.10f,.75f,r2*1.5f); x*=float3(1+P.gr.y,1,1-P.gr.y); x+=P.lift.rgb; 
  float l=lum(x); x=max(float3(0),mix(float3(l),x,P.gr.x)); x=aces(x*.92f); x=pow(x,float3(1/2.2f)); x=mix(x,x*x*(3-2*x),P.bl.w); x=mix(x,P.fade.rgb,P.fade.a);
  uint s=hashu(id.x*1973u+id.y*9277u+uint(P.e.w)*26699u); float g=(rnd(s)+rnd(s)+rnd(s))/1.5f-1; x+=g*P.e.z*(1-.6f*lum(x)); 
  if(P.ov.x>0){ float4 t=ov.sample(sClamp,uv,level(0)); x=x*(1-t.a*P.ov.x)+t.rgb*P.ov.x; }
  o.write(float4(saturate(x),1),id); }
