# RC 飛行模擬：Godot 版小樣品

用來和網頁版（three.js）比較手機上的順暢度。內容：飛機展示頁（拖曳旋轉、兩指縮放，最高精細度）、F-104（與網頁版相同的機模與國軍塗裝）、同一套飛行物理與地形、觸控搖桿、追機／地面視角，以及畫面上的幀率、繪製次數、面數與設定（飛機精細度、解析度、陰影、幀率上限）。

飛機精細度用 Godot 匯入時自動產生的減面版本（LOD）：「最高」永遠用完整模型，「高／中／低」在飛機離得越遠時越早換成簡化版。改了介面文字後執行 `tools/godot_font.sh` 重新產生字型。

- `scripts/flight_model.gd`：網頁版 `web/physics.js` 的 GDScript 版本；參數與氣動分段由 `node tools/export_spec.mjs f104` 匯出到 `data/`
- `models/f104_rc.glb`：FlightGear F-104 的完整原始模型（約 105 萬面，網頁版用的是簡化到 6 萬面的版本），套用網頁版的國軍塗裝與舵面轉軸後匯出
- `tests/compare.gd`：和網頁版逐秒比對飛行結果（`godot --headless --path godot -s tests/compare.gd`）
- 推上 `rc-sim` 分支且改到 `godot/` 時，GitHub Actions 會編出 `RCFlightSim-Godot-vN.apk`（Release 標籤 `godot-vN`），App ID 與原版不同，可同時安裝

## 飛行物理：JSBSim＋Jolt

- **JSBSim**（<https://github.com/JSBSim-Team/jsbsim>，LGPL 2.1+）負責氣動力、馬達、螺旋槳與六自由度運算，每秒 480 步。橋接程式在 `native/`，GitHub Actions 會用固定版本的原始碼編譯出 Android、Windows、Linux 版。
- 飛機設定檔由 `scripts/jsb_builder.gd` 依 `data/<機型>.json` 和「飛行參數微調」現場產生，寫到 `user://jsb/`。
- **Jolt**（Godot 內建）負責機身碰撞、擦地、墜機碎片與地面偵測；起落架是彈簧阻尼模型（`native/src/rcjsb.cpp`）。
- 測試：`tests/jsb_trim.gd`（配平）、`jsb_fly.gd`（試飛）、`jsb_taxi.gd`（陣風滑行、極端參數）、`jsb_ground.gd`（落地與碰撞）。

## 3DGS 場地

- `scripts/splats.gd`：3DGS 渲染（資料貼圖＋背景執行緒排序，Mobile 渲染器可用）；大窗、小窗各一份、各自排序。
- 新增場地：用 Brush 等工具訓練並匯出 PLY（球諧 0 階、約 40 萬片），再跑 `tools/splat2rc.py 場景.ply 對位.json 代號 godot/data`，並加上 `data/world_<代號>.json`（跑道寬、起飛點、飛手位置、碰撞體）。
- 對位矩陣由空拍機 GPS 紀錄（SRT）算出真實公尺，再用路面調平。目前的 `tower` 是大鵬灣水塔測試場地。
