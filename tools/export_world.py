# 用無頭 Chrome 執行 build/export_world.js，輸出 godot/models/world_<場地>.glb、godot/data/world_<場地>.json、godot/textures/cloud.png
import base64, json, os
from playwright.sync_api import sync_playwright
root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
js = open(os.path.join(root, 'build/export_world.js')).read()
html = os.path.join(root, 'build/_world.html'); open(html, 'w').write('<body><script>%s</script>' % js)
os.makedirs(os.path.join(root, 'godot/textures'), exist_ok=True)
with sync_playwright() as p:
    b = p.chromium.launch(executable_path='/usr/bin/google-chrome', args=['--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--no-sandbox', '--allow-file-access-from-files'])
    for site in ['zhutian', 'std']:
        g = b.new_page(); g.set_default_timeout(900000); g.on('pageerror', lambda e: print('ERR', e))
        g.goto('file://' + html); r = g.evaluate("s=>go(s)", site); g.close()
        if r.startswith('ERR'): print(site, r); continue
        d = json.loads(r); glb = base64.b64decode(d['glb'])
        open(os.path.join(root, 'godot/models/world_%s.glb' % site), 'wb').write(glb)
        json.dump(d['info'], open(os.path.join(root, 'godot/data/world_%s.json' % site), 'w'))
        open(os.path.join(root, 'godot/textures/cloud.png'), 'wb').write(base64.b64decode(d['cloud'].split(',')[1]))
        print(site, '%.1f MB' % (len(glb) / 1e6), '樹', len(d['info']['trees']), '雲', len(d['info']['clouds']))
    b.close()
os.remove(html)
