#!/bin/bash
# 在 iPhone 模擬器實際跑一次：進機庫 → 選 F-16 → 空中起飛 → 轉彎，並截圖
set -e
D=$(xcrun simctl list devices available | grep -E "iPhone 1[5-9]" | head -1 | grep -oE "[0-9A-F-]{36}")
[ -z "$D" ] && D=$(xcrun simctl list devices available | grep iPhone | head -1 | grep -oE "[0-9A-F-]{36}")
xcrun simctl list devices | grep "$D"; xcrun simctl boot "$D"; xcrun simctl bootstatus "$D" -b >/dev/null
xcrun simctl install "$D" "$1"; mkdir -p shots
JS='window.__test="start";window.addEventListener("error",e=>{window.__err=(window.__err||"")+e.message});try{window.__saved=(JSON.parse(localStorage.getItem("rcsim")||"{}")).plane||"none"}catch(e){window.__saved="throw"}
setTimeout(()=>document.getElementById("mFree").click(),2000);
setTimeout(()=>document.querySelector("[data-k=f16]").click(),9000);
setTimeout(()=>{document.getElementById("hgGo").click();document.getElementById("bAir").click()},22000);
setTimeout(()=>{__dbg.sticks.R.x=0.5},25000);
setInterval(()=>{const f=__dbg.fm;window.__n=(window.__n||0);window.__test=JSON.stringify({saved:window.__saved,err:window.__err||"",plane:f.spec.name,kmh:Math.round(f.airspeed*3.6),alt:Math.round(f.pos.y),bank:Math.round(f.euler().z*57.3),w:innerWidth,h:innerHeight,gl:__dbg.renderer.getContext().getParameter(7938),fps:window.__fps,pad:typeof navigator.getGamepads})},500);
let n=0,t0=performance.now();(function c(){n++;const t=performance.now();if(t-t0>2000){window.__fps=Math.round(n*1000/(t-t0));n=0;t0=t}requestAnimationFrame(c)})();'
run() { SIMCTL_CHILD_RCSIM_TEST="$JS" xcrun simctl launch "$D" tw.ynfly.rcsim; }
res() { cat "$(xcrun simctl get_app_container "$D" tw.ynfly.rcsim data)/Documents/test.txt"; echo; }
run; sleep 20; xcrun simctl io "$D" screenshot shots/hangar.png; res; sleep 18; xcrun simctl io "$D" screenshot shots/fly.png; R=$(res); echo "$R"
echo "$R" | grep -q 'F-16' && echo "$R" | grep -q '"err":""' || { echo "測試失敗"; exit 1; }
# 重開一次確認設定有存下來
xcrun simctl terminate "$D" tw.ynfly.rcsim; sleep 3; run; sleep 12; R=$(res); echo "重開：$R"; echo "$R" | grep -q '"saved":"f16"' || { echo "設定沒有保存"; exit 1; }
