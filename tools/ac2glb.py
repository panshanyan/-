# AC3D (.ac, FlightGear 機模) → GLB 轉檔：保留零件名稱與階層，讓 App 可以動舵面
# 用法：python3 tools/ac2glb.py 模型.ac[,另一個.ac...] 輸出.glb [略過的零件名稱,...]
# 多個 .ac 會合併成一個模型（例如機身與另外存檔的外翼），座標需相同
# 也可寫成 檔名@x:y:z=名稱，把同一個零件（如螺旋槳）放到不同位置
import sys, re, math, struct, json, io, os
import numpy as np
from PIL import Image
from pygltflib import GLTF2, Scene, Node, Mesh, Primitive, Attributes, Buffer, BufferView, Accessor, Material, PbrMetallicRoughness, TextureInfo, Texture, Image as GImage, Sampler

src, out = sys.argv[1], sys.argv[2]
skip = set(sys.argv[3].split(',')) if len(sys.argv) > 3 and sys.argv[3] else set()
base = os.path.dirname(src.split(',')[0])
def rd(): 
    global i
    l = tok[i] if i < len(tok) else 'kids 0'; i += 1; return l
def parse(path):
  global tok, i, mats
  tok = open(path, encoding='latin-1').read().split('\n'); mats, i = [], 1
  while tok[i].startswith('MATERIAL'):
      l = rd(); m = re.match(r'MATERIAL "(.*?)"\s+rgb ([\d.]+) ([\d.]+) ([\d.]+)\s+amb .*?emis ([\d.]+) ([\d.]+) ([\d.]+)\s+spec ([\d.]+) .*?shi (\d+)\s+trans ([\d.]+)', l)
      mats.append(dict(name=m[1], rgb=[float(m[2]), float(m[3]), float(m[4])], emis=[float(m[5]), float(m[6]), float(m[7])], spec=float(m[8]), shi=int(m[9]), trans=float(m[10])))

def obj():
    o = dict(name='', kids=[], loc=[0, 0, 0], rot=None, tex=None, verts=[], surfs=[], crease=None)
    rd()  # OBJECT type
    while True:
        l = rd(); p = l.split()
        if not p: continue
        k = p[0]
        if k == 'name': o['name'] = l[5:].strip().strip('"')
        elif k == 'loc': o['loc'] = list(map(float, p[1:4]))
        elif k == 'rot': o['rot'] = list(map(float, p[1:10]))
        elif k == 'texture': o['tex'] = l.split('"')[1]
        elif k == 'crease': o['crease'] = float(p[1])
        elif k == 'data': rd()  # 跳過資料區塊
        elif k == 'numvert':
            for _ in range(int(p[1])): o['verts'].append(list(map(float, rd().split()[:3])))
        elif k == 'numsurf':
            for _ in range(int(p[1])):
                fl = int(rd().split()[1], 16); m = 0; l2 = rd()
                if l2.startswith('mat'): m = int(l2.split()[1]); l2 = rd()
                n = int(l2.split()[1]); refs = [rd().split() for _ in range(n)]
                o['surfs'].append((fl, m, [(int(r[0]), float(r[1]), float(r[2])) for r in refs]))
        elif k == 'kids':
            for _ in range(int(p[1])): o['kids'].append(obj())
            return o

g = GLTF2(); g.scenes = [Scene(nodes=[0])]; blob = bytearray(); texmap = {}
def push(arr, target=None):
    global blob
    while len(blob) % 4: blob.append(0)
    off = len(blob); blob += arr.tobytes(); g.bufferViews.append(BufferView(buffer=0, byteOffset=off, byteLength=arr.nbytes, target=target)); return len(g.bufferViews) - 1
def texidx(name):
    if name in texmap: return texmap[name]
    path = os.path.join(base, name)
    im = Image.open(path); has_a = im.mode in ('RGBA', 'LA') and im.getextrema()[-1][0] < 250
    buf = io.BytesIO()
    if has_a: im.convert('RGBA').save(buf, 'PNG', optimize=True)
    else: im.convert('RGB').save(buf, 'JPEG', quality=88)
    b = np.frombuffer(buf.getvalue(), np.uint8); bv = push(b)
    g.images.append(GImage(bufferView=bv, mimeType='image/png' if has_a else 'image/jpeg', name=name))
    g.textures.append(Texture(source=len(g.images) - 1, sampler=0)); texmap[name] = (len(g.textures) - 1, has_a); return texmap[name]
g.samplers = [Sampler(magFilter=9729, minFilter=9987, wrapS=10497, wrapT=10497)]
matcache = {}
def material(mi, tex):
    key = (id(mats), mi, tex)
    if key in matcache: return matcache[key]
    m = mats[mi]; pbr = PbrMetallicRoughness(baseColorFactor=m['rgb'] + [1 - m['trans']], metallicFactor=0.0, roughnessFactor=max(0.25, 1 - m['shi'] / 160))
    alpha = 'OPAQUE'
    if tex:
        ti, a = texidx(tex); pbr.baseColorTexture = TextureInfo(index=ti)
        if a: alpha = 'MASK' if 'trans' not in tex and 'canopy' not in tex else 'BLEND'
    if m['trans'] > 0.05: alpha = 'BLEND'
    g.materials.append(Material(name=m['name'], pbrMetallicRoughness=pbr, emissiveFactor=m['emis'], alphaMode=alpha, alphaCutoff=0.5 if alpha == 'MASK' else None, doubleSided=False))
    matcache[key] = len(g.materials) - 1; return matcache[key]

def build(o):
    if o['name'] in skip: return None
    n = Node(name=o['name'] or None, translation=o['loc'] if any(o['loc']) else None, children=[])
    if o['rot']:
        r = np.array(o['rot']).reshape(3, 3).T  # AC 以列存放
        w = math.sqrt(max(0, 1 + r[0, 0] + r[1, 1] + r[2, 2])) / 2
        if w > 1e-6: n.rotation = [(r[2, 1] - r[1, 2]) / (4 * w), (r[0, 2] - r[2, 0]) / (4 * w), (r[1, 0] - r[0, 1]) / (4 * w), w]
    if o['surfs']:
        V = np.array(o['verts'], np.float32); groups = {}
        for fl, m, refs in o['surfs']:
            if fl & 0xF or len(refs) < 3: continue           # 只要多邊形，略過線條
            groups.setdefault((m, (fl >> 4) & 1, (fl >> 5) & 1), []).append(refs)
        prims = []
        for (m, smooth, two), polys in groups.items():
            P, U, idx = [], [], []
            for refs in polys:
                b = len(P)
                for vi, u, v in refs: P.append(V[vi]); U.append((u, 1 - v))
                for t in range(1, len(refs) - 1): idx += [b, b + t, b + t + 1]
            P = np.array(P, np.float32); U = np.array(U, np.float32); I = np.array(idx, np.uint32)
            pa = len(g.accessors); g.accessors.append(Accessor(bufferView=push(P, 34962), componentType=5126, count=len(P), type='VEC3', min=P.min(0).tolist(), max=P.max(0).tolist()))
            ua = len(g.accessors); g.accessors.append(Accessor(bufferView=push(U, 34962), componentType=5126, count=len(U), type='VEC2'))
            ia = len(g.accessors); g.accessors.append(Accessor(bufferView=push(I, 34963), componentType=5125, count=len(I), type='SCALAR'))
            mi = material(m, o['tex'])
            if two: g.materials[mi].doubleSided = True
            prims.append(Primitive(attributes=Attributes(POSITION=pa, TEXCOORD_0=ua if o['tex'] else None), indices=ia, material=mi, extras={'smooth': smooth, 'crease': o['crease'] or 30}))
        if prims: g.meshes.append(Mesh(name=o['name'], primitives=prims)); n.mesh = len(g.meshes) - 1
    g.nodes.append(n); ni = len(g.nodes) - 1
    for k in o['kids']:
        c = build(k)
        if c is not None: n.children.append(c)
    if not n.children: n.children = None
    return ni
files = src.split(',')
g.nodes.append(Node(name='root', children=[]))
for f in files:   # 每個檔可寫成 檔名@x:y:z=名稱：放到指定位置（AC 座標）並包一層命名節點
    f, _, nm = f.partition('='); f, _, at = f.partition('@')
    base = os.path.dirname(f) or '.'; parse(f); r = obj(); ni = build(r)
    if at or nm:
        g.nodes.append(Node(name=nm or None, translation=[float(v) for v in at.split(':')] if at else None, children=[ni] if ni is not None else []))
        ni = len(g.nodes) - 1
    g.nodes[0].children.append(ni)
g.buffers = [Buffer(byteLength=len(blob))]; g.set_binary_blob(bytes(blob)); g.save_binary(out)
print(out, os.path.getsize(out) // 1024, 'KB', len(g.nodes), 'nodes', len(g.meshes), 'meshes', sum(a.count for a in g.accessors if a.type == 'SCALAR') // 3, 'tris')
