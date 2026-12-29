#!/usr/bin/env python3
"""360 全景 → 模擬器天空與遠景。pano_sky.py 全景.jpg 舊hz.png 舊hz_ok.npy 輸出資料夾
帳篷、人、車所在的方位（人臉、車牌）整段換掉，不會放進公開檔案。"""
import cv2,numpy as np,sys
P=cv2.imread(sys.argv[1]).astype(np.float32);H,W=P.shape[:2];D=W/360.
hz=cv2.imread(sys.argv[2]).astype(np.float32);HH,HW=hz.shape[:2];HD=HW/360.;ok=np.load(sys.argv[3])
FWD=251.3                                              # 模擬器 -Z 的方位角
# --- 方位校正：和舊的地平線（由影片相機姿態投影）比輪廓 ---
def sky(I,el,D_):
    Y=I@np.array([.2,.6,.2],np.float32);return Y
els=np.arange(.4,5.,.15);az=np.arange(0,360,.1)
A=cv2.remap(P,((az[None]*D-.5).astype(np.float32)).repeat(len(els),0),(((90-els)*H/180-.5)[:,None].astype(np.float32)).repeat(len(az),1),1).mean(2)
B=cv2.remap(hz,((((az-FWD)%360)*HD-.5)[None].astype(np.float32)).repeat(len(els),0),(((6-els)/8*HH-.5)[:,None].astype(np.float32)).repeat(len(az),1),1).mean(2)
OK=cv2.remap(ok.astype(np.float32),((((az-FWD)%360)*HD-.5)[None].astype(np.float32)).repeat(len(els),0),(((6-els)/8*HH-.5)[:,None].astype(np.float32)).repeat(len(az),1),1)>.9
hp=lambda I:(lambda g:g/np.sqrt(cv2.GaussianBlur(g*g,(0,0),12)+4))(cv2.GaussianBlur(I,(0,0),1.5)-cv2.GaussianBlur(I,(0,0),12))
A,B=hp(A.astype(np.float32)),hp(B.astype(np.float32));good=((az>55)&(az<300))[None]&OK;best=[]
for v in range(-8,9):
    for s in range(-120,121):
        b=np.roll(np.roll(B,s,1),v,0);g=np.roll(np.roll(good,s,1),v,0)&((az>55)&(az<300))[None]
        best.append(((A*b)[g].mean(),s*.1,v*.15))
best.sort(reverse=True);print('方位校正',best[:3]);dA=best[0][1] if best[0][0]>.12 else 0.
P=np.roll(P,-int(round(dA*D)),1)                       # 之後 P 的欄 = 真方位
# --- 帳篷段 (約 300~50 度) 換成別處的天空 ---
az_=(np.arange(W)+.5)/D;el=90-(np.arange(H)+.5)/D
def blk(a,b,f):
    d=((az_-a)%360);L=(b-a)%360;return np.clip(np.minimum(d,L-d)/f,0,1)*(d<L)
top=11.0;a0,a1=296.,53.
w=blk(a0,a1,5.)[None]*np.clip((top+3-el)/3.,0,1)[:,None]
ys=np.clip(((90-np.maximum(el,0)-0)*D).astype(int),0,H-1)
src=np.empty_like(P);ry=np.where(el<top+3,2*(top+3)-el,el);yy=np.clip(((90-ry)*D),0,H-1).astype(int);src=P[yy]       # 往上鏡射天空
low=cv2.GaussianBlur(P[int((90-22)*D):int((90-14)*D)].mean(0)[None],(0,0),120)
src=src*(1-.35*np.clip((top-el)/top,0,1)[:,None,None])+low*.35*np.clip((top-el)/top,0,1)[:,None,None]
P=P*(1-w[...,None])+src*w[...,None]
# 樹線：用乾淨的一段（160~278 度）平移過來；右側停車處只換低的部分
O_=P.copy()
def paste(a,b,sa,e1,f):
    global P
    sh=int(((sa-a)%360)*D);src=np.roll(O_,-sh,1);v=np.clip((e1+1.2-el)/1.2,0,1)[:,None]*blk(a,b,f)[None]
    P=P*(1-v[...,None])+src*v[...,None]
paste(294.,52.,158.,2.6,3.);paste(46.,77.,79.,.9,3.)
# --- 亮度：接近 12/25 場景，保留雲層 ---
x=P/255.;L=x.mean(2,keepdims=True);g=np.where(L>.25,1.,0)
up=np.clip((el+0)/2.,0,1)[:,None,None];x=np.clip(x,0,1)**.80*1.10;x=1-np.maximum(1-x,0);x=np.where(x>.9,.9+.1*np.tanh((x-.9)/.1),x);P=x*255
# 地平線以下：遠方田野色，往下淡入地面
gr=np.median(P[(el<.6)&(el>.1)],0);gr=cv2.GaussianBlur(gr[None].astype(np.float32),(0,0),40)[0]*.5+np.array([70,92,82])*.5
t=np.clip((.15-el)/.5,0,1)[:,None,None];P=P*(1-t)+gr[None]*t
out=sys.argv[4];order=((np.arange(W)+.5)/W*360+FWD)%360
Q=P[:,(order*D).astype(int)%W]                          # 欄 0 = 模擬器 -Z，往 +X 增加
S=cv2.resize(Q[:int(H*(91/180))],(4096,int(4096*91/360)),interpolation=cv2.INTER_AREA);cv2.imwrite(out+'/sky.jpg',S,[1,90])
b=Q[(el<6)&(el>-2)];b=cv2.resize(b.astype(np.float32),(8192,182),interpolation=cv2.INTER_CUBIC).clip(0,255)
e2=6-(np.arange(182)+.5)/182*8;al=np.clip((6-e2)/1.0,0,1)[:,None].repeat(8192,1)*255
for k in(0,1):cv2.imwrite(out+f'/hz_{k}.png',np.dstack([b,al]).astype(np.uint8)[:,k*4096:k*4096+4096])
cv2.imwrite('/tmp/sky_s.jpg',cv2.resize(S,(2000,506)));cv2.imwrite('/tmp/hz_s.jpg',np.vstack([cv2.resize(b[:,i*2048:i*2048+2048],(1800,160)) for i in range(4)]))
