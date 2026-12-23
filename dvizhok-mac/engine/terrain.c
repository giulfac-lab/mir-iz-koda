// Остров: тектонический подъём + речная эрозия (FastScape) + капельная эрозия. Без внешних данных.
#include <stdio.h>
#include <stdlib.h>
#include <math.h>
#include <string.h>
#include <stdint.h>
#define N 1024
#define M 2048
#define DOM 200.0f
// ===== ФОРМА ОСТРОВА. Вершины: x, z, ширина по x, ширина по z, сила. x вправо, z к камере, карта от -100 до 100.
// Один пик: {{8,-20,17,16,2.6f}}. Сила 0.7 холм, 1.5 гора, 2.6 острый пик; высшая точка всегда приводится к 44.
static const float VERSHINY[][5]={{12,-26,24,20,1.55f},{-33,-12,20,18,.95f},{46,-2,15,18,.7f}};
#define VERSHIN ((int)(sizeof VERSHINY/sizeof VERSHINY[0]))
#define RADIUS 73   // размер острова; больше 80 берег упрётся в край карты
// Мыс маяка зашит в точке x=-30, z=62 (ниже: cape и «мыс с маяком»). Двигаешь маяк LH в scene.swift: двигай и эти числа.
static uint32_t hs(uint32_t x){x^=x>>16;x*=0x7feb352dU;x^=x>>15;x*=0x846ca68bU;x^=x>>16;return x;}
static float h2(int x,int y,int s){return (hs((uint32_t)x*73856093u^(uint32_t)y*19349663u^(uint32_t)s*83492791u)&0xffffff)/16777215.f;}
static float vn(float x,float y,int s){ // gradient noise
  int xi=(int)floorf(x),yi=(int)floorf(y);float fx=x-xi,fy=y-yi;float r=0;
  float u=fx*fx*fx*(fx*(fx*6-15)+10),v=fy*fy*fy*(fy*(fy*6-15)+10);float g[4];
  for(int k=0;k<4;k++){int a=k&1,b=k>>1;float an=h2(xi+a,yi+b,s)*6.2831853f;g[k]=cosf(an)*(fx-a)+sinf(an)*(fy-b);}
  r=(g[0]*(1-u)+g[1]*u)*(1-v)+(g[2]*(1-u)+g[3]*u)*v;return r*1.5f;}
static float fbm(float x,float y,int o,int s){float a=.5,r=0;for(int i=0;i<o;i++){r+=a*vn(x,y,s+i);x=x*2.03f+13.1f;y=y*2.01f+7.7f;a*=.5f;}return r;}
static float ridged(float x,float y,int o,int s){float a=.5,r=0,w=1;for(int i=0;i<o;i++){float n=1-fabsf(vn(x,y,s+i));n*=n*w;w=n>1?1:n;r+=a*n;x=x*2.03f+3.1f;y=y*2.01f+5.7f;a*=.5f;}return r;}
static float sst(float a,float b,float x){float t=(x-a)/(b-a);t=t<0?0:t>1?1:t;return t*t*(3-2*t);}
static float *h,*U,*A;static int *rcv,*stk,*nd,*dl;static uint8_t *cl;
typedef struct{float k;int i;}He;static He*hp;static int hn;
static void push(float k,int i){int c=hn++;while(c){int p=(c-1)/2;if(hp[p].k<=k)break;hp[c]=hp[p];c=p;}hp[c].k=k;hp[c].i=i;}
static He pop(){He r=hp[0];He l=hp[--hn];int c=0;for(;;){int k=2*c+1;if(k>=hn)break;if(k+1<hn&&hp[k+1].k<hp[k].k)k++;if(hp[k].k>=l.k)break;hp[c]=hp[k];c=k;}hp[c]=l;return r;}
static const int dx8[8]={1,-1,0,0,1,1,-1,-1},dy8[8]={0,0,1,-1,1,-1,1,-1};
// обход от моря вверх: каждая клетка получает приёмник воды, порядок обхода = порядок решения
static int flood(int iter){int cnt=0;hn=0;memset(cl,0,N*N);
  for(int i=0;i<N*N;i++){int x=i%N,y=i/N;if(U[i]<=0||x==0||y==0||x==N-1||y==N-1){cl[i]=1;rcv[i]=i;h[i]=fminf(h[i],0);
     int edge=0;for(int k=0;k<8;k++){int a=x+dx8[k],b=y+dy8[k];if(a>=0&&b>=0&&a<N&&b<N&&U[b*N+a]>0)edge=1;}
     if(edge)push(h[i],i);else stk[cnt++]=i;}}
  while(hn){He e=pop();int i=e.i;stk[cnt++]=i;int x=i%N,y=i/N;
    for(int k=0;k<8;k++){int a=x+dx8[k],b=y+dy8[k];if(a<0||b<0||a>=N||b>=N)continue;int j=b*N+a;if(cl[j])continue;cl[j]=1;rcv[j]=i;
      h[j]=fmaxf(h[j],e.k+3e-5f);push(h[j],j);}}
  // крутейший спуск, если он реально ниже (иначе остаётся путь перелива)
  for(int i=0;i<N*N;i++){if(U[i]<=0)continue;int x=i%N,y=i/N;if(x==0||y==0||x==N-1||y==N-1)continue;float best=0;int bj=-1;
    for(int k=0;k<8;k++){int j=(y+dy8[k])*N+x+dx8[k];float jit=0.75f+0.5f*h2(i,k,iter);float s=(h[i]-h[j])/(k<4?1.f:1.41421f);if(s>0)s*=jit;if(s>best){best=s;bj=j;}}
    if(bj>=0)rcv[i]=bj;}
  return cnt;}
static void order(){ // топологический порядок от приёмников к истокам
  memset(nd,0,sizeof(int)*(N*N+1));for(int i=0;i<N*N;i++)if(rcv[i]!=i)nd[rcv[i]+1]++;for(int i=0;i<N*N;i++)nd[i+1]+=nd[i];
  int*w=malloc(sizeof(int)*N*N);memcpy(w,nd,sizeof(int)*N*N);for(int i=0;i<N*N;i++)if(rcv[i]!=i)dl[w[rcv[i]]++]=i;free(w);
  int c=0;for(int i=0;i<N*N;i++)if(rcv[i]==i)stk[c++]=i;for(int q=0;q<c;q++){int i=stk[q];for(int k=nd[i];k<nd[i+1];k++)stk[c++]=dl[k];}
  hn=c;}
int main(int ac,char**av){
  h=calloc(N*N,4);U=calloc(N*N,4);A=calloc(N*N,4);rcv=calloc(N*N,4);stk=calloc(N*N+1,4);nd=calloc(N*N+2,4);dl=calloc(N*N,4);cl=calloc(N*N,1);hp=malloc(sizeof(He)*N*N*2);
  float dx=DOM/N;
  for(int y=0;y<N;y++)for(int x=0;x<N;x++){float X=(x+.5f)*dx-100,Z=(y+.5f)*dx-100;
    float wx=X+14*fbm(X*.018f,Z*.018f,4,11),wz=Z+14*fbm(X*.018f,Z*.018f,4,31);
    // z>0 — к камере. Тело острова сзади, спереди бухта и два мыса
    float r=sqrtf(wx*wx*0.92f+(wz+8)*(wz+8)*1.12f);
    float m=RADIUS-r+16*fbm(X*.022f+4,Z*.022f,5,51);
    float bay=expf(-((wx-10)*(wx-10)/(17.f*17)+(wz-60)*(wz-60)/(26.f*26)));m-=52*bay;
    float cape=expf(-((X+30)*(X+30)/(9.f*9)+(Z-60)*(Z-60)/(17.f*17)));m=fmaxf(m,m+26*cape);
    float land=sst(2,34,m);
    float peak=0;for(int k=0;k<VERSHIN;k++){const float*q=VERSHINY[k];peak+=q[4]*expf(-((X-q[0])*(X-q[0])/(q[2]*q[2])+(Z-q[1])*(Z-q[1])/(q[3]*q[3])));}
    float rd=ridged(X*.021f+2,Z*.021f+9,4,71);
    U[y*N+x]=m>0?(0.05f+land*(0.10f+peak*(0.62f+0.85f*rd))):0;h[y*N+x]=m>0?0.02f*h2(x,y,5):-0.01f;}
  float K=0.0036f,dt=1.0f,mexp=0.46f;int IT=170;
  for(int it=0;it<IT;it++){flood(it);order();for(int i=0;i<N*N;i++)A[i]=dx*dx;
    for(int q=hn-1;q>=0;q--){int i=stk[q];if(rcv[i]!=i)A[rcv[i]]+=A[i];}
    for(int q=0;q<hn;q++){int i=stk[q];if(rcv[i]==i||U[i]<=0)continue;int j=rcv[i];float d=((i%N!=j%N)&&(i/N!=j/N))?1.41421f*dx:dx;
      float f=K*400*powf(A[i],mexp)*dt/d*0.1f;h[i]=(h[i]+dt*U[i]+f*h[j])/(1+f);
      float mx=h[j]+d*(0.34f+1.05f*sst(0.12f,0.95f,U[i]));if(h[i]>mx)h[i]=mx;}
    // лёгкая диффузия склонов
    if(it%4==3)for(int y=1;y<N-1;y++)for(int x=1;x<N-1;x++){int i=y*N+x;if(U[i]<=0)continue;float l=h[i-1]+h[i+1]+h[i-N]+h[i+N]-4*h[i];h[i]+=0.045f*l;}}
  float mxh=0;for(int i=0;i<N*N;i++)if(h[i]>mxh)mxh=h[i];fprintf(stderr,"max %f\n",mxh);
  float sc=44.f/mxh;for(int i=0;i<N*N;i++)h[i]*=sc;
  // 2048 + морское дно
  float*H=calloc(M*M,4),*F=calloc(M*M,4);
  // расстояние до берега (chamfer) для дна
  float*D=malloc(4*N*N);for(int i=0;i<N*N;i++)D[i]=U[i]>0?0:1e9f;
  for(int y=0;y<N;y++)for(int x=0;x<N;x++){int i=y*N+x;if(x)D[i]=fminf(D[i],D[i-1]+dx);if(y){D[i]=fminf(D[i],D[i-N]+dx);if(x)D[i]=fminf(D[i],D[i-N-1]+1.414f*dx);if(x<N-1)D[i]=fminf(D[i],D[i-N+1]+1.414f*dx);}}
  for(int y=N-1;y>=0;y--)for(int x=N-1;x>=0;x--){int i=y*N+x;if(x<N-1)D[i]=fminf(D[i],D[i+1]+dx);if(y<N-1){D[i]=fminf(D[i],D[i+N]+dx);if(x<N-1)D[i]=fminf(D[i],D[i+N+1]+1.414f*dx);if(x)D[i]=fminf(D[i],D[i+N-1]+1.414f*dx);}}
  {float*T=malloc(4*N*N);for(int p=0;p<60;p++){for(int y=1;y<N-1;y++)for(int x=1;x<N-1;x++){int i=y*N+x;T[i]=(4*D[i]+D[i-1]+D[i+1]+D[i-N]+D[i+N])/8;}for(int y=1;y<N-1;y++)for(int x=1;x<N-1;x++){int i=y*N+x;if(U[i]<=0)D[i]=T[i];}}free(T);}
  for(int i=0;i<N*N;i++)if(U[i]<=0)h[i]=-0.10f-0.17f*D[i]-7.5f*sst(3,26,D[i]);
  for(int y=0;y<M;y++)for(int x=0;x<M;x++){float fx=(x+.5f)*.5f-.5f,fy=(y+.5f)*.5f-.5f;int ix=(int)floorf(fx),iy=(int)floorf(fy);float tx=fx-ix,ty=fy-iy;float s=0,wsum=0;
    for(int b=-1;b<3;b++)for(int a=-1;a<3;a++){int X=ix+a,Y=iy+b;X=X<0?0:X>N-1?N-1:X;Y=Y<0?0:Y>N-1?N-1:Y;float ax=fabsf(a-tx),ay=fabsf(b-ty);
      #define BS(t) ((t)<1?(4-6*(t)*(t)+3*(t)*(t)*(t))/6:(t)<2?(2-(t))*(2-(t))*(2-(t))/6:0)
      float w=BS(ax)*BS(ay);s+=w*h[Y*N+X];wsum+=w;}
    float v=s/wsum;float X=(x+.5f)*DOM/M-100,Z=(y+.5f)*DOM/M-100;
    float k=sst(-1,6,v);v+=k*(0.75f*(ridged(X*.16f,Z*.16f,5,91)-.45f)+0.30f*fbm(X*.7f,Z*.7f,5,111))*(0.35f+0.65f*sst(4,24,v));
    v+=(1-k)*0.10f*fbm(X*.35f,Z*.35f,4,131);
    // мыс с маяком: ровная площадка с обрывом
    float dxm=X+30,dzm=Z-62;float rm=sqrtf(dxm*dxm*1.1f+dzm*dzm*0.62f)+1.6f*fbm(X*.35f,Z*.35f,4,151);
    float mk=1-sst(4.2f,7.0f,rm);float pl=4.3f+0.55f*fbm(X*.22f,Z*.22f,4,171)-0.035f*rm*rm*0.3f;v=v+(pl-v)*mk;
    H[y*M+x]=v;}
  // капельная эрозия
  {int R=3;float bw[7][7],bs=0;for(int b=-R;b<=R;b++)for(int a=-R;a<=R;a++){float d=sqrtf(a*a+b*b);float w=fmaxf(0,R-d);bw[b+R][a+R]=w;bs+=w;}
   uint32_t sd=12345;
   #define RND (sd=sd*1664525u+1013904223u,(sd>>8)/16777216.f)
   for(int n=0;n<1500000;n++){float px=4+RND*(M-9),py=4+RND*(M-9);if(H[(int)py*M+(int)px]<0.2f)continue;float dxx=0,dyy=0,sp=1,w=1,sed=0;
     for(int s=0;s<70;s++){int ix=(int)px,iy=(int)py;float u=px-ix,v=py-iy;int i=iy*M+ix;float a=H[i],b=H[i+1],c=H[i+M],d=H[i+M+1];
       float gx=(b-a)*(1-v)+(d-c)*v,gy=(c-a)*(1-u)+(d-b)*u;float hh=a*(1-u)*(1-v)+b*u*(1-v)+c*(1-u)*v+d*u*v;
       dxx=dxx*.08f-gx*.92f;dyy=dyy*.08f-gy*.92f;float l=sqrtf(dxx*dxx+dyy*dyy);if(l<1e-7f)break;dxx/=l;dyy/=l;float nx=px+dxx,ny=py+dyy;
       if(nx<4||ny<4||nx>M-6||ny>M-6)break;int jx=(int)nx,jy=(int)ny;float uu=nx-jx,vv=ny-jy;int j=jy*M+jx;
       float nh=H[j]*(1-uu)*(1-vv)+H[j+1]*uu*(1-vv)+H[j+M]*(1-uu)*vv+H[j+M+1]*uu*vv;float dh=nh-hh;F[i]+=w;
       float cap=fmaxf(-dh*10,0.01f)*sp*w*2.2f;
       if(sed>cap*0.1f||dh>0){float am=dh>0?fminf(dh,sed):(sed-cap*0.1f)*.3f;sed-=am;H[i]+=am*(1-u)*(1-v);H[i+1]+=am*u*(1-v);H[i+M]+=am*(1-u)*v;H[i+M+1]+=am*u*v;}
       else{float am=fminf((cap*0.1f-sed)*.28f,-dh);for(int bb=-R;bb<=R;bb++)for(int aa=-R;aa<=R;aa++)H[(iy+bb)*M+ix+aa]-=am*bw[bb+R][aa+R]/bs;sed+=am;}
       sp=sqrtf(fmaxf(0,sp*sp-dh*3));w*=.985f;px=nx;py=ny;if(nh<0)break;}}}
  // сток на 2048 — для рек и влажности: логарифм числа капель
  for(int i=0;i<M*M;i++)F[i]=logf(1+F[i]);
  FILE*f=fopen(av[1],"wb");fwrite(H,4,M*M,f);fwrite(F,4,M*M,f);fclose(f);
  float a=1e9,b=-1e9;for(int i=0;i<M*M;i++){a=fminf(a,H[i]);b=fmaxf(b,H[i]);}fprintf(stderr,"H %f..%f\n",a,b);
  // отмывка для просмотра
  if(ac>2){f=fopen(av[2],"wb");fprintf(f,"P5\n%d %d\n255\n",M,M);for(int y=0;y<M;y++)for(int x=0;x<M;x++){int i=y*M+x;float gx=x<M-1?H[i+1]-H[i]:0,gz=y<M-1?H[i+M]-H[i]:0;float dd=DOM/M;float n=1/sqrtf(gx*gx+gz*gz+dd*dd);float l=(gx*.6f+gz*.45f+dd*.62f)*n;int v=(int)(255*fmaxf(0,fminf(1,l)));if(H[i]<0)v=v/3;fputc(v,f);}fclose(f);}
  return 0;}
