#!/usr/bin/env python3
"""splat_lod.py 代號：由 godot/data/splat_<代號>.bin 算每顆的挑選等級 lod_<代號>.bin。
等級 = 等效邊長×sqrt(不透明度) ÷ sqrt(隨機數 1/16~1)；門檻 t 時，小於 t 的有 (s/t)^2 的機率留下，著色器再放大到 t，亮度與覆蓋率不變（鏡頭都在場地附近，距離用離場地中心的遠近代替）。"""
import struct,sys,numpy as np
k=sys.argv[1];f=open(f'godot/data/splat_{k}.bin','rb');f.read(8);n,w,h=struct.unpack('<3i',f.read(12))
p=np.frombuffer(f.read(w*h*16),'<f4').reshape(-1,4)[:n];a=np.frombuffer(f.read(w*h*8),'<f2').reshape(-1,4)[:n]*.01;b=np.frombuffer(f.read(w*h*8),'<f2').reshape(-1,4)[:n]*.01
C=np.stack([a[:,0],a[:,1],a[:,2],a[:,1],a[:,3],b[:,0],a[:,2],b[:,0],b[:,1]],1).reshape(-1,3,3).astype(float)
e=np.linalg.eigvalsh(C).clip(1e-9);r=np.clip(np.hypot(p[:,0],p[:,2]),40,400);s=np.sqrt((np.sqrt(e[:,1]*e[:,2])+.3*(r/800)**2)*p[:,3]/np.random.default_rng(7).uniform(1/16,1,n))   # +.3 像素：著色器的最小投影尺寸
open(f'godot/data/lod_{k}.bin','wb').write(b'RCLD'+np.clip(np.round(21*np.log2(np.maximum(s,.005)/.005)),0,255).astype(np.uint8).tobytes())
if len(sys.argv)>2:
    for c,v in(((16,1.7,0),(-1,.1,0)),((0,8,50),(0,-.1,-1)),((0,60,150),(0,-.3,-1))):
        v=np.array(v,float);v/=np.linalg.norm(v);q=p[:,:3]-np.array(c);d=np.linalg.norm(q,axis=1);m=(q@v/d)>np.cos(np.radians(68));print(c,[int((m&(s*935/d>x)).sum()) for x in(.7,1,1.2,1.5,2,2.6,3.5)])
