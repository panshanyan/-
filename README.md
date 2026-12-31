# RC 飛行模擬（RC Flight Sim）

第三人稱航空模型（RC 固定翼）飛機模擬器，Android App。

## 下載
到 [Releases](../../releases) 找 `RC 飛行模擬 vN`，下載 `RCFlightSim-vN.apk` 安裝。

**Windows 電腦版**：同一個 Release 裡的 `RCFlightSim-vN-Setup.exe`（安裝版）或 `-Portable.exe`（免安裝）。程式在 `desktop/`，由 GitHub Actions 打包並實際執行測試。

## 功能
- 主畫面三種模式：自由模式、新手教學（油門／方向舵／升降舵／副翼／降落）、考照模式
- 考照模式依民航局「無人飛機專業操作證術科測驗基準」基本級程序模擬：飛行前檢查、地面滑行及轉彎、起飛航線、高度保持五邊飛行、水平 8 字、降落航線及落地、緊急程序處置（怠速迫降）、飛行後檢查
- 15 架飛機：練習機、特技機、滑翔機、C-119 雙發運輸機（1/16.65，翼展 2 m），以及 11 架縮尺機：F-16、F/A-18、F-14（可變後掠翼）、F-22、殲-20、殲-10、F-104、F-5E、F4U、P-51D、C-130
- 天氣資料：[Open-Meteo](https://open-meteo.com/)（CC BY 4.0，每 15 分鐘讀一次竹田的現況）；數字字型 Barlow Semi Condensed（SIL OFL 1.1）
- F-16、F/A-18、F-14、F-5E、F4U、F-104、P-51D、F-22、C-130、C-119 使用 FlightGear 開源機模，來源與授權見 `web/models/README.md`，由 `tools/ac2glb.py` 轉成 GLB
- 縮尺機資料在 `web/designs.js`（實機公尺），外型與物理共用；改完跑 `node tools/tune.mjs` 重算重心
- 3D 機庫選機頁：可拖曳旋轉、縮圖切換、練習機可換塗裝
- 物理模型 v2（`web/physics.js`）：六自由度剛體，機翼／尾翼分 22 段各自計算攻角與升阻力（翼尖失速、反向偏航、上反角效應自然產生）、動態失速、無刷馬達＋螺旋槳（反扭力、P 因子、陀螺力矩、滑流）、地面效應、風剪與 Dryden 亂流、三輪避震起落架、伺服機延遲
- 物理做法參考 FlightGear／YASim 的分段氣動力與 JSBSim 的馬達、螺旋槳、亂流、起落架原理，程式為重新撰寫
- 三種視角：追尾、地面（真實 RC 飛手視角，自動變焦）、FPV
- 觸控雙搖桿（Mode 1／Mode 2）、舵量、Expo
- USB OTG 接遙控器（EdgeTX／OpenTX 搖桿模式）或手把，可一鍵偵測軸向
- 拉煙、墜機碎片、降落判定、引擎聲

## 開發
```
npm ci
node test/flight.mjs    # 飛行特性測試（平飛、滾轉、失速、滑翔、起飛）
node test/missions.mjs  # 自動駕駛飛完教學與考照科目
node web/build.mjs      # 打包到 app/src/main/assets/index.html
```
推送到 `rc-sim` 分支後，GitHub Actions 會自動編譯 APK 並發佈到 Releases。

## 自動更新
App（v30 起）每次開啟會讀 Release `rcsim-latest` 裡的 `manifest.json`，只下載內容有變的檔案（程式本體與各機模），驗證雜湊後下次開啟套用，不用重新安裝 APK。
只有改到 Android／電腦版外殼程式時，才需要把 `shell.json` 的版本加 1，App 會下載新的安裝檔並跳出系統安裝確認。
