# 用無頭 Chrome 執行 build/export_glb.js，輸出每架飛機的 GLB（F-104 可用 RCGD_F104_BASE 指定精細模型資料夾）
import base64, os, sys
from playwright.sync_api import sync_playwright
out, keys = os.path.abspath(sys.argv[1]), sys.argv[2:]
root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
js = open(os.path.join(root, 'build/export_glb.js')).read()
with sync_playwright() as p:
    b = p.chromium.launch(executable_path='/usr/bin/google-chrome', args=['--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--no-sandbox', '--allow-file-access-from-files'])
    for k in keys:
        base = os.environ.get('RCGD_F104_BASE') if k == 'f104' and os.environ.get('RCGD_F104_BASE') else os.path.join(root, 'web/models')
        html = os.path.join(out, '_exp.html')
        open(html, 'w').write('<body><script>window.__modelBase="file://%s/"</script><script>%s</script>' % (base, js))
        g = b.new_page(); g.set_default_timeout(900000); g.on('pageerror', lambda e: print('ERR', e))
        g.goto('file://' + html); r = g.evaluate("k=>go(k)", k); g.close()
        if r.startswith('ERR'): print(k, r); continue
        n, d = r.split(' ', 1); data = base64.b64decode(d)
        open(os.path.join(out, k + '.glb'), 'wb').write(data); print(k, '動態零件', n, '大小 %.1f MB' % (len(data) / 1e6))
    os.remove(os.path.join(out, '_exp.html'))
    b.close()
