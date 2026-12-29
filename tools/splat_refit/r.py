import numpy as np,ctypes,struct,cv2,json,sys
L=ctypes.CDLL('/home/claude/rd/libr.so')
def ply(p):
    b=open(p,'rb');h=[]
    while True:
        l=b.readline().decode().strip();h.append(l)
        if l=='end_header':break
    n=int([x for x in h if x.startswith('element vertex')][0].split()[-1]);pr=[x.split()[-1] for x in h if x.startswith('property float')];d=np.frombuffer(b.read(n*4*len(pr)),'<f4').reshape(n,-1);g=lambda *k:np.ascontiguousarray(np.stack([d[:,pr.index(z)] for z in k],1))
    q=g('rot_0','rot_1','rot_2','rot_3');q/=np.linalg.norm(q,axis=1,keepdims=True)+1e-9
    return g('x','y','z'),q,np.exp(g('scale_0','scale_1','scale_2')),1/(1+np.exp(-g('opacity')[:,0])),np.clip(.5+.2820948*g('f_dc_0','f_dc_1','f_dc_2'),0,1)
def cams(p):
    b=open(p,'rb').read();N=struct.unpack('<Q',b[:8])[0];k=8;o={}
    for _ in range(N):
        v=struct.unpack('<i4d3di',b[k:k+64]);k+=64;e=b.index(b'\0',k);nm=b[k:e].decode();k=e+9;w,x,y,z=v[1:5];o[nm]=(np.array([[1-2*(y*y+z*z),2*(x*y-w*z),2*(x*z+w*y)],[2*(x*y+w*z),1-2*(x*x+z*z),2*(y*z-w*x)],[2*(x*z-w*y),2*(y*z+w*x),1-2*(x*x+y*y)]]),np.array(v[5:8]))
    return o
def render(G,R,t,f,W=1280,H=720):
    c=lambda a:np.ascontiguousarray(a,np.float32).ctypes.data_as(ctypes.c_void_p);o=np.zeros((H,W,3),np.float32);k=[np.ascontiguousarray(x,np.float32) for x in (*G,R,t)];L.render(len(G[0]),*[x.ctypes.data_as(ctypes.c_void_p) for x in k],ctypes.c_float(f),W,H,o.ctypes.data_as(ctypes.c_void_p));return (np.clip(o,0,1)*255).astype(np.uint8)[...,::-1]
