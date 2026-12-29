#include "/home/claude/wf-main/tools/ways/nav.h"
#include <map>
int main(){ initB64(); map<int,Nav*> navs; int m; double x,y,z; char tag[64];
  while(scanf("%63s %d %lf %lf %lf",tag,&m,&x,&y,&z)==5){ if(!navs.count(m)){ Nav*n=new Nav(); char p[99]; sprintf(p,"/home/claude/work/nav9/nav%d.bin",m); if(!n->load(p)) return 1; navs[m]=n; }
    Nav&n=*navs[m]; int k,cell; if(!n.locate(x,y,k,cell)||n.off[k]<0){ printf("%s -1 0 999 0\n",tag); continue; }
    int node=n.nodeAt(k,cell,0); int v=node<0?0:n.val[node]; int nz=node<0?0:n.z[node];
    if(v!=2){ double wd=999; int wz=0; for(int r=0;r<=10&&wd>900;r++) for(int a=-r;a<=r;a++) for(int b=-r;b<=r;b++){ if(max(abs(a),abs(b))!=r) continue; int k2,c2; if(!n.locate(x+a*n.cs,y+b*n.cs,k2,c2)||n.off[k2]<0) continue; int t=n.nodeAt(k2,c2,0); if(t>=0&&n.val[t]==2&&hypot(a*n.cs,b*n.cs)<wd){ wd=hypot(a*n.cs,b*n.cs); wz=n.z[t]; } } printf("%s %d %d %.0f %d\n",tag,v,nz,wd,wz); continue; }
    double best=999; for(int r=0;r<=14&&best>900;r++) for(int a=-r;a<=r;a++) for(int b=-r;b<=r;b++){ if(max(abs(a),abs(b))!=r) continue; int k2,c2; double X=x+a*n.cs,Y=y+b*n.cs; if(!n.locate(X,Y,k2,c2)||n.off[k2]<0) continue; int t=n.nodeAt(k2,c2,0); if(t>=0&&n.val[t]!=2&&n.val[t]!=0) best=min(best,hypot(a*n.cs,b*n.cs)); }
    printf("%s %d %d %.0f %d\n",tag,v,nz,best,nz); } }
