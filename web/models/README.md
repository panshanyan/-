# 高擬真機模

由 `tools/ac2glb.py` 把 FlightGear 的 .ac 機模轉成 GLB，幾何與貼圖未修改；App 載入時拿掉地勤配件、阻力傘等零件。

| 檔案 | 來源 | 作者 | 授權 |
|---|---|---|---|
| f16.glb | https://github.com/NikolaiVChr/f16 | FlightGear F-16 開發團隊 | GPL v2（licenses/GPL-2.0.txt） |
| f18.glb | https://github.com/SammySkycrafts/F-18C | SammySkycrafts 等 | 倉庫未載明，FlightGear 機模慣例為 GPL v2 |
| f14.glb | https://github.com/Zaretto/f-14b | Alexis Bory、Richard Harrison | 倉庫未載明，FlightGear 機模慣例為 GPL v2 |
| f5e.glb | https://github.com/flightgearbrasil/F-5E | FlightGear Brasil（Prestes Hangar） | CC BY-NC-SA 3.0（licenses/F-5E-LICENCE.txt），不可商用 |
| f4u.glb | https://github.com/mastermwf/flightgear-F4U | mastermwf | GPL v2 |
| F-104S | [Megaf/F-104](https://github.com/Megaf/F-104) | GPL v2 | 原檔 109 萬面，用 `tools/slim_f104.py` 簡化到約 6 萬面；原檔沒有塗裝，台灣空軍風格塗裝由 `web/livery.js` 產生 |
