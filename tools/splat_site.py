#!/usr/bin/env python3
"""由對位好的 3DGS PLY 產生整個模擬器場地：splat_*.bin、hf_*.bin（實測地面）、vox_*.bin（碰撞）。
用法：splat_site.py 場景.ply 設定.json 輸出資料夾
設定.json：{"key","M"(PLY→模擬器 4x4，公尺),"scale","max","radius","clear":[[x0,x1,z0,z1],...]（淨空區）,"flat":[...]（強制水平的鋪面）,"extra":點雲 npz（可省略）}"""
import sys, json, struct, subprocess, os, tempfile
import numpy as np
from scipy import ndimage as nd
from splat2rc import read_ply, main as conv

def build(ply, cfgp, out):
    C = json.load(open(cfgp)); key = C['key']; M = np.array(C['M'], float); s = C['scale']
    d = read_ply(ply); P = np.stack([d['x'], d['y'], d['z']], 1).astype(float) @ M[:3, :3].T + M[:3, 3]
    op = 1 / (1 + np.exp(-d['opacity'].astype(float))); sc = np.exp(np.stack([d['scale_%d' % i] for i in range(3)], 1).astype(float)) * s
    col = np.clip(.5 + .28209479 * np.stack([d['f_dc_%d' % i] for i in range(3)], 1), 0, 1); big = sc.max(1)
    # 低空補拍過的範圍（相機 50 公尺內）：資料可靠，不套用遠處雜點規則
    from scipy.spatial import cKDTree
    zk = cKDTree(np.load(os.path.join(os.path.dirname(os.path.abspath(cfgp)), C['near']))) if C.get('near') else None
    near = lambda x, z: zk.query(np.c_[np.ravel(x), np.ravel(z)], distance_upper_bound=C.get('near_r', 50.))[0].reshape(np.shape(x)) < 1e9 if zk is not None else np.zeros(np.shape(x), bool)
    # ---- 地面 ----
    cell = 4.0; n = int(C.get('n', 151)); ed = (n - 1) * cell / 2; h = (n - 1) / 2
    k = (op > .25) & (big < 3); G = P[k]; gc = col[k]
    if C.get('extra'):
        z = np.load(C['extra']); G = np.r_[G, z['P']]; gc = np.r_[gc, z['c']]
    i = np.round(G[:, 0] / cell + h).astype(int); j = np.round(G[:, 2] / cell + h).astype(int)
    m = (i >= 0) & (j >= 0) & (i < n) & (j < n) & (np.abs(G[:, 1]) < 14); G, gc, i, j = G[m], gc[m], i[m], j[m]
    o = np.argsort(j * n + i, kind='stable'); G, gc = G[o], gc[o]; id_ = (j * n + i)[o]; st = np.searchsorted(id_, np.arange(n * n + 1))
    H = np.full(n * n, np.nan); K = np.full((n * n, 3), np.nan); pav = np.zeros(n * n, bool)
    for q in range(n * n):
        a, b = st[q], st[q + 1]
        if b - a < 8: continue
        y = G[a:b, 1]; g = np.percentile(y, 20); y2 = y[np.abs(y - g) < .5]; H[q] = np.median(y2) if len(y2) else g
        c = gc[a:b][np.abs(y - H[q]) < .7]
        if len(c): K[q] = np.median(c, 0); pav[q] = K[q].min() > .5 and np.ptp(K[q]) < .16 and abs(H[q]) < .45
    H = H.reshape(n, n); K = K.reshape(n, n, 3); pav = pav.reshape(n, n); ok = ~np.isnan(H)
    F = lambda A, v: A[tuple(nd.distance_transform_edt(~v, return_distances=False, return_indices=True))]
    dist = nd.distance_transform_edt(~nd.binary_opening(ok, np.ones((2, 2)))) * cell; u = np.clip((dist - 10) / 35, 0, 1); u = u * u * (3 - 2 * u)      # 離有拍到的地方越遠，越接近一般草地
    uh = u; H = F(H, ok); H = nd.median_filter(H, 5); ko = ~np.isnan(K[:, :, 0])
    if C.get('topview'): z = np.load(os.path.join(os.path.dirname(os.path.abspath(cfgp)), C['topview'])); K = np.where(z['ok'][..., None], z['K'], np.nan); ko = z['ok']; dist = nd.distance_transform_edt(~nd.binary_opening(ko, np.ones((3, 3)))) * cell; u = np.clip((dist - 6) / 40, 0, 1); u = u * u * (3 - 2 * u)      # 地面顏色：完整場景的正射圖
    K = np.stack([F(K[:, :, q], ko) for q in range(3)], 2)
    gr = nd.minimum_filter(H, 5); H = np.minimum(H, gr + 2.2)                 # 樹冠不算地面
    ax = (np.arange(n) - h) * cell; X, Z = np.meshgrid(ax, ax); NR = near(X, Z)
    H = np.clip(H, C.get('hmin', -7), np.where(NR, C.get('hmax_near', 9), C.get('hmax', 5))) * (1 - uh); H = nd.gaussian_filter(H, .8); R = np.hypot(X, Z * .8)
    pave = nd.binary_dilation(pav, iterations=1)
    for x0, x1, z0, z1 in C.get('flat', []): pave |= (X >= x0) & (X <= x1) & (Z >= z0) & (Z <= z1)
    w = nd.gaussian_filter(pave.astype(float), .5); H = np.where(pave, 0, H * (1 - np.clip(w, 0, 1)))
    H = np.where(NR & (X < C.get('sink_x', -155)), nd.minimum_filter(H, 3), H)
    H = H - C.get('sink', .5) * nd.gaussian_filter((NR & (X < C.get('sink_x', -155))).astype(float), 1)          # 補拍區：墊底的地面放低，不要蓋住草
    t = np.clip((np.maximum(np.abs(X), np.abs(Z)) - C.get('fade0', 175)) / C.get('fade', 110), 0, 1); t = t * t * (3 - 2 * t); H = H * (1 - t)
    far = np.array([.30, .37, .2]); u = np.maximum(u, (((X < -140) | (np.abs(Z) > 215)) & ~NR) * np.clip((K.mean(2) - .38) / .1, 0, 1)); K = K * (1 - u[..., None]) + far * u[..., None]; K = nd.gaussian_filter(K, (1, 1, 0)); K = K * (1 - t[..., None]) + far * t[..., None]
    open('%s/hf_%s.bin' % (out, key), 'wb').write(b'RCHF' + struct.pack('<If', n, cell) + H.astype('<f4').tobytes() + (np.clip(K, 0, 1) * 255).astype('u1').tobytes())
    # ---- 碰撞 ----
    from scipy.interpolate import RegularGridInterpolator as RG
    hf = RG((ax, ax), H, bounds_error=False, fill_value=0.)
    vc = 1.5; vr = C.get('vox_r', 255.); k = (op > .2) & (big < 1.4); V = P[k]; ag = V[:, 1] - hf(np.c_[V[:, 2], V[:, 0]])
    q = (ag > .9) & (ag < 28) & (np.abs(V[:, 0]) < vr) & (np.abs(V[:, 2]) < vr); vo = op[k][q]; vcx = col[k][q]; V = V[q]
    O = np.array([-vr, -9., -vr]); N = np.array([int(2 * vr / vc), 26, int(2 * vr / vc)]); I = ((V - O) / vc).astype(int); g = ((I >= 0) & (I < N)).all(1); I, vo, vcx = I[g], vo[g], vcx[g]
    f = (I[:, 1] * N[2] + I[:, 2]) * N[0] + I[:, 0]; T = N.prod(); W = np.bincount(f, vo, T); cnt = np.bincount(f, minlength=T)
    gn = np.bincount(f, vo * (vcx[:, 1] - np.maximum(vcx[:, 0], vcx[:, 2])), T) / np.maximum(W, 1e-6); br = np.bincount(f, vo * vcx.mean(1), T) / np.maximum(W, 1e-6)
    occ = ((W > 1.0) & (cnt >= 3)).reshape(N[1], N[2], N[0])
    lab, nl = nd.label(occ, np.ones((3, 3, 3))); sz = np.bincount(lab.ravel()); occ &= sz[lab] >= 3                       # 去掉零星雜點
    cl = np.where((gn > .015) | (br < .33), 1, 2).reshape(occ.shape)
    vx = O[0] + (np.arange(N[0]) + .5) * vc; vz = O[2] + (np.arange(N[2]) + .5) * vc
    for x0, x1, z0, z1 in C.get('clear', []): occ[:, np.ix_((vz > z0) & (vz < z1), (vx > x0) & (vx < x1))[0], np.ix_((vz > z0) & (vz < z1), (vx > x0) & (vx < x1))[1]] = False
    open('%s/vox_%s.bin' % (out, key), 'wb').write(b'RCVX' + struct.pack('<3If3f', *map(int, N), vc, *O) + (occ * cl).astype('u1').tobytes())
    print('地面 %.1f~%.1f m，碰撞方塊 %d（樹 %d）' % (H.min(), H.max(), occ.sum(), (occ & (cl == 1)).sum()))
    def onpave(q):
        a = np.round(q[:, 0] / cell + h).astype(int).clip(0, n - 1); b = np.round(q[:, 2] / cell + h).astype(int).clip(0, n - 1); return pave[b, a]
    def float_(q, sc, c):                                 # 遠處離地、顏色像天空或灰霧的漂浮雜點
        ag = q[:, 1] - hf(np.c_[q[:, 2], q[:, 0]]); r = np.hypot(q[:, 0], q[:, 2]); f_ = (r > 170) & (ag > .8) & (c[:, 2] >= c[:, 1] - .015) | (r > 240) & (ag > 4) | ((q[:, 0] < -130) | (r > 260)) & (c.min(1) > .5); nr = near(q[:, 0], q[:, 2]); return f_ & ~nr | nr & (ag > 18) | nr & (ag > 7) & (c[:, 2] > c[:, 1] + .02)
    drop = lambda q, sc, c: float_(q, sc, c)
    if C.get('ortho'):                                    # 有地面照片的地方，貼地的 splat 不要（照片比較清楚）
        O = np.load(os.path.join(os.path.dirname(os.path.abspath(cfgp)), C['ortho'])); Kp = O['keep']; ox, oz, og = float(O['x0']), float(O['z0']), float(O['g'])
        def drop(q, sc, c):
            a = ((q[:, 0] - ox) / og).astype(int); b = ((q[:, 2] - oz) / og).astype(int); m = (a >= 0) & (b >= 0) & (a < Kp.shape[1]) & (b < Kp.shape[0])
            m &= Kp[b.clip(0, Kp.shape[0] - 1), a.clip(0, Kp.shape[1] - 1)]; return float_(q, sc, c) | m & (q[:, 1] - hf(np.c_[q[:, 2], q[:, 0]]) < np.where(onpave(q), .12, C.get('grass', .25)))
    conv(ply, cfgp, key, out, onpave, lambda q: hf(np.c_[q[:, 2], q[:, 0]]), drop)
    return X, Z, H, K, occ, cl, vx, vz
if __name__ == '__main__': build(*sys.argv[1:4])
