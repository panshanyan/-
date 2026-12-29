#include <math.h>
#include <stdlib.h>
#include <string.h>
typedef struct{float z;int i;}Z;static int cmp(const void*a,const void*b){float x=((Z*)a)->z,y=((Z*)b)->z;return x<y?-1:x>y;}
void render(int n,const float*P,const float*Q,const float*S,const float*A,const float*C,const float*R,const float*t,float f,int W,int H,float*out){
 Z*o=malloc(n*sizeof(Z));int m=0;for(int i=0;i<n;i++){float z=R[6]*P[3*i]+R[7]*P[3*i+1]+R[8]*P[3*i+2]+t[2];if(z>.02&&A[i]>.004){o[m].z=z;o[m++].i=i;}}
 qsort(o,m,sizeof(Z),cmp);float*T=malloc(W*H*4);for(int i=0;i<W*H;i++)T[i]=1;memset(out,0,W*H*12);
 for(int k=0;k<m;k++){int i=o[k].i;float z=o[k].z;const float*p=P+3*i,*q=Q+4*i,*s=S+3*i;
  float x=R[0]*p[0]+R[1]*p[1]+R[2]*p[2]+t[0],y=R[3]*p[0]+R[4]*p[1]+R[5]*p[2]+t[1];float u=f*x/z+W/2.f,v=f*y/z+H/2.f;if(u<-300||u>W+300||v<-300||v>H+300)continue;
  float w=q[0],a=q[1],b=q[2],c=q[3];float M[9]={1-2*(b*b+c*c),2*(a*b-w*c),2*(a*c+w*b),2*(a*b+w*c),1-2*(a*a+c*c),2*(b*c-w*a),2*(a*c-w*b),2*(b*c+w*a),1-2*(a*a+b*b)};
  float xx=.3f,xy=0,yy=.3f;for(int j=0;j<3;j++){float d[3];for(int r=0;r<3;r++)d[r]=(R[3*r]*M[j]+R[3*r+1]*M[3+j]+R[3*r+2]*M[6+j])*s[j];float g=f*(d[0]-x/z*d[2])/z,h=f*(d[1]-y/z*d[2])/z;xx+=g*g;xy+=g*h;yy+=h*h;}
  float D=xx*yy-xy*xy;if(D<=0)continue;float rx=3*sqrtf(xx),ry=3*sqrtf(yy);if(rx>600)rx=600;if(ry>600)ry=600;int x0=u-rx,x1=u+rx+1,y0=v-ry,y1=v+ry+1;if(x0<0)x0=0;if(y0<0)y0=0;if(x1>=W)x1=W-1;if(y1>=H)y1=H-1;
  float ia=yy/D,ib=-xy/D,ic=xx/D;for(int Y=y0;Y<=y1;Y++){float dy=Y+.5f-v;for(int X=x0;X<=x1;X++){float*tt=T+Y*W+X;if(*tt<.004f)continue;float dx=X+.5f-u,e=ia*dx*dx+2*ib*dx*dy+ic*dy*dy;if(e>9)continue;float al=A[i]*expf(-.5f*e);float g=al**tt;float*O=out+3*(Y*W+X);O[0]+=g*C[3*i];O[1]+=g*C[3*i+1];O[2]+=g*C[3*i+2];*tt*=1-al;}}}
 free(o);free(T);}
