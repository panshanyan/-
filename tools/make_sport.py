# 3D 特技機外型：保留原機身、起落架、螺旋槳，重做機翼／副翼、水平尾翼／升降舵、垂直尾翼／方向舵與翼尖側板
# 舵面都是實際切開的零件，尺寸和 web/physics.js 的 sport 相同。用法：python3 tools/make_sport.py <原本的glb> <輸出glb>
import json, math, struct, sys
import numpy as np
b = open(sys.argv[1], 'rb').read(); n = struct.unpack('<I', b[12:16])[0]; J = json.loads(b[20:20 + n]); BIN = bytearray(b[20 + n + 8:])
WHITE, BLUE = 0, 1
J['materials'].append({'pbrMetallicRoughness': {'baseColorFactor': [0.86, 0.13, 0.015, 1], 'metallicFactor': 0.05, 'roughnessFactor': 0.35}}); RED = len(J['materials']) - 1

def acc(a, ct, ty, tgt):
    global BIN
    while len(BIN) % 4: BIN.append(0)
    J['bufferViews'].append({'buffer': 0, 'byteOffset': len(BIN), 'byteLength': a.nbytes, 'target': tgt}); BIN += a.tobytes()
    d = {'bufferView': len(J['bufferViews']) - 1, 'componentType': ct, 'count': len(a), 'type': ty}
    if ty == 'VEC3': d['min'] = a.min(0).tolist(); d['max'] = a.max(0).tolist()
    J['accessors'].append(d); return len(J['accessors']) - 1

def mesh(P, F, mat, crease=35):
    # 依折角決定平滑：同一點上法線夾角小於 crease 的面才平均
    P = np.array(P, float); F = np.array(F, int)
    N = np.cross(P[F[:, 1]] - P[F[:, 0]], P[F[:, 2]] - P[F[:, 0]]); A = np.linalg.norm(N, axis=1); ok = A > 1e-12; F, N, A = F[ok], N[ok], A[ok]; U = N / A[:, None]
    key = {}; at = {}
    for i, p in enumerate(np.round(P, 6)): key[i] = at.setdefault(tuple(p), len(at))
    inc = {}
    for f, t in enumerate(F):
        for v in t: inc.setdefault(key[v], []).append(f)
    V, NN, c = [], [], math.cos(math.radians(crease))
    for f, t in enumerate(F):
        for v in t:
            s = sum(N[g] for g in set(inc[key[v]]) if U[g] @ U[f] > c); V.append(P[v]); NN.append(s / np.linalg.norm(s))
    J['meshes'].append({'primitives': [{'attributes': {'POSITION': acc(np.array(V, 'f4'), 5126, 'VEC3', 34962), 'NORMAL': acc(np.array(NN, 'f4'), 5126, 'VEC3', 34962)}, 'indices': acc(np.arange(len(V), dtype='u4'), 5125, 'SCALAR', 34963), 'material': mat, 'mode': 4}]})
    return len(J['meshes']) - 1

def loft(rings, mat, org):
    # rings：同點數的封閉輪廓，依展向排列；自動把面的方向翻成朝外
    m = len(rings[0]); P = [np.array(p) - org for r in rings for p in r]; F = []
    for i in range(len(rings) - 1):
        for k in range(m):
            a, b2, c, d = i * m + k, i * m + (k + 1) % m, (i + 1) * m + (k + 1) % m, (i + 1) * m + k; F += [[a, b2, c], [a, c, d]]
    for i, fl in ((0, True), (len(rings) - 1, False)):
        for k in range(1, m - 1): t = [i * m, i * m + k, i * m + k + 1]; F.append(t[::-1] if fl else t)
    Q = np.array(P); vol = sum(Q[a] @ np.cross(Q[b2], Q[c]) for a, b2, c in F)
    # 封蓋方向和側面一致，體積為負就整個翻面
    if vol < 0: F = [f[::-1] for f in F]
    return mesh(P, F, mat)

def node(m, pos=None, anim=None):
    J['nodes'].append({'mesh': m}); c = len(J['nodes']) - 1
    if pos is not None:
        J['nodes'].append({'children': [c], 'translation': [float(x) for x in pos], **({'extras': {'anim': anim}} if anim else {})}); c = len(J['nodes']) - 1
    J['nodes'][0]['children'].append(c)

def foil(t, a, b2, k=14):
    # NACA 對稱翼型在弦向 a～b2 之間的輪廓（上表面往後、下表面往前），x 為弦長比例
    f = lambda x: 5 * t * (0.2969 * math.sqrt(x) - 0.126 * x - 0.3516 * x * x + 0.2843 * x ** 3 - 0.1015 * x ** 4) + 0.004 * x
    xs = [a + (b2 - a) * (1 - math.cos(math.pi * i / (2 * k)) if a == 0 else i / k) for i in range(k + 1)]
    return [(x, f(x)) for x in xs] + [(x, -f(x)) for x in (xs[::-1][:-1] if a == 0 else xs[::-1])]

DIH = math.tan(math.radians(0.5)); H = 0.64
chord = lambda x: 0.30 - 0.10 * abs(x) / 0.6
LE = lambda x: -0.2255 + 0.025 * abs(x) / 0.6
def wring(x, a, b2, gap=0.0): return [np.array([x, -0.04 + abs(x) * DIH + y * chord(x), LE(x) + (c * chord(x)) + gap]) for c, y in foil(0.13, a, b2)]
for s in (1, -1):
    for x0, x1, mat in ((0.0, 0.36, WHITE), (0.36, 0.40, RED), (0.40, 0.6, BLUE)): node(loft([wring(s * x, 0, H) for x in np.linspace(x0, x1, 4)], mat, np.zeros(3)))
    r, t = [np.array([s * x, -0.04 + x * DIH, LE(x) + H * chord(x)]) for x in (0.045, 0.597)]
    mid = (r + t) / 2; ax = (r - t) / np.linalg.norm(r - t)
    for x0, x1, mat in ((0.045, 0.22, RED), (0.22, 0.42, WHITE), (0.42, 0.597, RED)):
        node(loft([wring(s * x, H, 1.0, 0.003) for x in np.linspace(x0, x1, 4)], mat, mid), mid, {'axis': ax.round(6).tolist(), 'ail': 0.785})
    # 翼尖側板（SFG）：刀鋒飛行時提供側向升力
    pl = [(-0.225, 0.0), (-0.165, 0.062), (-0.03, 0.062), (0.0, 0.03), (0.0, -0.03), (-0.03, -0.055), (-0.165, -0.055)]
    node(loft([[np.array([s * x, -0.035 + y, z]) for z, y in pl] for x in (0.600, 0.604)], RED, np.zeros(3)))

def slab(pts, th, mat, org, plane):
    # 平板尾翼：外形 pts，厚 th；plane 'h' 水平（x,z）、'v' 垂直（y,z）
    g = lambda u, z, o: np.array([u, 0.02 + o, z]) if plane == 'h' else np.array([o, u, z])
    c = np.mean(pts, axis=0); ins = [(c[0] + (u - c[0]) * 0.985, c[1] + (z - c[1]) * 0.97) for u, z in pts]
    return loft([[g(u, z, -th) for u, z in ins], [g(u, z, -th * 0.5) for u, z in pts], [g(u, z, th * 0.5) for u, z in pts], [g(u, z, th) for u, z in ins]], mat, org)
HZ = 0.470
for s in (1, -1):
    node(slab([(s * 0.0, 0.378), (s * 0.20, 0.408), (s * 0.235, 0.425), (s * 0.235, HZ - 0.0015), (s * 0.0, HZ - 0.0015)], 0.004, WHITE, np.zeros(3), 'h'))
    p = np.array([s * 0.13, 0.02, HZ]); an = {'axis': [-1, 0, 0], 'ele': 0.873}
    # 升降舵外側往前包住尾翼尖（配重角），內側斜切讓方向舵能打到 50°
    node(slab([(s * 0.012, HZ + 0.0015), (s * 0.238, HZ + 0.0015), (s * 0.238, 0.430), (s * 0.262, 0.440), (s * 0.262, 0.555), (s * 0.235, 0.577), (s * 0.125, 0.577)], 0.0035, BLUE if s > 0 else BLUE, p, 'h'), p, an)
VZ = 0.455
node(slab([(0.04, 0.345), (0.10, 0.392), (0.215, 0.425), (0.225, 0.44), (0.225, VZ - 0.0015), (0.03, VZ - 0.0015)], 0.004, WHITE, np.zeros(3), 'v'))
p = np.array([0, 0.115, VZ]); an = {'axis': [0, 1, 0], 'rud': 0.873}
node(slab([(-0.035, VZ + 0.0015), (0.228, VZ + 0.0015), (0.228, 0.428), (0.258, 0.440), (0.265, 0.50), (0.245, 0.565), (0.18, 0.600), (0.05, 0.600), (-0.035, 0.545)], 0.0035, RED, p, 'v'), p, an)

N = J['nodes']; N[0]['children'] = [c for c in N[0]['children'] if c not in (8, 13, 18, 19, 20, 22, 23)]
for i in (1, 2, 3): m = N[i]['matrix']; m[5] = 1.32; m[10] *= 0.892; m[14] = -0.037       # 機身縮短到方向舵鉸鏈、加深側面
N[5]['matrix'][13] = 0.082
N[27]['scale'] = [1.2, 1.2, 1.0]; N[31]['scale'] = [1.22, 1.22, 1.0]
# 移除不再使用的零件
used = set(); st = [0]
while st: i = st.pop(); used.add(i); st += N[i].get('children', [])
mp = {o: k for k, o in enumerate(sorted(used))}; J['nodes'] = [N[o] for o in sorted(used)]
for x in J['nodes']:
    if 'children' in x: x['children'] = [mp[c] for c in x['children']]
mu = sorted({x['mesh'] for x in J['nodes'] if 'mesh' in x}); mm = {o: k for k, o in enumerate(mu)}; J['meshes'] = [J['meshes'][o] for o in mu]
for x in J['nodes']:
    if 'mesh' in x: x['mesh'] = mm[x['mesh']]
au, OUT, nb, na = {}, bytearray(), [], []
def keep(i):
    if i in au: return au[i]
    a = J['accessors'][i]; v = dict(J['bufferViews'][a['bufferView']]); o = v.get('byteOffset', 0)
    while len(OUT) % 4: OUT.append(0)
    d = BIN[o:o + v['byteLength']]; v['byteOffset'] = len(OUT); OUT.extend(d); nb.append(v); na.append({**a, 'bufferView': len(nb) - 1}); au[i] = len(na) - 1; return au[i]
for m in J['meshes']:
    for q in m['primitives']: q['attributes'] = {k: keep(v) for k, v in q['attributes'].items()}; q['indices'] = keep(q['indices'])
for im in J['images']:
    v = dict(J['bufferViews'][im['bufferView']]); d = BIN[v['byteOffset']:v['byteOffset'] + v['byteLength']]
    while len(OUT) % 4: OUT.append(0)
    v['byteOffset'] = len(OUT); OUT.extend(d); nb.append(v); im['bufferView'] = len(nb) - 1
J['accessors'], J['bufferViews'] = na, nb
while len(OUT) % 4: OUT.append(0)
J['buffers'] = [{'byteLength': len(OUT)}]; js = json.dumps(J, separators=(',', ':')).encode(); js += b' ' * (-len(js) % 4)
open(sys.argv[2], 'wb').write(struct.pack('<III', 0x46546C67, 2, 12 + 8 + len(js) + 8 + len(OUT)) + struct.pack('<II', len(js), 0x4E4F534A) + js + struct.pack('<II', len(OUT), 0x004E4942) + OUT)
print('節點', len(J['nodes']), '網格', len(J['meshes']), '大小', len(OUT))
