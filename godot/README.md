# RC 飛行模擬：Godot 版小樣品

用來和網頁版（three.js）比較手機上的順暢度。內容：飛機展示頁（拖曳旋轉、兩指縮放，最高精細度）、F-104（與網頁版相同的機模與國軍塗裝）、同一套飛行物理與地形、觸控搖桿、追機／地面視角，以及畫面上的幀率、繪製次數、面數與設定（飛機精細度、解析度、陰影、幀率上限）。

飛機精細度用 Godot 匯入時自動產生的減面版本（LOD）：「最高」永遠用完整模型，「高／中／低」在飛機離得越遠時越早換成簡化版。改了介面文字後執行 `tools/godot_font.sh` 重新產生字型。

- `scripts/flight_model.gd`：網頁版 `web/physics.js` 的 GDScript 版本；參數與氣動分段由 `node tools/export_spec.mjs f104` 匯出到 `data/`
- `models/f104_rc.glb`：FlightGear F-104 的完整原始模型（約 105 萬面，網頁版用的是簡化到 6 萬面的版本），套用網頁版的國軍塗裝與舵面轉軸後匯出
- `tests/compare.gd`：和網頁版逐秒比對飛行結果（`godot --headless --path godot -s tests/compare.gd`）
- 推上 `rc-sim` 分支且改到 `godot/` 時，GitHub Actions 會編出 `RCFlightSim-Godot-vN.apk`（Release 標籤 `godot-vN`），App ID 與原版不同，可同時安裝
