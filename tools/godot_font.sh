#!/bin/sh
# 重新產生 Godot 版用的中文字型（只收程式裡用到的字，約 100 多 KB）；改了介面文字後執行
cd "$(dirname "$0")/../godot" || exit 1
TXT=$(cat scripts/*.gd data/planes.json | python3 -c "import sys;s=sys.stdin.read();print(''.join(sorted(set(c for c in s if ord(c)>127))))")
pyftsubset /usr/share/fonts/opentype/noto/NotoSansCJK-Bold.ttc --font-number=3 \
  --text="${TXT}0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ%：/.!-()（）「」，。、　 ◀▶×" --output-file=fonts/ui.otf
ls -la fonts/ui.otf
