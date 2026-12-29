from r import *
a=json.load(open('/home/claude/src/rcsim_v1017/tools/_d.json'));M=np.array(a['M']);P,Q,S,A,K=ply('/mnt/user-data/uploads/3DGS/04_export/zhutian_merge_50000.ply')
y=P@M[1,:3]+M[1,3];k=(y<14)&(y>-12)&(S.max(1)*10<14);Ax=np.array([[1,0,0],[0,0,1],[0,-1,0.]]);h=4000.;c=np.array([0,h,0.]);R=Ax@M[:3,:3]/10;t=Ax@(M[:3,3]-c)/10
G=[P[k],Q[k],S[k],A[k],K[k]];W=2280;I=render(G,R,t,2*h,W,W);G[4]=np.ones_like(K[k]);V=render(G,R,t,2*h,W,W)[...,0]
cv2.imwrite('top_full.jpg',I);n=285;J=I[...,::-1].astype(np.float32)/255/np.maximum(V[...,None]/255.,.2);J=J.clip(0,1)**2.2;v=(V>150).astype(np.float32)
f=lambda X:cv2.resize(cv2.blur(X,(8,8)),(n,n),interpolation=cv2.INTER_AREA)
w=f(v);C=(f(J*v[...,None])/np.maximum(w,1e-3)[...,None])**(1/2.2);np.savez('/tmp/topk.npz',K=C,ok=w>.45);print((w>.45).mean())
