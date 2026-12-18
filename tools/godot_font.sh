#!/bin/sh
# 重新產生 Godot 版用的字型（只收程式與資料裡用到的字）；改了介面文字後執行
#   ui.otf／ui_r.otf：思源黑體繁中粗體／一般　sym.ttf：箭頭、方框等符號（DejaVu）　emoji.ttf：彩色表情符號（Noto Color Emoji）
cd "$(dirname "$0")/../godot" || exit 1
TXT=$(cat scripts/*.gd data/planes.json | python3 -c "import sys;s=sys.stdin.read();print(''.join(sorted(set(c for c in s if ord(c)>127))))")
pyftsubset /usr/share/fonts/opentype/noto/NotoSansCJK-Bold.ttc --font-number=3 \
  --text="${TXT}0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ%：/.!-()（）「」，。、　 " --output-file=fonts/ui.otf
pyftsubset /usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc --font-number=3 \
  --text="${TXT}0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ%：/.!-()（）「」，。、　 " --output-file=fonts/ui_r.otf
pyftsubset /usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf --text="${TXT}" --output-file=fonts/sym.ttf
pyftsubset /usr/share/fonts/truetype/noto/NotoColorEmoji.ttf --text="${TXT}" --output-file=fonts/emoji.ttf
ls -la fonts
