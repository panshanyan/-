#!/usr/bin/env python3
"""把 3DGS 的 PLY 轉成模擬器用的場地檔（真實公尺、跑道對齊 Z 軸）。

用法：splat2rc.py 場景.ply 對位.json 場地代號 輸出資料夾
對位.json：{"M": 4x4 矩陣（PLY 座標 → 模擬器座標，公尺；X 右、Y 上、-Z 起飛方向）, "scale": 倍率, "radius": 保留半徑, "max": splat 上限, "ymin":, "ymax":}
輸出 splat_<代號>.bin：b"RCSP" + uint32 版本、數量、貼圖寬、貼圖高，後面依序是
  位置 RGBA32F（a＝不透明度）、共變異數×100 RGBA16F（xx,xy,xz,yy）、RGBA16F（yz,zz,0,0）、顏色 RGBA8（sRGB）
splat 依「重要程度」由大到小排，低畫質只畫前面一部分。"""
import sys, json, struct
import numpy as np

def read_ply(path):
    f = open(path, 'rb'); names = []; n = 0; T = {'float': 'f4', 'uchar': 'u1', 'double': 'f8', 'int': 'i4', 'uint': 'u4', 'ushort': 'u2'}; inv = False
    while True:
        l = f.readline().decode('ascii', 'ignore').strip()
        if l.startswith('element'): inv = l.split()[1] == 'vertex'; n = int(l.split()[2]) if inv else n
        elif l.startswith('property') and inv: names.append((l.split()[2], '<' + T[l.split()[1]]))
        elif l == 'end_header': break
    return np.fromfile(f, dtype=np.dtype(names), count=n)

def main(ply, align, key, out, pave=None, ground=None, drop=None):
    d = read_ply(ply); a = json.load(open(align)); M = np.array(a['M'], float); s = a['scale']; R = M[:3, :3] / s
    p = np.stack([d['x'], d['y'], d['z']], 1).astype(float) @ M[:3, :3].T + M[:3, 3]
    op = 1 / (1 + np.exp(-d['opacity'].astype(float)))
    sc = np.exp(np.stack([d['scale_%d' % i] for i in range(3)], 1).astype(float)) * s
    q = np.stack([d['rot_%d' % i] for i in range(4)], 1).astype(float); q /= np.linalg.norm(q, axis=1, keepdims=True) + 1e-12
    w, x, y, z = q.T
    Q = np.stack([1-2*(y*y+z*z), 2*(x*y-w*z), 2*(x*z+w*y), 2*(x*y+w*z), 1-2*(x*x+z*z), 2*(y*z-w*x), 2*(x*z-w*y), 2*(y*z+w*x), 1-2*(x*x+y*y)], 1).reshape(-1, 3, 3)
    col = np.clip(0.5 + 0.28209479 * np.stack([d['f_dc_%d' % i] for i in range(3)], 1), 0, 1)
    so = np.sort(sc, 1); mid = np.maximum(so[:, 1], 1e-4); lim = np.maximum(mid * 14, 0.4)       # 太細長的（針狀雜點）縮短
    op = np.where(so[:, 2] > lim * 2.5, op * 0.5, op); sc = np.minimum(sc, lim[:, None])
    big = sc.max(1); r = np.hypot(p[:, 0], p[:, 2])
    keep = (op > 0.04) & (r < a.get('radius', 250)) & (p[:, 1] > a.get('ymin', -6)) & (p[:, 1] < a.get('ymax', 60)) & (big < a.get('big', 6)) & np.isfinite(p).all(1)
    if drop is not None: x_ = drop(p, sc, col); keep &= ~x_; print('改用地面照片，去掉貼地 splat', x_.sum())
    area = np.sort(sc, 1)[:, 1] * np.sort(sc, 1)[:, 2]
    imp = op * np.sqrt(area) / np.maximum(r, 40) ** 0.5
    o = np.flatnonzero(keep); o = o[np.argsort(-imp[o])][:a.get('max', 400000)]
    if a.get('refit'): o = np.load(a['refit'])['o']
    print('splat', len(d), '->', len(o))
    if a.get('dump'): np.savez(a['dump'], o=o, op=op, sc=sc / s, drop=np.flatnonzero(x_ & (op > .04)) if drop is not None else np.zeros(0, int))
    if a.get('refit'):                                    # splat_refit.py 校正過的顏色與不透明度（配合線性光混色與刪減後的數量）
        z = np.load(a['refit']); op = op.copy(); op[o] = z['op']; col[o] = z['col']
    A = np.einsum('ij,njk->nik', R, Q[o]) * sc[o][:, None, :]
    C = np.clip(A @ A.transpose(0, 2, 1) * 100, -60000, 60000)
    if pave is not None:                                  # 鋪面：高度對齊、壓成薄片，貼地看才不會糊成一團
        t = pave(p[o]) & (np.abs(p[o][:, 1]) < 0.4)
        C[t, 1, :] = 0; C[t, :, 1] = 0; C[t, 1, 1] = 4e-4 * 100
        p[o[t], 1] = p[o[t], 1] * 0.04; print('鋪面 splat', t.sum())
    if ground is not None:                                # 草地：貼地的 splat 垂直厚度限制在約 7 公分
        t = np.abs(p[o][:, 1] - ground(p[o])) < 0.35; f = np.minimum(1, 0.07 / np.sqrt(np.maximum(C[:, 1, 1] / 100, 1e-9))); f = np.where(t, f, 1)
        C[:, 1, :] *= f[:, None]; C[:, :, 1] *= f[:, None]
    n = len(o); W = 1024; H = -(-n // W); N = W * H
    pad = lambda v, t: np.concatenate([v, np.zeros((N - n, v.shape[1]))]).astype(t).tobytes()
    z0 = np.zeros(n)
    with open('%s/splat_%s.bin' % (out, key), 'wb') as f:
        f.write(b'RCSP' + struct.pack('<4I', 1, n, W, H))
        f.write(pad(np.concatenate([p[o], op[o][:, None]], 1), '<f4'))
        f.write(pad(np.stack([C[:, 0, 0], C[:, 0, 1], C[:, 0, 2], C[:, 1, 1]], 1), '<f2'))
        f.write(pad(np.stack([C[:, 1, 2], C[:, 2, 2], z0, z0], 1), '<f2'))
        f.write(pad(np.round(np.concatenate([col[o], np.ones((n, 1))], 1) * 255), 'u1'))
if __name__ == '__main__': main(*sys.argv[1:5])
