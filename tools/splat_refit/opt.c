#include <math.h>
#include <stdlib.h>
#include <string.h>
typedef struct{float z;int i;}Z;
static void rsort(Z*a,int n){Z*b=malloc(n*sizeof(Z));for(int s=0;s<32;s+=11){int c[2049]={0};for(int i=0;i<n;i++){unsigned k;memcpy(&k,&a[i].z,4);c[((k>>s)&2047)+1]++;}for(int i=0;i<2048;i++)c[i+1]+=c[i];for(int i=0;i<n;i++){unsigned k;memcpy(&k,&a[i].z,4);b[c[(k>>s)&2047]++]=a[i];}Z*t=a;a=b;b=t;}
 /* 3 passes: result in a, original storage is b */ memcpy(b,a,n*sizeof(Z));free(a);}
typedef struct{int i,x0,x1,y0,y1;float u,v,a,b,c;}S;
/* tgt==NULL: only forward */
void run(int n,const float*P,const float*Q,const float*Sc,const float*A,const float*C,const float*R,const float*t,float f,int W,int H,float*out,const float*tgt,float*gc,float*gw,float*ga,float*gh){
 Z*o=malloc(n*sizeof(Z));int m=0;for(int i=0;i<n;i++){float z=R[6]*P[3*i]+R[7]*P[3*i+1]+R[8]*P[3*i+2]+t[2];if(z<=.04f)continue;float x=R[0]*P[3*i]+R[1]*P[3*i+1]+R[2]*P[3*i+2]+t[0],y=R[3]*P[3*i]+R[4]*P[3*i+1]+R[5]*P[3*i+2]+t[1];if(fabsf(f*x/z)>W*.75f+60||fabsf(f*y/z)>H*.75f+60)continue;o[m].z=z;o[m++].i=i;}
 rsort(o,m);S*L=malloc((m+1)*sizeof(S));int M=0;
 for(int k=0;k<m;k++){int i=o[k].i;float z=o[k].z;const float*p=P+3*i,*q=Q+4*i,*s=Sc+3*i;float x=R[0]*p[0]+R[1]*p[1]+R[2]*p[2]+t[0],y=R[3]*p[0]+R[4]*p[1]+R[5]*p[2]+t[1],u=f*x/z+W/2.f,v=f*y/z+H/2.f,w=q[0],a=q[1],b=q[2],c=q[3];
  float N[9]={1-2*(b*b+c*c),2*(a*b-w*c),2*(a*c+w*b),2*(a*b+w*c),1-2*(a*a+c*c),2*(b*c-w*a),2*(a*c-w*b),2*(b*c+w*a),1-2*(a*a+b*b)};float xx=.3f,xy=0,yy=.3f;
  for(int j=0;j<3;j++){float d[3];for(int r=0;r<3;r++)d[r]=(R[3*r]*N[j]+R[3*r+1]*N[3+j]+R[3*r+2]*N[6+j])*s[j];float g=f*(d[0]-x/z*d[2])/z,h=f*(d[1]-y/z*d[2])/z;xx+=g*g;xy+=g*h;yy+=h*h;}
  float D=xx*yy-xy*xy;if(D<=0)continue;float rx=2.7f*sqrtf(xx),ry=2.7f*sqrtf(yy);if(rx>400)rx=400;if(ry>400)ry=400;int x0=u-rx,x1=u+rx+1,y0=v-ry,y1=v+ry+1;if(x0<0)x0=0;if(y0<0)y0=0;if(x1>=W)x1=W-1;if(y1>=H)y1=H-1;if(x0>x1||y0>y1)continue;L[M++]=(S){i,x0,x1,y0,y1,u,v,yy/D,-xy/D,xx/D};}
 float*T=malloc(W*H*4),*F=NULL;for(int pass=0;pass<(tgt?2:1);pass++){for(int i=0;i<W*H;i++)T[i]=1;float*O=out;if(pass){F=calloc(W*H*3,4);O=F;}else memset(out,0,W*H*12);
  for(int k=0;k<M;k++){S*q=L+k;int i=q->i;const float*c=C+3*i;float al0=A[i],dc[3]={0,0,0},sw=0,da=0,ha=0;
   for(int Y=q->y0;Y<=q->y1;Y++){float dy=Y+.5f-q->v;for(int X=q->x0;X<=q->x1;X++){int j=Y*W+X;float Tj=T[j];if(Tj<.003f)continue;float dx=X+.5f-q->u,e=q->a*dx*dx+2*q->b*dx*dy+q->c*dy*dy;if(e>7.3f)continue;float gg=expf(-.5f*e),al=al0*gg,w=al*Tj;float*o3=O+3*j;
     if(pass){const float*tt=tgt+3*j,*ou=out+3*j;float it=Tj*(1-al);if(it<1e-4f)it=1e-4f;sw+=w;for(int h=0;h<3;h++){float re=(tt[h]-ou[h])/(tt[h]*.6f+.06f)*.3f;dc[h]+=w*(tt[h]-ou[h]);float B=(ou[h]-o3[h]-w*c[h])/it,df=gg*Tj*(c[h]-B)*.3f/(tt[h]*.6f+.06f);da+=df*re;ha+=df*df;}}
     o3[0]+=w*c[0];o3[1]+=w*c[1];o3[2]+=w*c[2];T[j]=Tj*(1-al);}}
   if(pass){for(int h=0;h<3;h++)gc[3*i+h]+=dc[h];gw[i]+=sw;ga[i]+=da;gh[i]+=ha;}}}
 free(T);free(F);free(L);free(o);}
