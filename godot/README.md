# RC 飛行模擬：Godot 版小樣品

用來和網頁版（three.js）比較手機上的順暢度。內容：F-104（與網頁版相同的機模與國軍塗裝）、同一套飛行物理與地形、觸控搖桿、追機／地面視角，以及畫面上的幀率、繪製次數與畫質切換。

- `scripts/flight_model.gd`：網頁版 `web/physics.js` 的 GDScript 版本；參數與氣動分段由 `node tools/export_spec.mjs f104` 匯出到 `data/`
- `models/f104_rc.glb`：從網頁版匯出（含國軍塗裝、舵面轉軸）
- `tests/compare.gd`：和網頁版逐秒比對飛行結果（`godot --headless --path godot -s tests/compare.gd`）
- 推上 `rc-sim` 分支且改到 `godot/` 時，GitHub Actions 會編出 `RCFlightSim-Godot-vN.apk`（Release 標籤 `godot-vN`），App ID 與原版不同，可同時安裝
