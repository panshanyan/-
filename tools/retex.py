# 清掉機模貼圖上的原國籍標誌：有顏色的標誌自動找出，文字用矩形指定，以影像修補補成周圍底色，寫回 GLB
# 用法：python3 tools/retex.py 輸入.glb 輸出.glb 貼圖編號 [x0,y0,x1,y1 ...]（矩形以 0~1 的比例座標表示）
import sys, io, cv2, numpy as np
from pygltflib import GLTF2

src, dst, idx = sys.argv[1], sys.argv[2], int(sys.argv[3])
rects = [tuple(float(v) for v in a.split(',')) for a in sys.argv[4:]]
g = GLTF2().load(src); blob = bytearray(g.binary_blob())
im = g.images[idx]; bv = g.bufferViews[im.bufferView]; o = bv.byteOffset or 0
img = cv2.imdecode(np.frombuffer(bytes(blob[o:o + bv.byteLength]), np.uint8), cv2.IMREAD_COLOR)
h, w = img.shape[:2]
hsv = cv2.cvtColor(img, cv2.COLOR_BGR2HSV)
mask = ((hsv[..., 1] > 70) & (hsv[..., 2] > 50)).astype(np.uint8) * 255          # 有顏色的標誌
mask = cv2.morphologyEx(mask, cv2.MORPH_OPEN, np.ones((2, 2), np.uint8))
for x0, y0, x1, y1 in rects: mask[int(y0 * h):int(y1 * h), int(x0 * w):int(x1 * w)] = 255
mask = cv2.dilate(mask, np.ones((5, 5), np.uint8))
out = cv2.inpaint(img, mask, 6, cv2.INPAINT_TELEA)
ok, enc = cv2.imencode('.jpg' if 'jpeg' in (im.mimeType or '') else '.png', out, [cv2.IMWRITE_JPEG_QUALITY, 90])
data = enc.tobytes()
# 換掉這張圖的資料：放到 blob 尾端，bufferView 指過去
pad = (-len(blob)) % 4; blob += b'\0' * pad
bv.byteOffset = len(blob); bv.byteLength = len(data); blob += data
g.buffers[0].byteLength = len(blob); g.set_binary_blob(bytes(blob)); g.save_binary(dst)
cv2.imwrite(dst + '.tex.png', out)
print(dst, 'masked', int((mask > 0).sum()), 'px')
