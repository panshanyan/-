# 簡化 F-104：機身外殼保留、座艙內小零件大幅減面；副翼/水平尾翼切左右
import sys, numpy as np, meshoptimizer as mo
from pygltflib import GLTF2, Buffer, BufferView, Accessor, Mesh, Primitive, Node, Attributes
src, dst = sys.argv[1], sys.argv[2]
g = GLTF2().load(src); blob = g.binary_blob()
def read(i, comps, dt):
    a = g.accessors[i]; bv = g.bufferViews[a.bufferView]; o = (bv.byteOffset or 0) + (a.byteOffset or 0)
    return np.frombuffer(blob, dtype=dt, count=a.count * comps, offset=o).reshape(-1, comps) if comps > 1 else np.frombuffer(blob, dtype=dt, count=a.count, offset=o)
KEEP = ('fuselage', 'wing', 'fin', 'rudder', 'aileron', 'flap', 'stabilizer', 'tank')
BIG = {'Sphere.078': 9000, 'internal canopy frame': 1500, 'BezierCurve.003': 1500, 'wheel rim sx': 900, 'wheel rim dx.001': 900}
SPLIT = {'starboard aileron': 'aileron', 'stabilizer': 'stabilizer'}
out = bytearray(); bvs, accs, meshes = [], [], []
def put(arr, target):
    b = arr.tobytes(); pad = (-len(out)) % 4; out.extend(b'\0' * pad); off = len(out); out.extend(b)
    bvs.append(BufferView(buffer=0, byteOffset=off, byteLength=len(b), target=target)); return len(bvs) - 1
def prim(P, F, mat):
    P = P.astype(np.float32); F = F.astype(np.uint32)
    pa = Accessor(bufferView=put(P, 34962), componentType=5126, count=len(P), type='VEC3', min=P.min(0).tolist(), max=P.max(0).tolist())
    accs.append(pa); ia = Accessor(bufferView=put(F.reshape(-1), 34963), componentType=5125, count=F.size, type='SCALAR'); accs.append(ia)
    return Primitive(attributes=Attributes(POSITION=len(accs) - 2), indices=len(accs) - 1, material=mat)
def weld(P, F):
    q = np.round(P / 1e-5).astype(np.int64); _, u, inv = np.unique(q, axis=0, return_index=True, return_inverse=True)
    F = inv.reshape(-1)[F]; F = F[(F[:, 0] != F[:, 1]) & (F[:, 1] != F[:, 2]) & (F[:, 0] != F[:, 2])]
    k = np.sort(F, 1); _, first = np.unique(k, axis=0, return_index=True); F = F[np.sort(first)]  # 去掉正反重複的面
    return P[u], F
tot0 = tot1 = 0; newnodes = []
for n in list(g.nodes):
    if n.mesh is None: continue
    keep = any(k.lower() in n.name.lower() for k in KEEP)
    prims = []
    for p in g.meshes[n.mesh].primitives:
        P = read(p.attributes.POSITION, 3, np.float32); F = read(p.indices, 1, np.uint32 if g.accessors[p.indices].componentType == 5125 else np.uint16).reshape(-1, 3).astype(np.int64)
        P, F = weld(P, F); t = len(F); tot0 += t
        tgt = BIG.get(n.name) or (t if keep else int(np.clip(t * .03, 16, 150)))
        if tgt < t * .95 and t > 80:
            try:
                I = F.astype(np.uint32).reshape(-1); V = np.ascontiguousarray(P, np.float32); d = np.zeros_like(I)
                k = mo.simplify(d, I, V, target_index_count=tgt * 3, target_error=.05)
                if k > tgt * 3 * 1.5: k = mo.simplify_sloppy(d, I, V, target_index_count=tgt * 3, target_error=1)
                if k >= 3:
                    F2 = d[:k].reshape(-1, 3).astype(np.int64); used = np.unique(F2); remap = np.full(len(P), -1); remap[used] = np.arange(len(used))
                    P, F = P[used], remap[F2]
            except Exception as e: print('skip', n.name, e)
        tot1 += len(F); prims.append((P, F, p.material))
        if len(F) > 1200: print(n.name, t, "->", len(F), "tgt", tgt)
    if n.name in SPLIT:   # 依左右切成兩個零件
        n.mesh = None; n.children = n.children or []
        for side, sel in (('L', lambda z: z > 0), ('R', lambda z: z <= 0)):
            pp = []
            for P, F, mat in prims:
                c = P[F].mean(1)[:, 2]; F2 = F[sel(c)]
                if len(F2): pp.append(prim(P, F2, mat))
            meshes.append(Mesh(name=SPLIT[n.name] + side, primitives=pp))
            g.nodes.append(Node(name=SPLIT[n.name] + side, mesh=len(meshes) - 1)); n.children.append(len(g.nodes) - 1)
    else:
        meshes.append(Mesh(name=n.name, primitives=[prim(P, F, m) for P, F, m in prims])); n.mesh = len(meshes) - 1
g.meshes = meshes; g.accessors = accs; g.bufferViews = bvs; g.buffers = [Buffer(byteLength=len(out))]
g.images = []; g.textures = []; g.samplers = []
for m in g.materials:
    if m.pbrMetallicRoughness: m.pbrMetallicRoughness.baseColorTexture = None
g.set_binary_blob(bytes(out)); g.save_binary(dst)
print(f'{tot0} -> {tot1} tris, {len(out)//1024} KB')
