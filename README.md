# Rail

iPhone 上的獨立代理 App，介面用 SwiftUI 寫成。仍在開發，授權為 GPL-3.0-or-later。

## 來自 GPL 項目的部分

換成自己的內核並商用之前，以下每一項都要重寫或移除：

| 位置 | 來源 |
|---|---|
| `build/core` 裡的內核（由 `tools/concord.sh` 編譯）、`Tunnel/Concord.h` | concord-net/concord，GPL-3.0；Rail 的改動在 `tools/concord.patch` |
| 內核裡的根證書清單（由 `tools/concord.sh` 取得） | Mozilla 的根證書，來自 curl.se，MPL-2.0 |
| `Tunnel/PacketTunnelProvider.swift` 找 utun 和讀取系統 DNS 的做法 | 參考 FlClash，GPL-3.0 |
| `Sources/App` 的設定、抓包、工具和配置編輯頁（`Settings`、`CaptureViews`、`Tools`、`ProfileDetail`、`PoolView`） | 由 Nan7Li/verge-ios 的頁面改寫，GPL-3.0-or-later |
| `Resources/Engine/engine.js` 的覆寫步驟 | 跟隨 zzzgydi/verge，GPL-3.0-or-later |
| `Sources/Core` 的資料格式和測速分級 | 最初為 Verge 的 iOS 版本而寫，GPL-3.0-or-later |

App 只透過 `Sources/Core/Controller.swift` 的 `Controlling` 和內核溝通，頁面不直接呼叫內核。
