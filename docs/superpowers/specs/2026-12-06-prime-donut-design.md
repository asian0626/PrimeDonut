# PrimeDonut 系統設計規格書

> **文件狀態**：已核准（Approved — 準備進入實作階段）  
> **設計日期**：2026-12-06  
> **目標路徑**：`~/PrimeDonut`

---

## 1. 專案概述與核心意圖（Intent & Why）

### 1.1 背景與動機
使用者希望運用現有開發環境中的 Swift / SwiftUI / iOS 26 Liquid Glass / SwiftData / Background Execution / App Intents 等專業技能，打造一款視覺體驗與個人化自由度對標甚至超越開源專案 [`ways0210/BeansMusic`](https://github.com/ways0210/BeansMusic) 的個人研究自用 iOS 音樂播放器，專案名稱 **`PrimeDonut`**（預設 Bundle ID：`com.personal.primedonut`，可於 `project.yml` 自由修改）。

相較於 BeansMusic 僅支援「網易雲音樂 + QQ 音樂」與「簡中／英文」，`PrimeDonut` 解決的核心痛點如下：
1. **四大主流平台歌單集中管理**：把 **Apple Music、Spotify、YouTube Music、網易雲音樂** 的歌單、收藏與本機音訊統一收斂到同一個音樂庫中，支援跨平台混編自訂歌單，不必在四個 App 間反覆切換。
2. **無縫跨平台聽歌體驗**：透過原生多引擎播放協調器，並內建**「切換音源／跨平台配對」**開關——使用者可設定優先使用單一主力平台播放（減少多引擎切換中斷），或針對單首曲目手動指定不同平台的可用音源。
3. **極致 DIY 視覺與 3D 動態歌詞**：完整還原並結構化 BeansMusic 的核心賣點——iOS 26 原生 Liquid Glass 介面、封面動態取色、9 套主題色與自訂色盤、雙模自訂桌布庫、播放器底欄自由拖曳與縮放、4 種動態進度條與律動光效、3D 傾斜發光模糊雙語歌詞，以及一鍵 JSON 設定備份還原。
4. **完整四語系即時切換**：支援 **繁體中文（`zh-Hant`）、簡體中文（`zh-Hans`）、英文（`en`）、日文（`ja`）**，支援跟隨系統或於 App 內免重啟即時切換。

### 1.2 專案規模與交付階段（我們的建議配置）
本專案屬完整中型 iOS 應用（Full Project），為確保開發過程每一步都能在 Xcode / Simulator 實際編譯與視覺驗收，採**兩階段里程碑（Milestones）**交付：
- **Milestone 1（核心架構 + 完整視覺 DIY + 統一歌單 + 零配置驗證 + 首波實機引擎）**：
  - 完整 Clean Architecture + `@Observable` MVVM 骨架、`SwiftData` 跨平台音樂庫、4 語系 `Localizable.xcstrings`、iOS 26 Liquid Glass + iOS 17–25 降級材質系統、全部 DIY 外觀設定（主題色、桌布庫、自訂字體、JSON 匯出入）、完整播放頁（動態取色、底欄自由拖曳佈局、4 種進度條、律動光效、3D 發光模糊雙語歌詞 + `LRCLIB` 聚合）、`LocalAudioProvider`（含內建免金鑰 4 語系示範曲目與 `.lrc` 歌詞）、`AppleMusicProvider` (`MusicKit`)、`NetEaseProvider`（對接自架網易雲 API Gateway）、`CrossPlatformMatcher` 跨平台配對與切換音源開關、背景播放與鎖定畫面控制。
- **Milestone 2（其餘雙平台實機引擎 + 平行跨平台搜尋 + Live Activity）**：
  - `SpotifyProvider`（OAuth PKCE + Web API + `SpotifyiOS` App Remote SDK / Connect API 備援）、`YouTubeMusicProvider`（Google OAuth PKCE + YouTube Data API v3 + 內嵌 `WKWebView` IFrame JS 橋接播放）、四平台平行搜尋與結果去重彙整、動態島 / 即時動態（`PrimeDonutLiveActivity`）。

---

## 2. 目標、非目標與反目標（Goals, Non-Goals & Anti-Goals）

### 2.1 目標（Goals）
1. **四平台歌單集中管理（唯讀鏡像 ＋ 本地跨平台混編）**：
   - 支援登入／綁定 Apple Music、Spotify、YouTube Music、網易雲音樂帳號，並支援本機音檔匯入。
   - 在同一「音樂庫」中以**唯讀鏡像**方式瀏覽與重新同步四平台原歌單（不雙向寫回遠端伺服器），並支援一鍵「複製為跨平台自訂歌單」，將四個平台的歌曲與本機音檔自由混編、排序、增刪與加入本地收藏。
2. **混合多引擎播放與跨平台配對切換**：
   - `UnifiedPlaybackCoordinator` 依據歌曲綁定來源自動分派至對應播放引擎（`MusicKitEngine`、`SpotifyPlaybackEngine`、`YouTubeIFrameEngine`、`AVPlayerEngine`）。
   - 內建全域開關「優先使用主力音源播放」與單曲「切換音源（Switch Source）」面板，透過 `ISRC` 與標準化歌名／歌手／時長自動配對跨平台音源並記憶偏好。
3. **BeansMusic 級極致 DIY 外觀與 3D 歌詞**：
   - 嚴格遵守 Apple iOS 26 Liquid Glass 原生規範（不於捲動容器內套用玻璃、不使用自製模糊堆疊假冒玻璃、iOS 17–25 自動降級為系統材質）。
   - 封面動態取色（`CoverPaletteExtractor`）即時驅動背景漸層、進度條、控制按鈕與歌詞高亮，且支援平滑跨曲轉場。
   - 完整個人化工具箱：9 套主題色＋色盤、深／淺／跟隨系統模式、4 種全域 UI 表面樣式、深／淺雙槽位多圖桌布庫＋全域背景同步＋自訂背景與註解色、自訂字體匯入（`.ttf`/`.otf`/`.ttc`）、底欄元件 XY 自由拖曳與縮放（附即時懸浮預覽與一鍵重置）、4 種進度條樣式（流光／輝光／極光／波浪）、旋律氛圍脈衝光效、圓形自動旋轉封面、點擊封面飛入左上角切換歌詞視圖、抖音式上下滑動切歌＋左右滑動切歌。
   - 專業級歌詞系統（`LyricsStyleConfig`）：逐行／逐字（支援時）跟隨、點擊跳轉、雙語翻譯開關、當前／未播放／發光色盤與漸層預設、「跟隨封面取色 vs 保持自訂配色」切換、發光強度、模糊起始距離（0–4 行）與模糊強度、3D 透視傾斜（前後仰角 + 左右傾角）、字號／行距／縮放、對齊（居中／靠左）、水平偏移／垂直重心、長按多選複製、純音樂／無歌詞兜底、優先平台歌詞並自動回退 `LRCLIB`。
   - 一鍵匯出／匯入 JSON 設定備份（`PrimeDonutBackupBundle`，不含憑證與 Token）。
4. **完整四語系本地化**：
   - 使用 Xcode `Localizable.xcstrings` 完整涵蓋 `zh-Hant`、`zh-Hans`、`en`、`ja` 四語系。
   - `LocalizationManager` 支援 App 內即時切換語言並透過 `.environment(\.locale, ...)` 全域刷新。
5. **系統級播放整合**：
   - 背景播放（`UIBackgroundModes: [audio]`）、音訊中斷與耳機插拔處理、鎖定畫面與控制中心（`MPNowPlayingInfoCenter` / `MPRemoteCommandCenter`）、佇列管理（拖曳排序、插隊下一首、滑動刪除、清空）、循環模式（順序／單曲循環／隨機）、倍速播放（支援引擎提供 0.5x–2.0x）、±15 秒快進退、睡眠定時器、播放歷史與本機播放次數統計、動態島與鎖定畫面即時動態。

### 2.2 非目標（Non-Goals）
1. **不實作任何 DRM 破解、反爬蟲／驗證碼繞過或免費解鎖 VIP／灰色版權音源**：
   - 不解密 Apple FairPlay 或 Spotify Widevine 串流；不破解 YouTube 簽名／PO-Token 反機器人檢查；不內建類似 `UnblockService` 的第三方盜版音源匹配。所有播放嚴格基於使用者自身的授權帳號或公開合規介面。
2. **不上架 App Store**：
   - 定位為個人學習與研究自用（透過 Xcode 本機部署或未簽名 IPA 自簽安裝），不串接內購、廣告或商業遙測。
3. **v1 暫不實作 CarPlay**：
   - 預留 `PlaybackCoordinator` 介面擴充性，但不納入首版實作範圍。
4. **不於本專案維護雲端後端伺服器**：
   - 網易雲 API Gateway 位址與第三方 OAuth Client ID 皆由使用者自行於設定頁填入。

### 2.3 反目標（Anti-Goals）
1. **禁止在 `ScrollView` / `List` 列內套用 Liquid Glass**（避免視覺破圖與 GPU 過載）。
2. **禁止硬編碼任何使用者可見文字**（所有文案必須透過 `Localizable.xcstrings` 管理）。
3. **禁止 SwiftUI View 直接依賴平台原始 API DTO**（必須透過 `Domain` 模型隔離）。
4. **禁止「未設定完四個帳號就不能測試 UI」**：透過內建免設定 `LocalAudioProvider`（含 4 語系測試曲目與歌詞），App 一編譯啟動即可在模擬器完整體驗所有視覺與歌詞功能。

---

## 3. 技術約束與四大平台整合矩陣（Constraints & Platform Matrix）

### 3.1 開發工具鏈與系統版本
- **已驗證本機環境**：
  - `Xcode 27.2`（`/Applications/Xcode.app`，iOS 27.2 SDK 與 iOS 27.2 Simulator）
  - `Swift 6.3`（採用 Swift 6 嚴格併發模型）
  - `xcodegen`（`/opt/homebrew/bin/xcodegen`，由 `project.yml` 宣告式產生 `.xcodeproj`）
- **最低部署版本（我們的預設決定）**：**`iOS 17.0+`**（啟用原生 `@Observable` 巨集與 `SwiftData`），並於 UI 層使用 `#available(iOS 26, *)` 啟用原生 Liquid Glass API，iOS 17–25 自動降級為 `.ultraThinMaterial` / `.regularMaterial`。

### 3.2 五大音源 Provider 與播放引擎矩陣

| 平台 | 資料／歌單／搜尋來源 | 播放引擎實作 | 授權與設定方式 | 平台限制與 App 內處理方式 |
| :--- | :--- | :--- | :--- | :--- |
| **Apple Music** | 原生 `MusicKit` (`MusicLibraryRequest`, `MusicCatalogSearchRequest`) | `MusicKitEngine` (`ApplicationMusicPlayer`) | `MusicAuthorization.request()`；需具備 Apple Developer 簽章與個人訂閱 | **模擬器限制**：iOS Simulator 無法播放 DRM 串流且部分 MusicKit 授權受限；App 偵測為模擬器或未授權時顯示明確狀態提示，不閃退。 |
| **Spotify** | 官方 Spotify Web API（支援雙模式：**Client Credentials 模式**以 `SPOTIFY_CLIENT_ID` + `SPOTIFY_CLIENT_SECRET` 取得 App Token，無須個人登入即可即時搜尋含 `ISRC` 與匯入公開歌單；**User OAuth 2.0 PKCE 模式**以 `ASWebAuthenticationSession` + `primedonut://spotify-callback` 解鎖 `/me/playlists`, `/me/tracks` 與播放控制；採最小唯讀 OAuth Scopes：`playlist-read-private`, `playlist-read-collaborative`, `user-library-read`, `user-read-playback-state`, `user-modify-playback-state`, `streaming`） | `SpotifyPlaybackEngine`：將 `SpotifyiOS` XCFramework 設為**選配本地相依**（預設透過 `#if canImport(SpotifyiOS)` 條件編譯，Milestone 2 預設優先以 Spotify Connect Web API `/me/player/play` 控制裝置上已開啟的 Spotify App，若使用者自行放入 `SpotifyiOS.xcframework` 則自動啟用原生 App Remote 控制） | 由 `SecretsBootstrap` 啟動時從僅本機存在的 `Secrets.local.plist`（`.gitignore` 排除）匯入 `KeychainStore`（`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`），亦可於設定頁檢視遮罩狀態與即時覆寫 | 需裝置安裝官方 Spotify App 並具 Premium 帳號才能執行遠端播放控制；無法在本地抽離裸音訊 PCM。 |
| **YouTube Music** | 官方 `YouTube Data API v3`（支援雙模式：**API Key 模式**以 `YOUTUBE_API_KEY` `?key=...` 直接進行搜尋 `/youtube/v3/search`、查詢曲長 `/youtube/v3/videos` 與匯入公開／未公開清單歌單 `/youtube/v3/playlists`, `/youtube/v3/playlistItems`；**選配 Google OAuth 2.0 PKCE 模式**以 `GOOGLE_OAUTH_IOS_CLIENT_ID` 解鎖 `mine=true` 私人歌單；最小唯讀 Scope：`https://www.googleapis.com/auth/youtube.readonly`） | `YouTubeIFrameEngine`：於播放器封面區內嵌**可切換顯示之可見 `WKWebView` 迷你影片視窗（`≥ 200×200 pt`）**載入 YouTube IFrame Player，透過 `WKScriptMessageHandler` 雙向橋接播放、暫停、進度回報與 Seek | `YOUTUBE_API_KEY` 啟動時由 `SecretsBootstrap` 自 `Secrets.local.plist` 匯入 `KeychainStore`；私人清單則於設定頁選填 `GOOGLE_OAUTH_IOS_CLIENT_ID` | **背景與可視限制**：不實作畫中畫（PiP）或靜音保活；iOS 進入背景後會暫停 `WKWebView`，僅前景可視時穩定播放。UI 明確提示並建議透過「跨平台配對至主力引擎」獲得無縫背景連播。 |
| **網易雲音樂** | 標準 REST Adapter 對接使用者自架之開源 **`NeteaseCloudMusicApiEnhanced` / `Binaryify` v4 相容 Gateway**（固定契約端點：`/login/qr/key`、`/login/qr/create`、`/login/qr/check`、`/user/account`、`/user/playlist`、`/playlist/track/all`、`/recommend/songs`、`/cloudsearch`、`/song/url/v1`、`/lyric/new`；Cookie 統一透過 `Cookie` Header 與 `cookie` 參數傳遞） | `AVPlayerEngine`（串流已授權音訊網址） | 使用者於設定頁填入自架 Gateway Base URL（如 NAS/VPS/本機位址），Milestone 1 支援 **QR Code 掃碼登入**與 **`WKWebView` / 手動 Cookie 匯入**（不包含簡訊驗證碼或帳密驗證登入），Cookie 存於 Keychain | 僅請求使用者自身帳號授權範圍內可播網址；海外 IP 或灰色版權曲目依 Gateway 回傳狀態處理，若無法取得音訊則觸發失敗原因提示或建議切換音源。 |
| **Local / Demo** | App Bundle 內建示範曲庫 ＋ iOS「檔案」App 匯入（`.mp3`, `.m4a`, `.flac`, `.wav` 與同名 `.lrc`） | `AVPlayerEngine`（支援快取與進度精準控制） | **免設定（Zero-Config）** | 開箱即可離線播放並驗證所有 DIY 介面、動態取色與 3D 歌詞，同時做為 XCTest / Swift Testing 與模擬器驗收基準。 |

### 3.3 跨引擎能力矩陣（`EngineCapabilities`）
由於各底層播放器能控制的能力不同，每個 `PlaybackEngine` 實作皆須宣告 `EngineCapabilities`（`OptionSet`），由播放器 UI 依能力自動顯示／停用對應控制項（避免顯示無效按鈕）：

| 能力旗標 | `AVPlayerEngine` (Local / 網易雲) | `MusicKitEngine` (Apple Music) | `SpotifyPlaybackEngine` (Spotify) | `YouTubeIFrameEngine` (YouTube Music) |
| :--- | :---: | :---: | :---: | :---: |
| `.playPauseSeek` | ✅ | ✅ | ✅ | ✅ |
| `.variableSpeed` (0.5x–2.0x) | ✅ | ❌（由系統隱藏或置灰提示） | ❌（由系統隱藏或置灰提示） | ✅（IFrame `setPlaybackRate`） |
| `.backgroundAudio` | ✅ 完整原生 | ✅ 完整原生 | ✅（透過 Spotify App） | ⚠️ 受限（依 iOS WebView 狀態） |
| `.waveformEnvelope`（真實音訊包絡） | ✅（`AVAudioEngine` / 時間包絡） | ❌（使用節奏模擬脈衝） | ❌（使用節奏模擬脈衝） | ❌（使用節奏模擬脈衝） |
| `.offlineDownload`（本機快取） | ✅（僅限已授權之本機／開放網址） | ❌（受 FairPlay DRM 限制） | ❌（受 DRM 限制） | ❌（受平台條款限制） |

---

## 4. 架構方案比較與選定路線（Approaches & Decision）

在設計定案前，我們比較了三種架構路線：
1. **方案一：純 iOS 原生混合多引擎架構（✅ 已選定為主架構）**
   - 單一 iOS App 內完成四平台 OAuth/API 串接、SwiftData 歌單持久化、多引擎協調播放與全部 DIY 視覺呈現。無需維護額外中間層後端（網易雲僅選配對接使用者自架之 API Gateway）。
   - *取捨*：Spotify 需配合手機上的官方 Spotify App；YouTube IFrame 在背景播放穩定度低於原生引擎；任一外部 API 規格大幅變動需更新 App 並重新編譯部署。
2. **方案二：iOS 極致前端 ＋ 自架統一聚合後端（未選定）**
   - 將登入、歌單同步與跨平台搜尋全部集中到自架 FastAPI/Node 後端，App 僅負責播放與渲染。
   - *取捨*：需額外維運後端伺服器與外網連線，無法單靠一支 iOS App 獨立運作。
3. **方案三：統一歌單中心 ＋「主力播放引擎優先」跨平台配對（✅ 選定以「內建功能開關」整合進方案一）**
   - 混聽多平台歌單時，優先將曲目配對至使用者指定的單一主力引擎（例如 Apple Music）播放；找不到再退回原平台引擎，解決頻繁切換引擎與 YouTube 背景限制問題。
   - *取捨*：極少數現場版或特殊混音可能配對到錄音室版本，因此我們提供**單曲「切換音源」面板**讓使用者隨時指定回原平台並永久記憶選擇。

**最終定案**：採用 **方案一（純 iOS 原生混合多引擎）＋ 內建方案三的「切換音源／跨平台配對」開關**。

---

## 5. 系統架構與模組設計（Architecture & Concrete Design）

### 5.1 整體架構模式
- **核心分層模式（Primary）**：**Clean Architecture**（`Domain` ← `Services` / `Persistence` / `Features`，嚴格依賴反轉，View 與 Domain 不依賴特定平台 DTO）。
- **UI 狀態管理（Secondary）**：**MVVM + Swift Observation (`@Observable`)**，以 `@MainActor` 管理所有 UI 綁定狀態，背景同步、網路請求與資料庫批量寫入交由 Swift `actor` 或 `@ModelActor` 執行。
- **零第三方 UI 框架**：全介面 100% 原生 SwiftUI + CoreImage + CoreText 實作。

### 5.2 專案目錄結構

```text
PrimeDonut/
├── project.yml                              # XcodeGen 專案設定（雙 Target：App + Widget + Tests）
├── docs/superpowers/specs/                  # 設計規格文件
├── PrimeDonut/
│   ├── App/
│   │   ├── PrimeDonutApp.swift              # App 進入點、SwiftData Container、首次引導與免責門禁
│   │   ├── AppDependencies.swift            # 依賴注入容器（Coordinator / Providers / Stores）
│   │   └── LocalizationManager.swift        # 四語系即時切換管理器
│   ├── Domain/
│   │   ├── Models/
│   │   │   ├── MusicPlatform.swift          # 平台枚舉 (.appleMusic, .spotify, .youtubeMusic, .netease, .local)
│   │   │   ├── TrackSourceBinding.swift     # 單曲跨平台來源綁定結構（平台 ID、ISRC、音質、時長、信心度）
│   │   │   ├── PlaybackState.swift          # 統一播放狀態（目前曲目、使用引擎、進度、倍率、錯誤訊息）
│   │   │   ├── LyricsModel.swift            # 解析後歌詞行、逐字時間戳、雙語翻譯
│   │   │   └── EngineCapabilities.swift     # 引擎能力旗標 OptionSet
│   │   └── Protocols/
│   │       ├── MusicPlatformProvider.swift  # 平台統一介面（登入狀態、拉取歌單、搜尋、取得單曲詳情）
│   │       ├── PlaybackEngine.swift         # 播放引擎統一介面（load, play, pause, seek, setRate, stateStream）
│   │       └── LyricsProvider.swift         # 歌詞來源統一介面
│   ├── Persistence/
│   │   ├── Models/
│   │   │   ├── UnifiedTrack.swift           # @Model 跨平台統一曲目
│   │   │   ├── UnifiedPlaylist.swift        # @Model 統一／平台同步歌單
│   │   │   ├── PlaylistEntry.swift          # @Model 歌單曲目關聯與排序索引
│   │   │   ├── PlaybackHistoryItem.swift    # @Model 播放紀錄
│   │   │   └── SavedWallpaper.swift         # @Model 桌布檔案中繼資料（檔案存於 Documents/Wallpapers）
│   │   ├── LibraryActor.swift               # @ModelActor 背景批次匯入與去重寫入
│   │   ├── KeychainStore.swift              # OAuth Tokens / Client ID / 網易雲 Cookie 安全儲存
│   │   └── ConfigStore.swift                # DIY 設定持久化與 PrimeDonutBackupBundle JSON 匯出匯入
│   ├── Services/
│   │   ├── Providers/
│   │   │   ├── AppleMusicProvider.swift
│   │   │   ├── SpotifyProvider.swift
│   │   │   ├── YouTubeMusicProvider.swift
│   │   │   ├── NetEaseProvider.swift
│   │   │   ├── LocalAudioProvider.swift
│   │   │   └── OAuthPKCEClient.swift        # 共用 ASWebAuthenticationSession PKCE 授權元件
│   │   ├── Playback/
│   │   │   ├── UnifiedPlaybackCoordinator.swift  # 多引擎協調、佇列、循環、插隊、切換音源總控
│   │   │   ├── CrossPlatformMatcher.swift        # ISRC / 標準化歌名+歌手+時長(±4s) 跨平台配對器
│   │   │   ├── AVPlayerEngine.swift              # Local & NetEase 共用原生播放引擎
│   │   │   ├── MusicKitEngine.swift              # Apple Music ApplicationMusicPlayer 橋接
│   │   │   ├── SpotifyPlaybackEngine.swift       # Spotify App Remote / Connect 橋接
│   │   │   ├── YouTubeIFrameEngine.swift         # WKWebView YouTube IFrame JS 橋接
│   │   │   ├── AudioSessionController.swift      # AVAudioSession 分類、中斷與路徑變更處理
│   │   │   ├── NowPlayingController.swift        # MPNowPlayingInfoCenter & MPRemoteCommandCenter
│   │   │   └── SleepTimerService.swift           # 睡眠定時器服務
│   │   └── Lyrics/
│   │       ├── LyricsAggregatorService.swift     # 原生歌詞優先 + LRCLIB 回退 + 跨平台翻譯補全
│   │       ├── LRCLIBClient.swift                # https://lrclib.net/api/get 客戶端
│   │       └── LRCParser.swift                   # LRC / 增強型逐字 LRC 解析器
│   ├── DesignSystem/
│   │   ├── ThemeConfig.swift                # 9 套預設主題色、色盤、深淺模式、4 種全域 UI 風格
│   │   ├── CoverPaletteExtractor.swift      # CoreImage 封面取色（主色/輔色/高光色/對比檢查）
│   │   ├── GlassModifiers.swift             # #available(iOS 26, *) Liquid Glass 封裝與降級材質
│   │   ├── CustomFontManager.swift          # CTFontManagerRegisterFontsForURL 匯入與字體註冊
│   │   ├── PlayerLayoutConfig.swift         # 進度條/控制列/指示線 XY 偏移與縮放設定
│   │   └── LyricsStyleConfig.swift          # 3D 傾斜/發光/模糊/漸層/對齊/字距全參數設定
│   ├── Features/
│   │   ├── Root/                            # Liquid Glass TabBar + MiniPlayer + 首次 4 頁引導/免責
│   │   ├── Discover/                        # 發現頁（平台切換膠囊、每日推薦、精選歌單）
│   │   ├── Search/                          # 統一跨平台搜尋（支援單平台／全部四平台平行搜尋）
│   │   ├── Library/                         # 統一音樂庫（混合歌單、四平台同步歌單、本機音檔、最近播放）
│   │   ├── Player/                          # 全螢幕播放器、3D 歌詞頁、4 種進度條、律動光效、拖曳編輯器、切換音源面板、佇列
│   │   └── Settings/                        # 外觀與主題、桌布庫、歌詞 DIY、四平台帳號連線、語言切換、備份還原、更新日誌
│   └── Resources/
│       ├── Localizable.xcstrings            # zh-Hant / zh-Hans / en / ja 完整字串目錄
│       ├── Assets.xcassets
│       └── DemoAudio/                       # 內建 4 語系免金鑰測試音檔與 LRC 歌詞
├── PrimeDonutLiveActivity/                  # Widget Extension（動態島與鎖定畫面即時動態）
│   ├── PrimeDonutLiveActivity.swift
│   └── LiveActivityAttributes.swift
└── PrimeDonutTests/                         # Swift Testing 單元測試（含記憶體內 SwiftData 測試）
```

### 5.3 SwiftData 資料模型設計（遵循 `swiftdata-pro` 規範）

所有模型設計嚴格遵守 SwiftData 安全規則：**明確宣告 `@Relationship(deleteRule:)` 與 `inverse`、避免大圖檔二進位直接塞進 SQLite、Predicate 使用 `!collection.isEmpty` 而非 `isEmpty == false`**。

```swift
// 1. UnifiedTrack：代表音樂庫中的一首邏輯歌曲，可同時綁定多個平台的實體來源
@Model final class UnifiedTrack {
    @Attribute(.unique) var id: UUID
    var title: String
    var artist: String
    var album: String
    var durationSeconds: Double
    var isrc: String?
    var artworkURLString: String?
    var primarySourceRaw: String          // MusicPlatform.rawValue（歌曲原始來源）
    var preferredOverrideSourceRaw: String? // 使用者手動鎖定的切換音源（可空）
    var bindingsData: Data                // JSON 編碼之 [TrackSourceBinding]
    var playCount: Int
    var isFavorite: Bool
    var lastPlayedAt: Date?
    var createdAt: Date

    @Relationship(deleteRule: .cascade, inverse: \PlaylistEntry.track)
    var playlistEntries: [PlaylistEntry] = []

    @Relationship(deleteRule: .cascade, inverse: \PlaybackHistoryItem.track)
    var historyItems: [PlaybackHistoryItem] = []
}

// 2. UnifiedPlaylist：統一歌單（支援純單平台同步歌單，或跨平台混合自訂歌單）
@Model final class UnifiedPlaylist {
    @Attribute(.unique) var id: UUID
    var name: String
    var summary: String?
    var sourcePlatformRaw: String?        // nil 代表跨平台混合自訂歌單；非 nil 代表從某平台同步
    var externalPlaylistID: String?
    var coverURLString: String?
    var lastSyncedAt: Date?
    var createdAt: Date

    @Relationship(deleteRule: .cascade, inverse: \PlaylistEntry.playlist)
    var entries: [PlaylistEntry] = []
}

// 3. PlaylistEntry：歌單曲目排序中介實體（支援自訂順序、單曲重複加入控制與明確排序）
// 注意：PlaylistEntry 本身指向 playlist 與 track 的反向刪除規則為 .nullify，
// 確保鏡像歌單重新同步刪除舊 PlaylistEntry 時，絕不會級聯誤刪 UnifiedTrack 或破壞其他混編歌單。
@Model final class PlaylistEntry {
    @Attribute(.unique) var id: UUID
    var sortIndex: Int
    var addedAt: Date
    @Relationship(deleteRule: .nullify) var playlist: UnifiedPlaylist?
    @Relationship(deleteRule: .nullify) var track: UnifiedTrack?
}

// 4. PlaybackHistoryItem：播放紀錄
@Model final class PlaybackHistoryItem {
    @Attribute(.unique) var id: UUID
    var playedAt: Date
    var playedSourceRaw: String           // 實際執行播放的平台引擎
    var track: UnifiedTrack?
}

// 5. SavedWallpaper：桌布庫中繼資料（圖片檔存於 Application Support/Wallpapers，避免 SQLite 膨脹）
@Model final class SavedWallpaper {
    @Attribute(.unique) var id: UUID
    var fileName: String
    var appearanceSlotRaw: String         // "light" | "dark" | "both"
    var isActive: Bool
    var createdAt: Date
}
```

### 5.3.1 曲目匯入、去重與歌單變更權限規則
- **依平台獨立建立索引，延遲綁定跨平台音源（我們的預設決定）**：`LibraryActor` 同步各平台歌單或曲庫時，會依 `(primarySourceRaw, externalTrackID)` 作為邏輯曲目主鍵建立／更新 `UnifiedTrack`（避免匯入時因自動模糊合併而覆寫原曲的封面、歌名版本或造成 Live/Remix 混淆）。僅當使用者觸發「切換音源」或啟用全域「優先使用主力音源播放」時，才由 `CrossPlatformMatcher` 即時配對並將結果寫入 `UnifiedTrack.bindingsData` 快取。
- **遠端歌單唯讀鏡像與本地混編（已依決策 `2.a` 定案）**：
  - 所有從四個外部平台同步的歌單（`sourcePlatformRaw != nil`）皆為**唯讀鏡像**，重新同步時以遠端快照直接覆蓋其 `PlaylistEntry` 清單；App 內不對外部平台送出寫入／刪除／排序 API（故無需申請寫入型 OAuth Scope）。
  - 所有增刪曲目、拖曳排序、建立／刪除歌單與切換 `UnifiedTrack.isFavorite` 收藏狀態，皆僅作用於本地 `SwiftData`（`sourcePlatformRaw == nil` 的跨平台混合自訂歌單與本地收藏）；使用者亦可對任一平台鏡像歌單點選「複製為跨平台自訂歌單」進行自由改編。

### 5.4 核心流程一：「切換音源／跨平台配對」解析流程（方案三整合）

當使用者點播任一首 `UnifiedTrack` 時，`UnifiedPlaybackCoordinator` 依照以下確定順序決定實際播放引擎：

```text
使用者點播 UnifiedTrack
  │
  ├─ 1. 檢查 track.preferredOverrideSource（使用者曾在該曲「切換音源」手動鎖定）
  │     └─ 若該平台目前連線可用 ──▶ 直接使用該平台引擎播放（最高優先）
  │
  ├─ 2. 檢查全域開關「優先使用主力音源播放 (preferPrimaryEngine)」
  │     ├─ 若關閉 ──▶ 使用 track.primarySource 原始平台播放
  │     └─ 若開啟（目標主力平台 = P，例如 Apple Music）：
  │           ├─ 若 track 已有平台 P 的 TrackSourceBinding ──▶ 使用平台 P 播放
  │           └─ 若尚無平台 P 的綁定 ──▶ 呼叫 CrossPlatformMatcher.match(track, target: P)：
  │                 ├─ 步驟 A：若 track.isrc 非空，以 ISRC 精確搜尋平台 P（信心度 1.0）
  │                 ├─ 步驟 B：否則以標準化字串（移除括號副標、繁簡/全半形統一、去空白）
  │                 │          搜尋 title + artist，要求時長誤差 ≤ 4.0 秒且相似度 ≥ 0.85
  │                 ├─ 若配對成功 ──▶ 寫入 track.bindingsData 快取，使用平台 P 播放
  │                 └─ 若配對失敗 ──▶ 優雅回退使用 track.primarySource 播放
  │
  └─ 3. 手動「切換音源 (SourceSwitcherSheet)」：
        ├─ 即時平行查詢其餘已連線平台對該首曲目的候選結果（顯示平台徽章、歌名/歌手、時長、配對信心度）
        └─ 使用者點選任一來源 ──▶ 寫入 preferredOverrideSource ＋ 保留目前播放秒數切換引擎接續播放
```

### 5.5 核心流程二：多引擎切換與狀態同步契約（`UnifiedPlaybackCoordinator`）

為了確保四個完全不同的底層引擎切換時不會發生「兩個音樂同時出聲」、「進度條暴衝」或「鎖定畫面資訊錯亂」，所有播放引擎必須實作統一 `PlaybackEngine` 協定：

1. **單一活躍引擎不變量與背景佇列連續性（已依決策 `1.a` 定案）**：
   - `UnifiedPlaybackCoordinator` 內部僅保留一個 `activeEngine: PlaybackEngine?`。
   - **同平台連續批次佇列（Same-Platform Native Batching）**：當佇列中連續多首曲目解析為同一個引擎（`MusicKitEngine`、`AVPlayerEngine` 或 `SpotifyPlaybackEngine`）時，將連續曲目批次交由該引擎原生佇列接續，確保螢幕鎖定／背景狀態下可不中斷連播。
   - **跨平台切換不啟用靜音保活（Foreground-Best-Effort Handoff）**：不實作背景靜音音訊保活或 YouTube 畫中畫（PiP）；跨不同底層引擎的自動切歌於前景時無縫觸發，背景混編歌單之無縫連播則依賴「優先使用主力音源播放 (`preferPrimaryEngine`)」將不同來源曲目對齊至同一背景引擎。
   - **切歌或切換音源更換引擎流程**：
     1. 先呼叫舊引擎 `await previousEngine.stop()` 並取消其時間觀察 Task。
     2. 透過 `AudioSessionController` 確保 `AVAudioSession` 處於 `.playback` 類別且 `setActive(true)`（`YouTubeIFrameEngine` 亦共用同一 AudioSession 設定）。
     3. 啟動新引擎 `try await nextEngine.loadAndPlay(binding: resolvedBinding, startAt: resumeTime)`。
     4. 非同步觸發三項更新（各自獨立 Task，切歌時自動取消前一次未完成任務）：
        - `CoverPaletteExtractor` 擷取封面主色與輔助色，驅動介面漸層平滑轉場。
        - `LyricsAggregatorService` 載入歌詞（優先歌曲所屬平台原生歌詞＋翻譯 → 若無則查詢 `LRCLIB` → 若使用者開啟「跨平台歌詞補全」且已連線網易雲 Gateway，可補抓繁中／簡中翻譯歌詞）。
        - **`NowPlayingController` 所有權讓渡規則**：僅於 `AVPlayerEngine` 或 `YouTubeIFrameEngine` 作用時寫入 `MPNowPlayingInfoCenter` 與接管 `MPRemoteCommandCenter`；當 `MusicKitEngine` 或 `SpotifyPlaybackEngine`（裝置外播放器）作用時自動讓出鎖屏控制權，避免與系統／Spotify App 互相搶佔資訊或出現控制延遲。同步更新 `PrimeDonutLiveActivity`。
2. **時間軸與進度回饋**：
   - 各引擎透過 `AsyncStream<EngineEvent>` 回報時間、狀態（`.idle` / `.loading` / `.playing` / `.paused` / `.buffering` / `.failed(UserFacingError)`）與自然播畢事件（`.didFinishTrack`），避免雙向狀態競爭。
   - **YouTube IFrame 進度與失敗兜底**：`YouTubeIFrameEngine` 以 250ms 間隔輪詢玩家狀態，若影片遭嵌入封鎖（錯誤碼 101 / 150）或背景暫停，清楚更新 `bufferingState` 與本地化錯誤訊息並提供一鍵「嘗試切換至其他平台音源」按鈕。

### 5.6 核心流程三：極致 DIY 外觀、3D 歌詞與 Liquid Glass 規範

1. **Liquid Glass 嚴格遵循（iOS 26+）**：
   - 底部導覽列使用原生 `TabView`（iOS 26 自動具備 Liquid Glass TabBar），搭配浮動玻璃 MiniPlayer（置於 `.safeAreaBar(edge: .bottom)` 之上，非捲動容器內部）。
   - 控制按鈕採用 `.buttonStyle(.glass)` / `.buttonStyle(.glassProminent)` ＋ `.buttonBorderShape(.capsule / .circle)`，**禁止**將 `plus.circle` 等預先封閉符號放進玻璃按鈕（一律使用 `plus`、`play.fill`、`xmark` 等無外框基礎 SF Symbols）。
   - 播放器內多顆相鄰玻璃按鈕以 `GlassEffectContainer(spacing: ...)` 包覆，產生原生液態融合動畫。
   - 所有 `ScrollView` / `List` 內部卡片一律使用 `.ultraThinMaterial` 或自訂 4 種全域表面樣式（預設柔和 / 清透簡潔 / 緊湊淡雅 / 描邊高亮），**絕不在可捲動容器內使用 `.glassEffect`**。
   - iOS 17–25 透過 `GlassModifiers.swift` 統一條件編譯降級至系統材質。
2. **動態封面取色（`CoverPaletteExtractor`）**：
   - 針對目前封面縮圖使用 `CoreImage` 縮樣本＋加權聚類取出 `dominantColor`、`secondaryAccent`、`highlightColor`，並自動計算 WCAG 相對亮度確保文字與控制項在淺色／深色封面皆保有清晰對比。
3. **自由拖曳播放器底部佈局（`PlayerLayoutConfig`）**：
   - 可獨立調整「進度條」、「主控制列（上／下一首、播放暫停、模式按鈕）」、「底部指示條」三組元素的 `(offsetX, offsetY, scale)` 與指示條顯示開關。
   - 在設定頁或長按播放器進入編輯模式時，呈現**即時懸浮預覽視窗**，拖曳即時生效並支援一鍵還原預設配置。
4. **4 種進度條、律動光效與 YouTube 封面／影片切換視窗（已依決策 `1.a` 定案）**：
   - 內建 `流光（Shimmer）`、`輝光（Glow）`、`極光（Aurora）`、`波浪（Wave）` 四種 `Canvas` / SwiftUI `TimelineView` 高幀率繪製樣式。
   - DJ 律動脈衝光效：當引擎提供真實波形包絡（`AVPlayerEngine`）時依振幅驅動；當引擎受 DRM 保護（Apple Music / Spotify）時，依設定速度與柔和隨機節奏曲線產生平滑脈衝，確保四平台視覺一致。
   - **YouTube 可見迷你影片視窗**：當 `YouTubeIFrameEngine` 正在播放時，播放器封面容器內提供「封面 / 影片」切換鈕，且 `WKWebView` 必須維持 **可見且尺寸 `≥ 200×200 pt`**（禁止設為 `0×0` 或 `isHidden = true`），若使用者切換回封面／歌詞視圖，則以半透明低層疊放於同尺寸容器下方確保合規起播。
5. **3D 發光與動態模糊歌詞（`LyricsStyleConfig`）**：
   - 每行歌詞支援：點擊跳轉播放、長按進入多選複製模式（全選／複製純文字或含時間軸）、譯文顯示開關。
   - 視覺參數完整對應並持久保存：當前行色／未播放行色／發光色、漸層起止色與多套預設、**「保持自訂配色」開關**（關閉時自動跟隨 `CoverPalette`）、發光半徑與強度、模糊起始距離（0–4 行）與模糊強度、3D 傾斜（上下後仰 `pitchDegrees` 與左右傾斜 `yawDegrees`，透過 `.rotation3DEffect` 實作）、字號／行距／縮放倍率、對齊（居中／靠左）、水平偏移與垂直重心位置。
6. **設定一鍵備份與還原（`PrimeDonutBackupBundle`）**：
   - 將 `ThemeConfig`、`PlayerLayoutConfig`、`LyricsStyleConfig`、`AppLanguage` 與「跨平台優先音源偏好」序列化為帶版本號 `schemaVersion: 1` 的 JSON 檔案，透過系統 `ShareLink` / `fileExporter` 匯出與 `fileImporter` 還原。**絕不匯出**任何 Keychain 憑證、Cookie 或桌布原圖大檔（桌布原圖採警告提示或僅記錄檔名參考）。

### 5.7 四語系（`zh-Hant` / `zh-Hans` / `en` / `ja`）本地化架構

- **單一真實來源**：`PrimeDonut/Resources/Localizable.xcstrings`（Xcode String Catalog），設定 `Development Language = en`，並預先完整填寫 **`zh-Hant`、`zh-Hans`、`en`、`ja`** 四語系翻譯。
- **Key 命名規範**：依功能前綴分群（如 `tab.discover`、`tab.search`、`tab.library`、`tab.profile`、`player.sourceSwitcher.title`、`lyrics.style.tiltX`、`theme.preset.amberGold`、`platform.appleMusic`、`error.engine.youtubeRestricted`），避免簡繁體或日文語意混淆。
- **即時無重啟切換**：
  - `LocalizationManager` 提供 `AppLanguage` 選項：跟隨系統（`.system`）、繁體中文（`.zhHant`）、簡體中文（`.zhHans`）、English（`.en`）、日本語（`.ja`）。
  - 於 `PrimeDonutApp` 根視圖注入 `.environment(\.locale, localizationManager.effectiveLocale)` 與自訂 `LocalizedStringResource` / `String(localized:locale:)` 輔助方法，確保包含日期／時長（`FormatStyle`）與全部 UI 文字在同一秒鐘即刻切換語言。
  - **繁體／簡體／日文漢字字體與排版**：透過 `writing-for-interfaces` 原則撰寫自然在地化詞彙（例如繁中用「歌單／隨機播放／播放佇列」、簡中用「歌单／随机播放／播放队列」、日文用「プレイリスト／シャッフル／再生キュー」），確保非機器直譯感。

---

## 6. 交付里程碑、已做預設決定與保留項目（Milestones & Decisions）

### 6.1 使用者已確認決策與我們的預設決定

**使用者已確認之架構決策：**
- **專案名稱**：`PrimeDonut`
- **架構路線**：方案一（純 iOS 原生混合多引擎）＋ 內建方案三的「切換音源／跨平台配對」開關。
- **背景與 YouTube 策略（`1.a`）**：同平台原生佇列連續背景播放＋跨引擎前景接續（不採靜音保活與 YouTube PiP）；YouTube 播放時於封面區提供可切換的 `≥ 200×200 pt` 可見迷你影片視窗。
- **歌單同步與編輯權限（`2.a`）**：四平台歌單採唯讀鏡像同步（配對最小唯讀 OAuth Scopes），僅本地「跨平台混合歌單」與本地收藏支援編輯／混編，亦提供一鍵複製遠端歌單為本地混合歌單。

**我們的預設決定（已標註供你閱讀時核對或覆寫）：**
以下細節未在對話中額外指定，我們依最佳工程實踐做出如下決定：
1. **預設 Bundle ID**：`com.personal.primedonut`（可於 `project.yml` 自由修改）。
2. **最低系統版本**：`iOS 17.0+`（支援 `@Observable` 與 `SwiftData`），iOS 26+ 啟用原生 Liquid Glass，iOS 17–25 自動降級系統材質。
3. **跨平台配對預設規則**：預設關閉「強制統一主力引擎」（保留原曲所在平台播放），使用者可隨時在設定或播放器開啟並指定主力平台；配對採 `ISRC` 優先、標準化「歌名＋歌手＋時長 ±4 秒」次之，手動切換音源後永久記住單曲偏好。
4. **Spotify 與 YouTube 憑證與雙模式整合（已補入 `SecretsBootstrap` 規則）**：絕不將真實金鑰或 Secret 寫死於 Swift 原始碼或 Git 版控中；改透過 `.gitignore` 排除的 `PrimeDonut/Resources/Secrets.local.plist` 於啟動時由 `SecretsBootstrap` 寫入 `KeychainStore`（僅當 Keychain 該欄位尚無值時匯入），之後可於「帳號與平台連線」設定頁檢視遮罩狀態並手動覆寫。YouTube 優先支援 `YOUTUBE_API_KEY` 免登入搜尋與公開歌單匯入（選配 OAuth 讀私人清單）；Spotify 同時支援 Client Credentials 公開目錄搜尋／`ISRC` 配對與 OAuth 2.0 PKCE (`primedonut://spotify-callback`) 個人歌單及播控。
5. **免設定測試體驗**：內建 `LocalAudioProvider` 含 4 語系測試音軌與雙語 `.lrc` 歌詞，確保不設定任何外部帳號也可於 iOS Simulator 立即啟動驗收完整 UI 與歌詞系統。
6. **v1 不包含 CarPlay**。
7. **網易雲 API Gateway 契約與登入範圍（Milestone 1）**：採 `NeteaseCloudMusicApiEnhanced` (`Binaryify` v4 相容) 端點規格，支援 QR Code 掃碼與網頁／手動 Cookie 匯入，不實作手機簡訊與圖形驗證碼登入。
8. **曲庫同步去重策略**：以 `(platform, externalTrackID)` 建立 `UnifiedTrack`，跨平台來源綁定採延遲配對並快取。
9. **Spotify SDK 依賴方式**：以 Spotify Connect Web API 為預設開箱引擎，並以 `#if canImport(SpotifyiOS)` 支援選配放入 `SpotifyiOS.xcframework`。

### 6.2 保留給實作者（Builder）的細節
以下實作細節留待編寫程式碼階段由實作者依 Apple HIG 與本文件原則決定，不影響架構：
- 各功能模組內部 Subview 的細部檔案拆分方式；
- SwiftUI Spring 動畫確切阻尼與回應時間常數（`response` / `dampingFraction`）；
- `CoverPaletteExtractor` 色彩聚類演算法之抽樣解析度（建議 64×64px 下採樣）；
- 單元測試覆蓋的邊界案例細項。

### 6.3 兩階段里程碑與驗收標準

- **Milestone 1（核心完成態）驗收標準**：
  1. `xcodegen generate` 成功產生 `PrimeDonut.xcodeproj`。
  2. 使用 `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild` 在 `iOS Simulator` 零錯誤編譯通過並成功安裝啟動。
  3. Swift Testing 單元測試全數通過（包含 `LRCParser`、`CrossPlatformMatcher`、`PrimeDonutBackupBundle` 編解碼、記憶體內 `SwiftData` 歌單與音源綁定測試、四語系 Key 完整性測試）。
  4. 於模擬器中可切換 **繁中／簡中／英／日** 四語系，完成播放內建示範曲與本機匯入音檔、調整主題色／桌布／底欄拖曳佈局／4 種進度條／3D 發光模糊歌詞、建立跨平台混合歌單並測試 `AppleMusicProvider` 與 `NetEaseProvider` 介面流程。
- **Milestone 2（四平台完整合體）驗收標準**：
  1. 補齊 `SpotifyProvider` (`OAuth PKCE + Web API + SpotifyPlaybackEngine`) 與 `YouTubeMusicProvider` (`Google OAuth PKCE + Data API v3 + YouTubeIFrameEngine`) 並通過編譯與單元測試（含 Mock HTTP / Bridge 測試）。
  2. 實現四平台平行搜尋與跨平台音源即時配對切換。
  3. 完成 `PrimeDonutLiveActivity` 動態島與鎖定畫面即時動態擴充目標並通過建置驗證。
