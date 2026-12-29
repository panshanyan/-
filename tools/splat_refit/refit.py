from r import *
import time
from concurrent.futures import ThreadPoolExecutor
lib=ctypes.CDLL('/home/claude/rd/libopt.so');vp=ctypes.c_void_p
lin=lambda x:np.where(x<=.04045,x/12.92,((x+.055)/1.055)**2.4);srgb=lambda x:np.where(x<=.0031308,x*12.92,1.055*np.maximum(x,1e-9)**(1/2.4)-.055)
FC=struct.unpack('<4d',open('/mnt/user-data/outputs/zm/cameras.bin','rb').read()[32:64])[0]
def run(G,R,t,W,H,tgt=None,g=None):
    k=[np.ascontiguousarray(x,np.float32) for x in (*G,R,t)];o=np.zeros((H,W,3),np.float32);p=lambda a:a.ctypes.data_as(vp) if a is not None else None
    lib.run(len(G[0]),*[p(x) for x in k],ctypes.c_float(FC*W/2560),W,H,p(o),p(tgt),*([p(x) for x in g] if g else [None]*4));return o
if __name__=='__main__':
    t0=time.time();P,Q,S,A,K=ply('/mnt/user-data/uploads/3DGS/04_export/zhutian_merge_50000.ply');z=np.load('/tmp/dump.npz');o=z['o'];ix=np.r_[o,np.setdiff1d(z['drop'],o)];n0=len(o);print(len(o),len(ix))
    C=cams('/mnt/user-data/outputs/zm/images.bin');N=sorted(C);W,H=640,360
    G=[P[ix],Q[ix],z['sc'][ix].astype('f4'),np.clip(z['op'][ix],.01,.995).astype('f4'),lin(K[ix]).astype('f4')];full=(P,Q,S,A,K)
    rg=np.random.default_rng(0);ep=int(sys.argv[1]);st=int(sys.argv[2]);B=8;vw=[];
    for e in range(ep):q=np.array(N)[(e*st//max(ep,1))::st].copy();rg.shuffle(q);vw+=list(q)
    m1=np.zeros(len(ix),'f4');tc={}
    ex=ThreadPoolExecutor(2);hist=[]
    def job(n):
        R,t=C[n];T=lin(np.clip(run(full,R,t,W,H),0,1)).astype('f4');g=[np.zeros((len(ix),3),'f4'),np.zeros(len(ix),'f4'),np.zeros(len(ix),'f4'),np.zeros(len(ix),'f4')];O=run(G,R,t,W,H,T,g);return g,float(np.mean((srgb(np.clip(O,0,1))-srgb(T))**2)),float((srgb(np.clip(O,0,1))-srgb(T)).mean())
    for b in range(0,len(vw),B):
        rs=list(ex.map(job,vw[b:b+B]));gc,gw,ga,gh=(sum(r[0][k] for r in rs) for k in range(4));lr=.9 if b<len(vw)*.7 else .5
        s=gw>.5;G[4][s]=np.clip(G[4][s]+lr*gc[s]/(gw[s,None]+1.),0,1);d=np.clip(ga/(gh+.05),-.12,.12)*lr*.7;G[3]=np.clip(G[3]+d,.01,.998).astype('f4')
        hist+=[r[1] for r in rs]
        if b%(B*8)==0:print(b,len(vw),'PSNR',round(-10*np.log10(np.mean(hist[-24:])),2),'bias',round(np.mean([r[2] for r in rs]),4),round(time.time()-t0),flush=True);np.savez('/tmp/refit.npz',o=o,op=G[3][:n0],col=srgb(G[4][:n0]).clip(0,1))
    np.savez('/tmp/refit.npz',o=o,op=G[3][:n0],col=srgb(G[4][:n0]).clip(0,1));print('DONE',time.time()-t0)
