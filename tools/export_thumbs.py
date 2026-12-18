# 從網頁版機庫取得每架飛機的縮圖（練習機每種塗裝各一張），存成 godot/textures/thumbs/<機型>.png
import base64, os
from playwright.sync_api import sync_playwright
root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
out = os.path.join(root, 'godot/textures/thumbs')
with sync_playwright() as p:
    b = p.chromium.launch(executable_path='/usr/bin/google-chrome', args=['--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--ignore-gpu-blocklist', '--no-sandbox', '--allow-file-access-from-files'])
    g = b.new_page(viewport={'width': 1280, 'height': 600}); g.set_default_timeout(600000)
    g.goto('file://' + os.path.join(root, 'app/src/main/assets/game/index.html')); g.wait_for_function("document.getElementById('mFree')")
    g.wait_for_timeout(1500); g.evaluate("document.getElementById('mFree').click()")
    g.wait_for_timeout(40000)
    save = lambda name, url: open(os.path.join(out, name + '.png'), 'wb').write(base64.b64decode(url.split(',')[1]))
    for k, url in g.evaluate("[...document.querySelectorAll('#hgStrip button')].map(b=>[b.dataset.k,b.querySelector('canvas').toDataURL()])"):
        save(k, url)
    g.evaluate("document.querySelector('#hgStrip [data-k=trainer]').click()"); g.wait_for_timeout(1500)
    for i, k in enumerate(g.evaluate("[...document.querySelectorAll('#hgPaint button')].map(b=>b.textContent)")):
        g.evaluate("i=>document.querySelectorAll('#hgPaint button')[i].click()", i); g.wait_for_timeout(1500)
        save('trainer_%d' % i, g.evaluate("document.querySelector('#hgStrip [data-k=trainer] canvas').toDataURL()"))
    g.evaluate("document.querySelectorAll('#hgPaint button')[0].click()")
    b.close()
print(sorted(os.listdir(out)))
