// Reads the unpacked walking map (nav<m>.bin) into one directed graph of cells and floors.
#pragma once
#include <cstdio>
#include <cstdlib>
#include <cstdint>
#include <cmath>
#include <vector>
#include <cstring>
#include <string>
#include <array>
#include <queue>
#include <algorithm>
#include <functional>
using namespace std;
typedef unsigned char u8; typedef uint32_t u32;
static const double TILE=1600.0/3;
static const int DX[8]={1,-1,0,0,1,1,-1,-1}, DY[8]={0,0,1,-1,1,-1,1,-1};
static int B64[256];
static void initB64(){ const char*a="ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"; for(int i=0;i<256;i++)B64[i]=-1; for(int i=0;i<64;i++)B64[(u8)a[i]]=i; }
static inline int num(const vector<u8>&s,size_t i,int w){ int v=0; for(int k=0;k<w;k++) v=v*64+B64[s[i+k]]; return v; }
struct Link{ int to; float dist; bool step; }; // dist in yards; step = a normal step, priced by the ground at both ends
struct Nav{
  int cx0,cy0,nx,ny,C; float swim,zstep; double cs,x0,y0;
  vector<int> off;              // first node of each tile, -1 without data
  int total=0;
  vector<u8> val,mask;          // per node (mask: base-to-base steps, base cells only)
  vector<short> z;              // height in yards
  vector<int> cellOf;           // local cell of a node
  vector<int> tileOf;
  vector<vector<pair<int,int>>> firstFloor; // per tile: cell -> (first floor node local, count) for cells with floors
  vector<vector<int>> ff;       // per tile, per cell: first floor local node or -1
  vector<signed char> ground;   // per base cell node: ground layer (0 base, i floor, -1 none)
  vector<int> linkStart; vector<Link> links; // the rest (floors, drops)
  vector<array<int,2>> raw; 
  int N;
  double X(int n)const{ int k=tileOf[n],c=cellOf[n]; return x0+(k/ny)*TILE+(c/C+0.5)*cs; }
  double Y(int n)const{ int k=tileOf[n],c=cellOf[n]; return y0+(k%ny)*TILE+(c%C+0.5)*cs; }
  int nodeAt(int k,int cell,int layer)const{ // global node or -1
    if(k<0||off[k]<0) return -1;
    if(layer==0) return val[off[k]+cell]? off[k]+cell : -1;
    int f=ff[k].empty()?-1:ff[k][cell]; if(f<0) return -1;
    int n=f+layer-1; if(off[k]+n>=(k+1<(int)off.size()? tileEnd(k):total)) return -1;
    return cellOf[off[k]+n]==cell? off[k]+n : -1;
  }
  vector<int> tEnd; int tileEnd(int k)const{ return tEnd[k]; }
  bool locate(double x,double y,int&k,int&cell)const{
    double gx=(x-x0)/TILE, gy=(y-y0)/TILE; int a=floor(gx),b=floor(gy); if(a<0||b<0||a>=nx||b>=ny) return false;
    k=a*ny+b; int lx=min(C-1,(int)((gx-a)*C)), ly=min(C-1,(int)((gy-b)*C)); cell=lx*C+ly; return true;
  }
  float W=2.0f; // what a yard of swimming counts
  vector<float> wt; // what a yard on this node counts
  void weigh(){ wt.assign(total,1); for(int i=0;i<total;i++) if(val[i]==2) wt[i]=W; }
  float stepCost(int a,int b,int d)const{ return (float)(cs*(d<4?1:M_SQRT2)*(wt[a]+wt[b])/2); }
  template<class F> void each(int n,F f)const{ // f(to,cost)
    int k=tileOf[n], c=cellOf[n], loc=n-off[k];
    if(loc<N){ int m=mask[n]; int lx=c/C,ly=c%C; for(int d=0;d<8;d++) if(m>>d&1){ int tx=lx+DX[d],ty=ly+DY[d],kk=k; if(tx<0){tx+=C;kk-=ny;} else if(tx>=C){tx-=C;kk+=ny;} if(ty<0){ if(kk%ny==0) continue; ty+=C;kk-=1;} else if(ty>=C){ if(kk%ny==ny-1) continue; ty-=C;kk+=1;}
        if(kk<0||kk>=nx*ny||off[kk]<0) continue; int t=off[kk]+tx*C+ty; if(!val[t]) continue; f(t,stepCost(n,t,d)); } }
    for(int i=linkStart[n];i<linkStart[n+1];i++){ const Link&l=links[i]; f(l.to, l.step? l.dist*(wt[n]+wt[l.to])/2 : l.dist); }
  }
  long unresolved=0, resolved=0;
  // Ways that Classic's ground doesn't have: a portal you walk into, a lift, a pier or a stair Forever has built. Each is a line of spots,
  // the next one so many yards on (0: as far as it is). (Dec 26: Darnassus hangs on nothing but its portal, so the whole city was missing
  // from the map, and the arrow led out through its walls. Thunder Bluff hangs on its lifts, Stormwind's harbor is new.)
  struct Spot{ double x,y,z; float yards; };
  int nearest(const Spot&s,double r=14){ int b=-1; double bd=1e9; int q=ceil(r/cs)+1; for(int a=-q;a<=q;a++) for(int e=-q;e<=q;e++){ int k,c; if(!locate(s.x+a*cs,s.y+e*cs,k,c)||off[k]<0) continue; for(int i=off[k];i<tEnd[k];i++) if(cellOf[i]==c&&val[i]){ double h=hypot(X(i)-s.x,Y(i)-s.y); if(h>r) continue; h+=fabs(z[i]-s.z)*0.6+(val[i]==2?4:0); if(h<bd){ bd=h; b=i; } } } return b; }
  void plank(const Spot&a,const Spot&b){ int m=ceil(hypot(a.x-b.x,a.y-b.y)/(cs/2)); for(int t=0;t<=m;t++){ int k,c; if(locate(a.x+(b.x-a.x)*t/m,a.y+(b.y-a.y)*t/m,k,c)&&off[k]>=0&&val[off[k]+c]==2) val[off[k]+c]=1; } }
  int built(const char*file,int cont){ FILE*f=fopen(file,"r"); if(!f) return -1; char l[256]; vector<Spot> v; int prev=-1,bad=0; vector<array<int,2>> pairs; vector<float> yards; Spot last{}; bool line=false,wood=false;
    while(fgets(l,sizeof l,f)){ int c; char kind[16]; Spot s; if(l[0]=='#'||l[0]=='\n') continue; if(sscanf(l,"way %d %15s",&c,kind)==2){ line=c==cont; wood=!strcmp(kind,"pier"); prev=-1; continue; } if(!line||sscanf(l,"%lf %lf %lf %f",&s.x,&s.y,&s.z,&s.yards)!=4) continue;
      if(prev>=0&&wood) plank(last,s); int u=nearest(s); if(u<0){ bad++; fprintf(stderr,"  no ground at %.0f %.0f\n",s.x,s.y); } else if(prev>=0&&u!=prev){ pairs.push_back({prev,u}); yards.push_back(s.yards>0?s.yards:hypot(X(u)-X(prev),Y(u)-Y(prev))); } if(u>=0) prev=u; last=s; }
    fclose(f); vector<vector<Link>> add(total); for(size_t i=0;i<pairs.size();i++){ add[pairs[i][0]].push_back({pairs[i][1],yards[i],false}); add[pairs[i][1]].push_back({pairs[i][0],yards[i],false}); }
    vector<Link> L; vector<int> S(total+1,0); L.reserve(links.size()+2*pairs.size()); for(int i=0;i<total;i++){ for(int e=linkStart[i];e<linkStart[i+1];e++) L.push_back(links[e]); for(auto&x:add[i]) L.push_back(x); S[i+1]=L.size(); } links.swap(L); linkStart.swap(S); return bad; }
  bool load(const char*path){
    FILE*fp=fopen(path,"rb"); if(!fp) return false; int h[5]; float g[2]; if(fread(h,4,5,fp)!=5||fread(g,4,2,fp)!=2) return false; cx0=h[0];cy0=h[1];nx=h[2];ny=h[3];C=h[4];swim=g[0];zstep=g[1];
    N=C*C; cs=TILE/C; x0=cx0*TILE; y0=cy0*TILE; int K=nx*ny; off.assign(K,-1); tEnd.assign(K,0); ff.resize(K);
    vector<array<vector<u8>,4>> f(K);
    for(int k=0;k<K;k++) for(int j=0;j<4;j++){ int n; if(fread(&n,4,1,fp)!=1) return false; f[k][j].resize(n); if(n&&fread(f[k][j].data(),1,n,fp)!=(size_t)n) return false; }
    fclose(fp);
    // pass 1: nodes
    for(int k=0;k<K;k++) if(!f[k][0].empty()){ off[k]=total; auto&s=f[k][2]; if(!s.empty()&&s[0]!=58){ if(num(s,0,3)||num(s,3,3)||num(s,6,3)||num(s,9,3)){fprintf(stderr,"tile %d: floors in another layout\n",k);exit(1);} s.clear(); } int cnt=s.empty()?0:num(s,1,3); total+=N+cnt; tEnd[k]=total; }
    val.assign(total,0); mask.assign(total,0); z.assign(total,0); cellOf.assign(total,0); tileOf.assign(total,0); ground.assign(total,0);
    struct Raw{int from; int k,cell,layer; float cost; int d;}; vector<Raw> raws;
    for(int k=0;k<K;k++) if(off[k]>=0){ int o=off[k];
      for(int i=o;i<tEnd[k];i++) tileOf[i]=k; for(int c=0;c<N;c++) cellOf[o+c]=c;
      { const auto&s=f[k][0]; int cnt=B64[s[0]]; vector<int> pal(cnt); for(int e=0;e<cnt;e++) pal[e]=num(s,1+e*2,2); size_t i=1+cnt*2; int n=0,v=0,m=0; while(i<s.size()){ int sym=B64[s[i++]]; if(sym>=48){ for(int r=48;r<=sym;r++){ val[o+n]=v;mask[o+n]=m;n++; } } else { int code; if(sym==47){code=num(s,i,2);i+=2;} else code=pal[sym]; v=code/256;m=code%256; val[o+n]=v;mask[o+n]=m;n++; } } if(n!=N){fprintf(stderr,"tile %d: %d cells\n",k,n);exit(1);} }
      { const auto&s=f[k][1]; size_t pos=0; int rep=0,delta=0,last=0; for(int a=0;a<N;a++) if(val[o+a]){ int pred= (a%C>0&&val[o+a-1])? z[o+a-1]/(int)zstep : (a>=C&&val[o+a-C])? z[o+a-C]/(int)zstep : last; int v; if(rep>0){rep--;v=pred+delta;} else { int sym=B64[s[pos]]; if(sym==47){ v=num(s,pos+1,2)-2048; pos+=3; } else { delta=sym-23; pos++; while(pos<s.size()&&B64[s[pos]]>=48){ rep+=B64[s[pos]]-47; pos++; } v=pred+delta; } } last=v; z[o+a]=v*(int)zstep; } }
      { const auto&s=f[k][3]; int cell=-1; size_t pos=0; while(pos<s.size()){ int sym=B64[s[pos++]]; if(sym<63) cell+=sym+1; else { cell+=64+num(s,pos,3); pos+=3; } sym=B64[s[pos++]]; ground[o+cell]= sym==63?-1:sym+1; } }
      const auto&s=f[k][2]; if(s.empty()) continue;
      ff[k].assign(N,-1); int cnt=num(s,1,3); size_t p=4; int lz=0; vector<u8> fm(cnt); size_t pos=4+4*(size_t)cnt; int lc=0;
      for(int i=0;i<cnt;i++){ val[o+N+i]=s[p+i]; lz=(lz+s[p+cnt+i]+256*s[p+2*cnt+i])%4096; z[o+N+i]=lz-2048; fm[i]=s[p+3*cnt+i]; int sym=B64[s[pos++]]; if(sym<63) lc+=sym; else { lc+=63+num(s,pos,3); pos+=3; } cellOf[o+N+i]=lc; if(ff[k][lc]<0) ff[k][lc]=N+i; }
      int cb=num(s,pos,3); pos+=3; size_t bm=pos; pos+=cb; vector<int> base(cb); int node=0; for(int i=0;i<cb;i++){ int d=B64[s[pos++]]; if(d==63){ d=63+num(s,pos,3); pos+=3; } node+=d; base[i]=node; }
      size_t ov=pos+3, ovEnd=ov+num(s,pos,3); pos=ovEnd; long ordinal=0,next=0; auto adv=[&](){ if(ov>=ovEnd){ next=1L<<60; return; } int d=B64[s[ov++]]; if(d==63){ d=63+num(s,ov,3); ov+=3; } next+=d; }; adv();
      auto add=[&](int from,int dx,int dy,int layer,float cost,int d){ int c=cellOf[o+from]; int tx=c/C+dx,ty=c%C+dy,kk=k; if(tx<0){tx+=C;kk-=ny;} else if(tx>=C){tx-=C;kk+=ny;} bool edge=false; if(ty<0){ if(k%ny==0) edge=true; ty+=C;kk-=1;} else if(ty>=C){ if(k%ny==ny-1) edge=true; ty-=C;kk+=1;} if(edge||kk<0||kk>=K||off[kk]<0) return; raws.push_back({o+from,kk,tx*C+ty,layer,cost,d}); };
      auto landing=[&](int from,int d,size_t q){ int l=B64[s[q++]]; if(l==0){ int n=num(s,q,2); q+=2; for(int i=0;i<n;i++) add(from,DX[d],DY[d],B64[s[q++]],0,d); } else for(int b=0;b<6;b++) if(l>>b&1) add(from,DX[d],DY[d],b,0,d); return q; };
      auto directed=[&](int from,int bits){ if(!bits) return; int c=cellOf[o+from],x=c/C,y=c%C; for(int d=0;d<8;d++) if(bits>>d&1){ int layer=-1; int tx=x+DX[d],ty=y+DY[d]; if(tx>=0&&ty>=0&&tx<C&&ty<C){ int t=tx*C+ty; int first=ff[k][t]; if(from<N){ if(first>=0 && !(first+1<N+cnt && cellOf[o+first+1]==t)) layer=1; } else if(first<0) layer=0; }
          if(layer<0) pos=landing(from,d,pos); else { ordinal++; if(ordinal==next){ ov=landing(from,d,ov); adv(); } else add(from,DX[d],DY[d],layer,0,d); } } };
      for(int i=0;i<cnt;i++) directed(N+i,fm[i]);
      for(int i=0;i<cb;i++) directed(base[i],s[bm+i]);
      size_t q=pos+1; int dr=num(s,q,3); q+=3; int dn=0; for(int i=0;i<dr;i++){ dn=(dn+s[q+i]+256*s[q+dr+i]+65536*s[q+2*dr+i])%262144; int xy=s[q+3*dr+i]; int dx=xy/16-8,dy=xy%16-8; int layer=s[q+4*dr+i]; int cost=s[q+5*dr+i]+256*s[q+6*dr+i]; add(dn,dx,dy,layer,(float)(cost%2048),-1); }
    }
    // pass 2: resolve
    vector<int> cntOut(total+1,0); vector<pair<int,Link>> tmp; tmp.reserve(raws.size());
    for(auto&r:raws){ int t=nodeAt(r.k,r.cell,r.layer); if(t<0){unresolved++;continue;} resolved++; float c=r.cost; if(r.d>=0) c=(float)(cs*(r.d<4?1:M_SQRT2)); tmp.push_back({r.from,{t,c,r.d>=0}}); }
    linkStart.assign(total+1,0); for(auto&t:tmp) linkStart[t.first+1]++; for(int i=0;i<total;i++) linkStart[i+1]+=linkStart[i]; links.resize(tmp.size()); vector<int> at(linkStart.begin(),linkStart.end()-1); for(auto&t:tmp) links[at[t.first]++]=t.second;
    weigh(); return true;
  }
};
